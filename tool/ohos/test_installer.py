#!/usr/bin/env python3
"""Checks the HarmonyOS installer library on a computer.

    tool/ohos/build_installer.sh host
    python3 tool/ohos/test_installer.py <installer_cli> [<hap-sign-tool.jar>]

Makes throwaway signing files, signs a small package and has OpenHarmony's own
tool check the result when its jar is given. The device's debugging service is
played by this script, including everything that can go wrong on the way.
"""

import hashlib
import json
import os
import base64
import signal
import socket
import struct
import subprocess
import sys
import tempfile
import threading
import time
import unittest
import zipfile

CLI = ""
JAR = ""
BUNDLE = "com.example.flutify.test"
PASSWORD = "p@ss wörd 1"


def run(*args, **kwargs):
    return subprocess.run(args, capture_output=True, timeout=60, **kwargs)


def openssl(*args, **kwargs):
    done = run("openssl", *args, **kwargs)
    if done.returncode != 0:
        raise AssertionError(done.stderr.decode(errors="replace"))
    return done.stdout


class Material:
    """A root, an issuer and an app certificate, as a developer gets them."""

    def __init__(self, folder):
        self.folder = folder
        self.root = self.issue("root", None, ca=True)
        self.issuer = self.issue("issuer", "root", ca=True)
        self.app = self.issue("app", "issuer")
        self.other = self.issue("other", "issuer")
        self.p12 = self.store("app.p12", "app")
        self.cer = self.path("app.cer")
        with open(self.cer, "wb") as out:
            for name in ("app", "issuer", "root"):
                out.write(self.read(name + ".pem"))
        self.p7b = self.profile("app.p7b")

    def path(self, name):
        return os.path.join(self.folder, name)

    def read(self, name):
        with open(self.path(name), "rb") as file:
            return file.read()

    def issue(self, name, issuer, ca=False):
        key, cert = self.path(name + ".key"), self.path(name + ".pem")
        openssl("ecparam", "-name", "prime256v1", "-genkey", "-noout", "-out", key)
        request = openssl("req", "-new", "-key", key, "-subj", f"/C=CN/O=Test/CN={name}")
        with open(self.path(name + ".csr"), "wb") as out:
            out.write(request)
        extensions = self.path(name + ".ext")
        with open(extensions, "w") as out:
            out.write(f"basicConstraints=critical,CA:{'TRUE' if ca else 'FALSE'}\n")
            out.write(f"keyUsage=critical,{'keyCertSign,cRLSign' if ca else 'digitalSignature'}\n")
            if not ca:
                out.write("extendedKeyUsage=codeSigning\n")
        by = (["-signkey", key] if issuer is None else
              ["-CA", self.path(issuer + ".pem"), "-CAkey", self.path(issuer + ".key"), "-CAcreateserial"])
        openssl("x509", "-req", "-days", "30", "-sha256", "-extfile", extensions, "-out", cert, *by, input=request)
        return cert

    def store(self, name, key, *extra, text=None):
        out = self.path(name)
        openssl("pkcs12", "-export", "-inkey", self.path(key + ".key"), "-in", self.path(key + ".pem"),
                "-name", "my_key", "-out", out, *(extra or ("-passout", "pass:" + PASSWORD)), input=text)
        return out

    def profile(self, name, bundle=BUNDLE, certificate="app", until=None):
        now = int(time.time())
        content = {
            "version-code": 1, "version-name": "1.0.0", "uuid": "test", "type": "debug",
            "validity": {"not-before": now - 60, "not-after": until or now + 86400 * 10},
            "bundle-info": {
                "developer-id": "test", "bundle-name": bundle, "apl": "normal",
                "app-feature": "hos_normal_app", "app-identifier": "42",
                "development-certificate": self.read(certificate + ".pem").decode(),
            },
            "debug-info": {"device-id-type": "udid", "device-ids": ["A" * 64, "B" * 64]},
            "issuer": "pki_internal",
        }
        out = self.path(name)
        openssl("cms", "-sign", "-binary", "-nodetach", "-signer", self.issuer,
                "-inkey", self.path("issuer.key"), "-certfile", self.root,
                "-outform", "DER", "-out", out, input=json.dumps(content).encode())
        return out


