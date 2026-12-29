from pathlib import Path
import plistlib
import struct
import tempfile
import unittest
import zipfile

from verify_ios_ipa import bundle_version, verify

TAG = 'v0.19.540-selftest'


def macho(cpu=0x0100000C, platform=2):
    command = struct.pack('<6I', 0x32, 24, platform, 0x000F0000, 0x001A0000, 0)
    return struct.pack('<8I', 0xFEEDFACF, cpu, 0, 6, 1, len(command), 0, 0) + command


GROUP = b'<key>com.apple.security.application-groups</key>'


def fat(*slices):
    """A universal binary from (cpu, code) pairs."""
    offset = 8 + 20 * len(slices)
    header, body = struct.pack('>2I', 0xCAFEBABE, len(slices)), b''
    for cpu, code in slices:
        header += struct.pack('>5I', cpu, 0, offset + len(body), len(code), 0)
        body += code
    return header + body


class IosPackageTest(unittest.TestCase):
    def package(self, info=(), files=(), binary=None, widgets=()):
        plist = {
            'CFBundleExecutable': 'Runner',
            'CFBundleIdentifier': 'com.flutify.music.flutifyApp',
            'CFBundleShortVersionString': '0.19.540',
            'CFBundleVersion': '540',
            'MinimumOSVersion': '15.0',
            'UIBackgroundModes': ['audio'],
            **dict(info),
        }
        app = 'Payload/Runner.app/'
        widgets = {**plist, 'CFBundleExecutable': 'FlutifyWidgets', 'MinimumOSVersion': '17.0',
                   'CFBundleIdentifier': 'com.flutify.music.flutifyApp.Widgets', **dict(widgets)}
        entries = {
            f'{app}Info.plist': plistlib.dumps(plist),
            f'{app}Runner': (binary or macho()) + GROUP,
            f'{app}Metadata.appintents/version.json': b'{}',
            f'{app}PlugIns/FlutifyWidgets.appex/Info.plist': plistlib.dumps(widgets),
            f'{app}PlugIns/FlutifyWidgets.appex/FlutifyWidgets': macho() + GROUP,
        }
        for name in ('App', 'Flutter', 'rust_lib_flutify'):
            entries[f'{app}Frameworks/{name}.framework/{name}'] = macho()
        entries.update(dict(files))
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        path = Path(directory.name) / 'app.ipa'
        with zipfile.ZipFile(path, 'w') as archive:
            for name, data in entries.items():
                if data is not None:
                    archive.writestr(name, data)
        return path

    def test_complete_package_passes(self):
        verify(self.package(), TAG, '540')

    def test_wrong_identity_or_version_fails(self):
        for info in ({'CFBundleIdentifier': 'com.example.app'}, {'CFBundleShortVersionString': '0.0.22'},
                     {'CFBundleVersion': '27'}, {'MinimumOSVersion': '13.0'}, {'UIBackgroundModes': []}):
            with self.subTest(info=info), self.assertRaises(ValueError):
                verify(self.package(info=info), TAG, '540')

    def test_universal_binary_needs_device_arm64_code(self):
        intel = (0x01000007, macho(cpu=0x01000007, platform=7))
        verify(self.package(binary=fat(intel, (0x0100000C, macho()))), TAG, '540')
        for binary in (fat(intel), fat(intel, (0x0100000C, macho(platform=7)))):
            with self.subTest(binary=len(binary)), self.assertRaises(ValueError):
                verify(self.package(binary=binary), TAG, '540')

    def test_simulator_intel_and_other_binaries_fail(self):
        for binary in (macho(platform=7), macho(cpu=0x01000007), b'MZ' + bytes(64)):
            with self.subTest(binary=binary[:8]), self.assertRaises(ValueError):
                verify(self.package(binary=binary), TAG, '540')

    def test_missing_framework_profile_or_stray_file_fails(self):
        app = 'Payload/Runner.app/'
        for files in ({f'{app}Frameworks/rust_lib_flutify.framework/rust_lib_flutify': None},
                      {f'{app}embedded.mobileprovision': b'x'}, {'Runner.app/Info.plist': b'x'}):
            with self.subTest(files=files), self.assertRaises(ValueError):
                verify(self.package(files=files), TAG, '540')

    def test_widgets_must_match_the_app(self):
        for widgets in ({'CFBundleIdentifier': 'com.flutify.music.widgets'}, {'CFBundleVersion': '1'},
                        {'MinimumOSVersion': '15.0'}):
            with self.subTest(widgets=widgets), self.assertRaises(ValueError):
                verify(self.package(widgets=widgets), TAG, '540')
        app = 'Payload/Runner.app/'
        for name, data in ((f'{app}PlugIns/FlutifyWidgets.appex/Info.plist', None),
                           (f'{app}PlugIns/FlutifyWidgets.appex/FlutifyWidgets', macho()),
                           (f'{app}Runner', macho()), (f'{app}Metadata.appintents/version.json', None)):
            with self.subTest(name=name), self.assertRaises(ValueError):
                verify(self.package(files={name: data}), TAG, '540')

    def test_bundle_version_is_numeric(self):
        self.assertEqual(bundle_version('v0.19.540-beta'), '0.19.540')
        self.assertEqual(bundle_version('v0.19.540'), '0.19.540')
        for tag in ('0.19.540', 'v0.19', 'v0.19.540-rc1', None):
            with self.subTest(tag=tag), self.assertRaises(ValueError):
                bundle_version(tag)


if __name__ == '__main__':
    unittest.main()