def make_hap(path, version=60001020, padding=3_000_000):
    with zipfile.ZipFile(path, "w", zipfile.ZIP_STORED) as hap:
        hap.writestr("module.json", json.dumps(
            {"app": {"bundleName": BUNDLE, "minAPIVersion": version}, "module": {"name": "entry"}}))
        hap.writestr("pack.info", "{}")
        hap.writestr("ets/modules.abc", os.urandom(9000))
        with open(CLI, "rb") as program:
            hap.writestr("libs/arm64-v8a/libsample.so", program.read(200_000))
        hap.writestr("resources/rawfile/big.bin", os.urandom(padding), zipfile.ZIP_DEFLATED)


class SigningTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.temp = tempfile.TemporaryDirectory()
        cls.material = Material(cls.temp.name)
        cls.hap = cls.material.path("in.hap")
        make_hap(cls.hap)

    @classmethod
    def tearDownClass(cls):
        cls.temp.cleanup()

    def inspect(self, p12=None, cer=None, p7b=None, password=PASSWORD, key="", bundle=BUNDLE, now="0"):
        m = self.material
        done = run(CLI, "inspect", p12 or m.p12, cer or m.cer, p7b or m.p7b, password, key, bundle, now)
        return done.stdout.decode().split("\n")

    def sign(self, source, target, **change):
        m = self.material
        values = dict(p12=m.p12, cer=m.cer, p7b=m.p7b, alias="my_key", password=PASSWORD, key="")
        values.update(change)
        done = run(CLI, "sign", *values.values(), source, target)
        return done.stdout.decode().strip().split("\n")[-1]

    def test_reports_matching_files(self):
        lines = self.inspect()
        self.assertEqual(lines[:4], ["ok", "my_key", BUNDLE, "debug"])
        self.assertAlmostEqual(int(lines[5]), time.time() + 86400 * 10, delta=300)
        self.assertEqual(lines[6], "2")

    def test_a_renewed_certificate_keeps_the_key_id(self):
        m = self.material
        before = self.inspect()[7]
        self.assertEqual(len(before), 64)
        renewed = m.path("renewed.pem")
        openssl("x509", "-req", "-days", "60", "-in", m.path("app.csr"), "-CA", m.issuer,
                "-CAkey", m.path("issuer.key"), "-CAcreateserial", "-out", renewed)
        self.assertEqual(self.inspect(cer=renewed)[0], "profileMismatch")
        profile = m.profile("renewed.p7b", certificate="renewed")
        self.assertEqual(self.inspect(cer=renewed, p7b=profile)[7], before)
        files = dict(p12=m.store("other.p12", "other"), cer=m.other, p7b=m.profile("other.p7b", certificate="other"))
        self.assertEqual(self.inspect(**files)[0], "ok")
        self.assertNotEqual(self.inspect(**files)[7], before)

    def test_reads_older_key_stores(self):
        old = self.material.store("old.p12", "app", "-legacy", "-passout", "pass:" + PASSWORD)
        self.assertEqual(self.inspect(p12=old)[0], "ok")

    def test_names_what_is_wrong(self):
        m = self.material
        junk = m.path("junk")
        with open(junk, "wb") as out:
            out.write(b"not a key store")
        self.assertEqual(self.inspect(p12=junk)[0], "keyStoreUnreadable")
        self.assertEqual(self.inspect(p12=m.path("missing"))[0], "keyStoreUnreadable")
        self.assertEqual(self.inspect(password="wrong")[0], "passwordWrong")
        self.assertEqual(self.inspect(cer=junk)[0], "certificateUnreadable")
        self.assertEqual(self.inspect(p7b=junk)[0], "profileUnreadable")
        self.assertEqual(self.inspect(p7b=m.cer)[0], "profileUnreadable")
        self.assertEqual(self.inspect(cer=m.other)[0], "keyMismatch")
        self.assertEqual(self.inspect(p7b=m.profile("o.p7b", certificate="other"))[0], "profileMismatch")
        self.assertEqual(self.inspect(bundle="com.other")[0], "bundleMismatch")
        self.assertEqual(self.inspect(p7b=m.profile("e.p7b", until=int(time.time()) - 5))[0], "expired")
        self.assertEqual(self.inspect(now=str(int(time.time()) + 86400 * 40))[0], "expired")
        self.assertEqual(self.inspect(now="1000000000")[0], "notYetValid")

    def test_profile_with_changed_content_is_refused(self):
        changed = self.material.read("app.p7b").replace(b'"apl": "normal"', b'"apl": "system"')
        path = self.material.path("changed.p7b")
        with open(path, "wb") as out:
            out.write(changed)
        self.assertEqual(self.inspect(p7b=path)[0], "profileUnreadable")

    def test_key_with_a_password_of_its_own(self):
        if not JAR:
            self.skipTest("needs hap-sign-tool.jar to make such a key store")
        m = self.material
        store, request = m.path("two.p12"), m.path("two.csr")
        key = ["-keyAlias", "two", "-keyPwd", "key-password", "-keystoreFile", store, "-keystorePwd", PASSWORD]
        run("java", "-jar", JAR, "generate-keypair", *key, "-keyAlg", "ECC", "-keySize", "NIST-P-256")
        run("java", "-jar", JAR, "generate-csr", *key, "-subject", "C=CN,O=Test,CN=two",
            "-signAlg", "SHA256withECDSA", "-outFile", request)
        openssl("x509", "-req", "-days", "30", "-in", request, "-CA", m.issuer, "-CAkey", m.path("issuer.key"),
                "-CAcreateserial", "-out", m.path("two.pem"))
        files = dict(p12=store, cer=m.path("two.pem"), p7b=m.profile("two.p7b", certificate="two"))
        self.assertEqual(self.inspect(**files)[0], "keyPasswordWrong")
        self.assertEqual(self.inspect(**files, key="key-password")[:2], ["ok", "two"])

    def test_signs_what_the_official_tool_accepts(self):
        target = self.material.path("out.hap")
        self.assertEqual(self.sign(self.hap, target), "ok")
        with zipfile.ZipFile(target) as hap, zipfile.ZipFile(self.hap) as source:
            self.assertEqual(hap.read("resources/rawfile/big.bin"), source.read("resources/rawfile/big.bin"))
        if JAR:
            self.verify(target)

    def verify(self, target):
        done = run("java", "-jar", JAR, "verify-app", "-inFile", target, "-outCertChain",
                   self.material.path("chain.cer"), "-outProfile", self.material.path("out.p7b"))
        text = (done.stdout + done.stderr).decode(errors="replace")
        self.assertIn("verify-app success", text)
        self.assertEqual(self.material.read("out.p7b"), self.material.read("app.p7b"))

    def test_failed_signing_leaves_nothing(self):
        m = self.material
        target = m.path("bad.hap")
        self.assertEqual(self.sign(self.hap, target, password="wrong"), "signFailed")
        self.assertFalse(os.path.exists(target))
        self.assertEqual(self.sign(self.hap, target, alias="other"), "signFailed")
        self.assertFalse(os.path.exists(target))
        cut = m.path("cut.hap")
        with open(self.hap, "rb") as source, open(cut, "wb") as out:
            out.write(source.read(1_000_000))
        self.assertEqual(self.sign(cut, target), "packageUnreadable")
        self.assertEqual(self.sign(m.path("missing.hap"), target), "packageUnreadable")
        self.assertFalse(os.path.exists(target))


# The device's side of the hdc protocol, just enough to answer.
def varint(value):
    out = bytearray()
    while value >= 0x80:
        out.append(value & 0x7F | 0x80)
        value >>= 7
    out.append(value)
    return bytes(out)


def number(field, value):
    return varint(field << 3) + varint(value)


def text(field, value):
    return varint(field << 3 | 2) + varint(len(value)) + value


def parse(data):
    fields, at = {}, 0

    def take():
        nonlocal at
        value = shift = 0
        while True:
            byte = data[at]
            at += 1
            value |= (byte & 0x7F) << shift
            shift += 7
            if byte < 0x80:
                return value

    while at < len(data):
        tag = take()
        if tag & 7 == 0:
            fields[tag >> 3] = take()
        else:
            size = take()
            fields[tag >> 3] = data[at:at + size]
            at += size
    return fields


def tlv(**values):
    return b"".join(k.encode().ljust(16) + str(len(v)).encode().ljust(16) + v for k, v in values.items())


class Device(threading.Thread):
    """Plays the debugging service. [script] says how it behaves."""

    def __init__(self, script):
        super().__init__(daemon=True)
        self.script = script
        self.server = socket.socket()
        self.server.bind(("127.0.0.1", 0))
        self.server.listen(1)
        self.port = self.server.getsockname()[1]
        self.host = self.received = self.options = b""
        self.verified = None
        self.start()

    def run(self):
        try:
            self.link, _ = self.server.accept()
            with self.link:
                self.script(self)
        except (ConnectionError, OSError):
            pass
        finally:
            self.server.close()

    def read(self, size):
        data = b""
        while len(data) < size:
            part = self.link.recv(size - len(data))
            if not part:
                raise ConnectionError
            data += part
        return data

    def receive(self):
        head = self.read(11)
        assert head[:5] == b"HW\0\0\1", head
        protect = parse(self.read(struct.unpack(">H", head[5:7])[0]))
        assert protect[4] == 9 and protect[3] == 0, protect
        return protect[1], protect[2], self.read(struct.unpack(">I", head[7:])[0])

    def send(self, channel, command, data):
        protect = number(1, channel) + number(2, command) + number(3, 0) + number(4, 9)
        self.link.sendall(b"HW\0\0\1" + struct.pack(">HI", len(protect), len(data)) + protect + data)

    def shake(self, kind, buffer=b""):
        self.send(0, 1, text(1, b"OHOS HDC") + number(2, kind) + number(3, 0)
                  + text(4, b"") + text(5, buffer) + text(6, b"Ver: 3.1.0e"))

    def hello(self):
        _, command, data = self.receive()
        first = parse(data)
        assert command == 1 and first[1] == b"OHOS HDC" and first[2] == 0, first
        self.shake(3, tlv(authtype=b"1"))
        _, _, data = self.receive()
        self.host, self.public = parse(data)[5].split(b"\x0c")
        assert len(self.public) == 625

    def ask(self):
        self.shake(4, tlv(emgmsg=b"[E000002]:The device unauthorized.", daemonauthstatus=b"DAEMON_UNAUTH"))
        self.send(0, 2, b"\0")

    def check(self):
        token = os.urandom(20).hex().encode()
        self.shake(2, token)
        signature = base64.b64decode(parse(self.receive()[2])[5])
        with tempfile.TemporaryDirectory() as folder:
            paths = [os.path.join(folder, name) for name in ("key", "sig", "hash")]
            for path, content in zip(paths, (self.public, signature, hashlib.sha512(token).digest())):
                with open(path, "wb") as out:
                    out.write(content)
            self.verified = run("openssl", "pkeyutl", "-verify", "-pubin", "-inkey", paths[0], "-sigfile", paths[1],
                                "-in", paths[2], "-pkeyopt", "digest:sha512", "-pkeyopt", "rsa_padding_mode:pss",
                                "-pkeyopt", "rsa_pss_saltlen:digest").returncode == 0
        self.shake(4, tlv(daemonauthstatus=b"SUCCESS", devicename=b"PC"))

    def trust(self):
        self.hello()
        self.check()

    def take(self, flags=b"\1" + b"\0" * 7, stop_after=None):
        woken, command, _ = self.receive()
        assert woken != 0 and command == 12, command
        channel, command, data = self.receive()
        config = parse(data)
        assert channel == woken and command == 3501 and config[10] == b"install", (command, config)
        self.options = config[4]
        self.send(channel, 3502, flags)
        while len(self.received) < config[1]:
            _, command, data = self.receive()
            part = parse(data[:64].rstrip(b"\0"))
            assert command == 3503
            body = data[64:]
            assert part.get(1, 0) == len(self.received), (part, len(self.received))
            self.received += body
            if stop_after is not None and len(self.received) > stop_after:
                raise ConnectionError
        return channel

    def finish(self, channel, ok, words):
        self.send(channel, 3504, bytes([1, ok]) + words)


class DeviceTest(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.key = os.path.join(self.temp.name, "hdc_key")
        self.hap = os.path.join(self.temp.name, "signed.hap")
        with open(self.hap, "wb") as out:
            out.write(os.urandom(1_234_567))

    def tearDown(self):
        self.temp.cleanup()

    def ask(self, script, command="install", trust_ms=1500):
        device = Device(script)
        done = run(CLI, command, str(device.port), self.key, str(trust_ms), self.hap)
        device.join(5)
        return done.stdout.decode().split("\n"), device

    def test_installs_through_a_trusted_service(self):
        def script(device):
            device.trust()
            device.finish(device.take(), 0, b"install bundle successfully.")

        lines, device = self.ask(script)
        self.assertEqual(lines[:2], ["ok", "install bundle successfully."])
        self.assertTrue(device.verified)
        self.assertEqual(device.host, b"Flutify")
        self.assertEqual(device.options, b"-r")
        with open(self.hap, "rb") as source:
            self.assertEqual(device.received, source.read())
        self.assertEqual(os.stat(self.key).st_mode & 0o777, 0o600)

    def test_keeps_one_key_and_waits_for_trust(self):
        def asking(device):
            device.hello()
            device.ask()
            time.sleep(0.5)
            device.check()

        lines, first = self.ask(asking, "connect")
        self.assertEqual(lines[:2], ["trust", "ok"])
        lines, second = self.ask(Device.trust, "connect")
        self.assertEqual(lines[0], "ok")
        self.assertEqual(first.public, second.public)

    def test_small_packets_for_an_older_service(self):
        def script(device):
            device.trust()
            device.finish(device.take(flags=b"\0" * 8), 1, b"install bundle successfully.")

        self.assertEqual(self.ask(script)[0][0], "ok")

    def test_service_without_authorization(self):
        def script(device):
            device.receive()
            device.shake(4, tlv(daemonauthstatus=b"SUCCESS"))

        self.assertEqual(self.ask(script, "connect")[0][0], "ok")

    def test_trust_refused_or_unanswered(self):
        def refusing(device):
            device.hello()
            device.ask()
            device.shake(4, tlv(emgmsg=b"[E000003]:The user denied the access.", daemonauthstatus=b"DAEMON_UNAUTH"))

        def silent(device):
            device.hello()
            device.ask()
            time.sleep(1.5)

        self.assertEqual(self.ask(refusing, "connect")[0][:2], ["trust", "trustDenied"])
        self.assertEqual(self.ask(silent, "connect", 500)[0][:2], ["trust", "trustTimeout"])

    def test_policy_and_failed_signature(self):
        def answer(words):
            def script(device):
                device.hello()
                device.shake(4, tlv(emgmsg=words, daemonauthstatus=b"DAEMON_UNAUTH"))
            return script

        self.assertEqual(self.ask(answer(b"[E000006]: enterprise"), "connect")[0][0], "forbidden")
        self.assertEqual(self.ask(answer(b"[E000010]:Auth failed"), "connect")[0][0], "authFailed")

    def test_nothing_or_something_else_listens(self):
        free = socket.socket()
        free.bind(("127.0.0.1", 0))
        port = free.getsockname()[1]
        free.close()
        done = run(CLI, "connect", str(port), self.key, "500")
        self.assertEqual(done.stdout.decode().split("\n")[0], "refused")
        self.assertEqual(self.ask(lambda d: d.link.sendall(b"HTTP/1.1 400 Bad Request\r\n\r\n"), "connect")[0][0],
                         "notHdc")
        self.assertEqual(self.ask(lambda d: None, "connect")[0][0], "notHdc")
        self.assertEqual(self.ask(lambda d: time.sleep(2.5), "connect")[0][0], "notHdc")

    def test_refused_package(self):
        words = b"error: failed to install bundle. code:9568332 error: install sign info inconsistent."

        def script(device):
            device.trust()
            device.finish(device.take(), 1, words)

        lines, _ = self.ask(script)
        self.assertEqual(lines[0], "installFailed")
        self.assertIn("9568332", lines[1])

    def test_connection_lost_halfway(self):
        def script(device):
            device.trust()
            device.take(stop_after=500_000)

        self.assertEqual(self.ask(script)[0][0], "lost")

    def test_closed_channel_gives_the_reason(self):
        def script(device):
            device.trust()
            device.receive()
            channel, _, _ = device.receive()
            device.send(channel, 9, b"\0[E00C001] Operation not allowed")
            device.send(channel, 2, b"\1")
            time.sleep(0.5)

        lines, _ = self.ask(script)
        self.assertEqual(lines[0], "forbidden")

    def test_can_be_cancelled(self):
        def script(device):
            device.hello()
            device.ask()
            time.sleep(5)

        device = Device(script)
        process = subprocess.Popen([CLI, "connect", str(device.port), self.key, "60000"], stdout=subprocess.PIPE)
        self.assertEqual(process.stdout.readline(), b"trust\n")
        process.send_signal(signal.SIGTERM)
        self.assertEqual(process.stdout.readline(), b"cancelled\n")
        process.stdout.close()
        process.wait(5)


if __name__ == "__main__":
    if len(sys.argv) < 2:
        sys.exit(__doc__)
    CLI = os.path.abspath(sys.argv.pop(1))
    if len(sys.argv) > 1 and sys.argv[1].endswith(".jar"):
        JAR = os.path.abspath(sys.argv.pop(1))
    unittest.main()
