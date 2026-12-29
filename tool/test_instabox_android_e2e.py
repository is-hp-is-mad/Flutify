"""Unit tests for InstaBox persistent Android E2E & Settings upgrade helper."""
from __future__ import annotations

import contextlib
import io
import json
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parent))
import instabox_android_e2e as ib  # noqa: E402


class FakeRunner:
    def __init__(self, handler=None) -> None:
        self.calls: list[list[str]] = []
        self.handler = handler or (lambda cmd: subprocess.CompletedProcess(cmd, 0, "", ""))

    def run(self, cmd, *, check=True, timeout=120, env=None):
        self.calls.append(cmd)
        proc = self.handler(cmd)
        if check and proc.returncode != 0:
            raise RuntimeError(f"failed: {cmd}")
        return proc

    def exec_box(self, box, shell_cmd, *, check=True, timeout=180):
        return self.run(["instabox", "exec", box, "--", "sh", "-c", shell_cmd], check=check, timeout=timeout)


class InstaBoxAndroidE2ETest(unittest.TestCase):
    def test_box_exists_handles_json_list_dict_and_table(self) -> None:
        self.assertTrue(ib.box_exists_in_listing('[{"name": "flutify-e2e-android"}]', "flutify-e2e-android"))
        self.assertTrue(
            ib.box_exists_in_listing('{"machines": [{"name": "flutify-e2e-android"}]}', "flutify-e2e-android")
        )
        self.assertFalse(ib.box_exists_in_listing('{"machines": [{"name": "other"}]}', "flutify-e2e-android"))
        self.assertTrue(
            ib.box_exists_in_listing("NAME  TEMPLATE  STATUS\nflutify-e2e-android  android  paused\n", "flutify-e2e-android")
        )
        self.assertFalse(ib.box_exists_in_listing("NAME TEMPLATE\n", "flutify-e2e-android"))

    def test_ensure_box_ready_creates_persistent_without_delete_after(self) -> None:
        def handle(cmd):
            if cmd[:2] == ["instabox", "ls"]:
                return subprocess.CompletedProcess(cmd, 0, "[]", "")
            if cmd[:2] == ["instabox", "exec"]:
                return subprocess.CompletedProcess(cmd, 0, "127.0.0.1:5555\tdevice\n", "")
            return subprocess.CompletedProcess(cmd, 0, "", "")

        runner = FakeRunner(handle)
        state = ib.ensure_box_ready(runner, "flutify-e2e-android")
        self.assertEqual(state, "created")
        create_calls = [c for c in runner.calls if c[:2] == ["instabox", "create"]]
        self.assertEqual(len(create_calls), 1)
        self.assertNotIn("--delete-after", " ".join(create_calls[0]))

    def test_ensure_box_ready_resumes_and_never_deletes_existing_box(self) -> None:
        def handle(cmd):
            if cmd[:2] == ["instabox", "ls"]:
                return subprocess.CompletedProcess(cmd, 0, '[{"name": "flutify-e2e-android"}]', "")
            if cmd[:2] == ["instabox", "resume"]:
                return subprocess.CompletedProcess(cmd, 1, "", "already stopped")
            if cmd[:2] == ["instabox", "exec"]:
                return subprocess.CompletedProcess(cmd, 0, "device\n", "")
            return subprocess.CompletedProcess(cmd, 0, "", "")

        runner = FakeRunner(handle)
        state = ib.ensure_box_ready(runner, "flutify-e2e-android")
        self.assertEqual(state, "reused")
        self.assertTrue(any(c[:2] == ["instabox", "resume"] for c in runner.calls))
        self.assertTrue(any(c[:2] == ["instabox", "start"] for c in runner.calls))
        self.assertFalse(any(c[:2] == ["instabox", "create"] for c in runner.calls))
        self.assertFalse(any(c[:2] == ["instabox", "rm"] for c in runner.calls))

    def test_clean_environment_never_uninstalls_or_destroys_and_suspends(self) -> None:
        runner = FakeRunner()
        ib.clean_environment(runner, "flutify-e2e-android", suspend=True)
        joined = "\n".join(" ".join(c) for c in runner.calls)
        self.assertNotIn("uninstall", joined)
        self.assertNotIn("instabox rm", joined)
        self.assertIn("force-stop", joined)
        self.assertIn("instabox suspend flutify-e2e-android", joined)

    def test_select_baseline_releases_filters_and_orders_descending(self) -> None:
        releases = [
            {"tag_name": "v0.18.145-selftest", "draft": False, "assets": [{"name": "Flutify-v0.18.145-selftest-android-x86_64.apk"}]},
            {"tag_name": "v0.18.144-selftest", "draft": True, "assets": [{"name": "Flutify-v0.18.144-selftest-android-x86_64.apk"}]},
            {"tag_name": "v0.18.142-beta", "draft": False, "assets": [{"name": "Flutify-v0.18.142-beta-android-x86_64.apk"}]},
            {"tag_name": "v0.18.138-selftest", "draft": False, "assets": [{"name": "Flutify-v0.18.138-selftest-android-x86_64.apk"}]},
            {"tag_name": "v0.18.141-selftest", "draft": False, "assets": [{"name": "Flutify-v0.18.141-selftest-android-universal.apk"}]},
            {"tag_name": "v0.18.130-selftest", "draft": False, "assets": [{"name": "other.zip"}]},
        ]
        selected = ib.select_baseline_releases(releases, "v0.18.145-selftest")
        self.assertEqual([r["tag_name"] for r in selected], ["v0.18.141-selftest", "v0.18.138-selftest"])

    def test_determine_upgrade_action_cases(self) -> None:
        self.assertEqual(ib.determine_upgrade_action(None, 2414001, has_baseline_apk=True), "seed_then_upgrade")
        self.assertEqual(ib.determine_upgrade_action(None, 2414001, has_baseline_apk=False), "seed_target")
        self.assertEqual(ib.determine_upgrade_action(2404001, 2414001, has_baseline_apk=False), "upgrade_via_settings")
        self.assertEqual(ib.determine_upgrade_action(2414001, 2414001, has_baseline_apk=False), "already_latest")
        with self.assertRaises(RuntimeError):
            ib.determine_upgrade_action(2500000, 2414001, has_baseline_apk=False)

    def _walk_settings(self, screens):
        """Run `open_update_section`: a home screen first, then one entry of `screens` per UI dump."""

        def node(label):
            return f'<node text="" content-desc="{label}" package="{ib.PACKAGE_ID}" bounds="[10,20][110,90]" />'

        dumps = iter([node("设置"), *("".join(map(node, labels)) or node("") for labels in screens)])

        def handle(cmd):
            out = f"<hierarchy>{next(dumps)}</hierarchy>" if "uiautomator dump" in cmd[-1] else ""
            return subprocess.CompletedProcess(cmd, 0, out, "")

        runner = FakeRunner(handle)
        with mock.patch.object(ib.time, "sleep"):
            nodes, _ = ib.open_update_section(runner, "box")
        self.assertIsNotNone(ib.find_node_by_labels(nodes, ib.LABELS_UPDATE_CHECK))
        scripts = [c[-1] for c in runner.calls]
        return sum("input tap" in c for c in scripts), sum("input swipe" in c for c in scripts)

    def test_settings_walk_opens_app_info_category(self) -> None:
        # The category's page is titled like its row: the row is tapped once, then the page is scrolled.
        taps, swipes = self._walk_settings(
            [["网络", "应用信息\n软件更新 · 关于"], ["应用信息"], ["应用信息", "检查更新"]]
        )
        self.assertEqual((taps, swipes), (2, 1))

    def test_settings_walk_scrolls_the_single_page_of_older_builds(self) -> None:
        taps, swipes = self._walk_settings([["播放"], [], ["歌词"], ["网络"], ["检查更新"]])
        self.assertEqual((taps, swipes), (1, 4))

    def test_settings_walk_reports_a_stalled_phone(self) -> None:
        for reason, screen in (("showed no labels", []), ("did not move", ["播放"])):
            with self.subTest(reason), self.assertRaisesRegex(ib.SettingsStalled, reason):
                self._walk_settings([screen] * 5)

    def _upgrade_with_walk_error(self, error):
        with (
            mock.patch.object(ib, "open_update_section", side_effect=error) as walk,
            mock.patch.object(ib, "restart_android") as restart,
            mock.patch.object(ib, "clock_runs_backwards", return_value=False),
            contextlib.redirect_stdout(io.StringIO()) as out,
            self.assertRaisesRegex(RuntimeError, str(error)),
        ):
            ib.drive_settings_upgrade(
                FakeRunner(), "box", 200, "v0.19.2-selftest", previous_vc=100, previous_vn="0.19.1-selftest"
            )
        return walk.call_count, restart.call_count, out.getvalue().count("::warning::")

    def test_settings_upgrade_restarts_android_only_when_stalled_and_still_fails_after_the_limit(self) -> None:
        self.assertEqual(self._upgrade_with_walk_error(ib.SettingsStalled("blank")), (3, 2, 3))
        self.assertEqual(self._upgrade_with_walk_error(RuntimeError("missing section")), (1, 0, 0))

    def test_uiautomator_settings_and_package_installer_finders(self) -> None:
        home_xml_new = """<?xml version='1.0' encoding='UTF-8' standalone='yes' ?>
        <hierarchy rotation="0">
          <node index="0" text="" content-desc="设置" package="com.flutify.music.flutify_app" clickable="true" enabled="true" bounds="[32,120][140,228]" />
          <node index="1" text="全部" content-desc="" package="com.flutify.music.flutify_app" clickable="true" enabled="true" bounds="[180,140][280,210]" />
        </hierarchy>"""
        nodes_new = ib.parse_uiautomator_nodes(home_xml_new)
        self.assertEqual(ib.find_settings_tap_target(nodes_new), (86, 174))

        home_xml_legacy = """<?xml version='1.0' encoding='UTF-8' standalone='yes' ?>
        <hierarchy rotation="0">
          <node index="1" text="" content-desc="All" package="com.flutify.music.flutify_app" clickable="true" enabled="true" bounds="[186,140][280,210]" />
        </hierarchy>"""
        nodes_legacy = ib.parse_uiautomator_nodes(home_xml_legacy)
        pt = ib.find_settings_tap_target(nodes_legacy)
        self.assertIsNotNone(pt)
        self.assertGreaterEqual(pt[0], 24)
        self.assertLess(pt[0], 186)

        installer_xml = """<hierarchy>
          <node text="Cancel" resource-id="android:id/button2" package="com.android.packageinstaller" enabled="true" bounds="[100,1500][400,1600]" />
          <node text="Update" resource-id="android:id/button1" package="com.android.packageinstaller" enabled="true" bounds="[600,1500][950,1600]" />
        </hierarchy>"""
        installer_nodes = ib.parse_uiautomator_nodes(installer_xml)
        self.assertEqual(ib.find_package_installer_confirm(installer_nodes), (775, 1550))

    def test_runner_exec_box_passes_timeout_and_push_uses_cp(self) -> None:
        recorded: list[list[str]] = []

        class StubRunner(ib.Runner):
            def run(self, cmd, *, check=True, timeout=120, env=None):
                recorded.append(cmd)
                return subprocess.CompletedProcess(cmd, 0, "", "")

        runner = StubRunner()
        runner.exec_box("flutify-e2e-android", "echo hi", timeout=900)
        self.assertEqual(
            recorded[0],
            ["instabox", "exec", "flutify-e2e-android", "--timeout", "600", "--", "sh", "-c", "echo hi"],
        )

        with tempfile.TemporaryDirectory() as tmp:
            apk = Path(tmp) / "target.apk"
            apk.write_bytes(b"apk")
            ib.push_and_install_apk(runner, "flutify-e2e-android", apk, "target.apk")

        cp_calls = [c for c in recorded if c[:2] == ["instabox", "cp"]]
        self.assertEqual(len(cp_calls), 1)
        self.assertEqual(
            cp_calls[0],
            ["instabox", "cp", "-p", str(apk), f"flutify-e2e-android:{ib.BOX_STAGE_DIR}/target.apk"],
        )

    def test_parse_dumpsys_package(self) -> None:
        vc, vn = ib.parse_dumpsys_package(
            "  Package [com.flutify.music.flutify_app] (1234):\n"
            "    versionCode=2414001 minSdk=24 targetSdk=35\n"
            "    versionName=0.0.22\n"
        )
        self.assertEqual(vc, 2414001)
        self.assertEqual(vn, "0.0.22")
        self.assertEqual(ib.parse_dumpsys_package("Unable to find package: com.foo"), (None, None))

    def test_redact_sensitive_masks_emails_keys_and_tokens(self) -> None:
        raw = (
            '{"org": "alice.example@gmail.com", "key": "ibk_secret12345", '
            '"auth": "Bearer tok_abc_123", "gh": "ghp_secretToken999"}'
        )
        redacted = ib.redact_sensitive(raw)
        self.assertNotIn("alice.example@gmail.com", redacted)
        self.assertNotIn("ibk_secret12345", redacted)
        self.assertNotIn("tok_abc_123", redacted)
        self.assertNotIn("ghp_secretToken999", redacted)
        self.assertIn("[REDACTED_EMAIL]", redacted)
        self.assertIn("ibk_[REDACTED]", redacted)
        self.assertIn("Bearer [REDACTED]", redacted)
        self.assertIn("[REDACTED_TOKEN]", redacted)

    def test_runner_run_redacts_failure_output(self) -> None:
        runner = ib.Runner()
        with self.assertRaises(RuntimeError) as ctx:
            runner.run(
                [
                    sys.executable,
                    "-c",
                    "import sys; sys.stderr.write('owner=user@example.com ibk_livekey99\\n'); sys.exit(2)",
                ]
            )
        msg = str(ctx.exception)
        self.assertNotIn("user@example.com", msg)
        self.assertNotIn("ibk_livekey99", msg)
        self.assertIn("[REDACTED_EMAIL]", msg)
        self.assertIn("ibk_[REDACTED]", msg)

    def _run_with_fake_cli(self, script, cmd, **kwargs):
        """`Runner.run` against a fake `instabox` that counts its calls; returns the result, count and output."""
        with tempfile.TemporaryDirectory() as tmp:
            calls = Path(tmp) / "calls"
            cli = Path(tmp) / "instabox"
            cli.write_text(f'#!/bin/sh\necho x >> {calls}\nn=$(wc -l < {calls})\n{script}\n')
            cli.chmod(0o755)
            env = {"PATH": f"{tmp}:/usr/bin:/bin"}
            with (
                mock.patch.dict(ib.os.environ, env),
                mock.patch.object(ib.time, "sleep"),
                contextlib.redirect_stdout(io.StringIO()) as out,
            ):
                try:
                    result = ib.Runner().run(["instabox", *cmd], **kwargs)
                except Exception as exc:  # noqa: BLE001 - the test looks at what was raised
                    result = exc
            return result, len(calls.read_text().splitlines()), out.getvalue()

    def test_runner_repeats_a_command_whose_connection_was_lost(self) -> None:
        reset = "echo 'instabox: push a.apk: read tcp 10.1.0.66:1->35.0.0.1:443: read: connection reset by peer' >&2; exit 1"
        result, calls, out = self._run_with_fake_cli(f"[ $n -ge 3 ] || {{ {reset}; }}; echo done", ["cp", "a", "b"])
        self.assertEqual((result.stdout, calls, out.count("::warning::")), ("done\n", 3, 2))

        result, calls, _ = self._run_with_fake_cli(reset, ["pull", "box", "a"])
        self.assertIsInstance(result, RuntimeError)
        self.assertEqual(calls, 3)

        # A command that failed on the box is not a lost connection, and a box is never created twice
        result, calls, _ = self._run_with_fake_cli("echo 'connection reset by peer' >&2; exit 1", ["exec", "box"], check=False)
        self.assertEqual((result.returncode, calls), (1, 1))
        self.assertEqual(self._run_with_fake_cli(reset, ["create", "box"])[1], 1)

    def test_runner_repeats_a_command_that_never_returned(self) -> None:
        result, calls, out = self._run_with_fake_cli("[ $n -ge 2 ] || sleep 30; echo done", ["pull", "box", "a"], timeout=1)
        self.assertEqual((result.stdout, calls), ("done\n", 2))
        self.assertIn("did not return within 1 s", out)
        with mock.patch.object(ib, "INSTABOX_REPEAT_MAX_TIMEOUT", 0):
            result, calls, _ = self._run_with_fake_cli("sleep 30", ["exec", "box"], timeout=1)
        self.assertIsInstance(result, subprocess.TimeoutExpired)
        self.assertEqual(calls, 1)

    def test_ensure_box_ready_boot_script_avoids_duplicate_adb_connection(self) -> None:
        def handle(cmd):
            if cmd[:2] == ["instabox", "ls"]:
                return subprocess.CompletedProcess(cmd, 0, '[{"name": "my-android"}]', "")
            return subprocess.CompletedProcess(cmd, 0, "", "")

        runner = FakeRunner(handle)
        ib.ensure_box_ready(runner, "my-android")
        exec_calls = [c for c in runner.calls if c[:2] == ["instabox", "exec"]]
        self.assertGreaterEqual(len(exec_calls), 1)
        boot_cmd = exec_calls[-1][-1]
        self.assertIn("adb disconnect 127.0.0.1:5555", boot_cmd)
        self.assertIn("[[:space:]]device$", boot_cmd)
        self.assertNotIn("\\tdevice$", boot_cmd)
        # When both entries are offline, restart the adb server instead of hanging in
        # wait-for-device or failing with "more than one device"
        self.assertIn("adb kill-server", boot_cmd)
        self.assertIn("adb_heal", boot_cmd)
        self.assertNotIn("wait-for-device", boot_cmd)
        # Restarting only the host adb cannot rescue a hung adbd: the last two rounds
        # restart adbd inside the box, and failing that restart Android through its
        # systemd service (never its container behind systemd's back) and wait for boot
        self.assertIn("setprop ctl.restart adbd", boot_cmd)
        self.assertIn("systemctl restart instabox-android", boot_cmd)
        self.assertNotIn("docker restart", boot_cmd)
        self.assertIn('adb_kick_device "$attempt"', boot_cmd)

    def test_adb_heal_escalates_to_adbd_and_container_restart(self) -> None:
        # Run the real adb_heal with fake adb / docker: the device stays offline until
        # Android restarts
        with tempfile.TemporaryDirectory() as tmp:
            bin_dir = Path(tmp) / "bin"
            bin_dir.mkdir()
            state = Path(tmp) / "online"
            log = Path(tmp) / "log"
            (bin_dir / "adb").write_text(
                "#!/bin/sh\n"
                f'echo "adb $*" >> {log}\n'
                'case "$1" in\n'
                '  devices)\n'
                '    echo "List of devices attached"\n'
                f'    if [ -f {state} ]; then printf "emulator-5554\\tdevice\\n"; '
                'else printf "127.0.0.1:5555\\toffline\\nemulator-5554\\toffline\\n"; fi ;;\n'
                f'  shell) [ -f {state} ] ;;\n'
                '  *) exit 0 ;;\n'
                'esac\n'
            )
            (bin_dir / "docker").write_text(
                "#!/bin/sh\n"
                f'echo "docker $*" >> {log}\n'
                'case "$*" in *getprop*) echo 1 ;; esac\n'
            )
            (bin_dir / "sudo").write_text(
                "#!/bin/sh\n"
                f'echo "$*" >> {log}\n'
                f'case "$*" in *"systemctl restart instabox-android"*) touch {state} ;; esac\n'
            )
            (bin_dir / "systemctl").write_text("#!/bin/sh\necho inactive\nexit 3\n")
            (bin_dir / "sleep").write_text("#!/bin/sh\nexit 0\n")
            for f in bin_dir.iterdir():
                f.chmod(0o755)
            env = {"PATH": f"{bin_dir}:/usr/bin:/bin"}

            def heal(budget: str) -> subprocess.CompletedProcess[str]:
                return subprocess.run(
                    ["sh", "-c", ib.ADB_HEAL_SH + budget + "\nadb_heal"],
                    env=env, capture_output=True, text=True, timeout=60,
                )

            # A running step does not restart Android: only restart adbd, and fail if
            # that does not help
            proc = heal(ib.adb_budget_sh(600))
            self.assertEqual(proc.returncode, 1, proc.stderr)
            calls = log.read_text()
            self.assertIn("setprop ctl.restart adbd", calls)
            self.assertNotIn("systemctl restart", calls)
            # The phone is listed, so a second entry for it is never added
            self.assertNotIn("adb connect", calls)
            log.unlink()

            # Not enough time left for a boot: don't restart Android either
            proc = heal(ib.adb_budget_sh(200, allow_container_restart=True))
            self.assertEqual(proc.returncode, 1, proc.stderr)
            self.assertNotIn("systemctl restart", log.read_text())
            self.assertIn("not enough time left", proc.stderr)
            log.unlink()

            # Boot / install steps with enough time: restart adbd first, then Android
            proc = heal(ib.adb_budget_sh(600, allow_container_restart=True))
            self.assertEqual(proc.returncode, 0, proc.stderr)
            calls = log.read_text()
            self.assertIn("setprop ctl.restart adbd", calls)
            self.assertIn("systemctl restart instabox-android", calls)
            self.assertLess(calls.index("setprop ctl.restart adbd"), calls.index("systemctl restart instabox-android"))

    def test_ensure_box_ready_power_cycles_a_box_whose_clock_runs_backwards(self) -> None:
        def prepare(*clocks):
            readings = iter(clocks)

            def handle(cmd):
                out = ""
                if cmd[:2] == ["instabox", "ls"]:
                    out = '[{"name": "my-android"}]'
                elif "monotonic_ns" in cmd[-1]:
                    out = f"clock_backwards={next(readings)} worst_us=25373\n"
                return subprocess.CompletedProcess(cmd, 0, out, "")

            runner = FakeRunner(handle)
            with contextlib.redirect_stdout(io.StringIO()):
                ib.ensure_box_ready(runner, "my-android")
            return [c for c in runner.calls if c[:2] == ["instabox", "restart"]], runner.calls

        self.assertEqual(prepare(0)[0], [])
        restarts, calls = prepare(9999, 0)
        self.assertEqual(restarts, [["instabox", "restart", "my-android", "--timeout", "120s"]])
        # Android stops and the disks are flushed before the power goes
        self.assertIn("systemctl stop instabox-android; sync", calls[calls.index(restarts[0]) - 1][-1])
        with self.assertRaisesRegex(RuntimeError, "still runs backwards"):
            prepare(9999, 9999)

    def test_clock_check_reports_a_steady_clock(self) -> None:
        proc = subprocess.run([sys.executable, "-c", ib.CLOCK_CHECK_PY], capture_output=True, text=True, timeout=60)
        self.assertRegex(proc.stdout, r"^clock_backwards=\d+ worst_us=\d+$", proc.stderr)

    def test_adb_heal_gives_up_at_the_step_deadline(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            bin_dir = Path(tmp) / "bin"
            bin_dir.mkdir()
            (bin_dir / "adb").write_text(
                "#!/bin/sh\n"
                'case "$1" in devices) echo "List of devices attached"; printf "emulator-5554\\toffline\\n" ;; esac\n'
                "exit 0\n"
            )
            (bin_dir / "docker").write_text("#!/bin/sh\nexit 0\n")
            (bin_dir / "sleep").write_text("#!/bin/sh\nexit 0\n")
            for f in bin_dir.iterdir():
                f.chmod(0o755)
            proc = subprocess.run(
                ["sh", "-c", ib.ADB_HEAL_SH + ib.adb_budget_sh(30, allow_container_restart=True) + "\nadb_heal"],
                env={"PATH": f"{bin_dir}:/usr/bin:/bin"}, capture_output=True, text=True, timeout=60,
            )
            self.assertEqual(proc.returncode, 1)
            self.assertIn("step deadline reached", proc.stderr)
            self.assertNotIn("attempt 1", proc.stderr)

    def test_push_and_install_heals_adb_and_retries(self) -> None:
        runner = FakeRunner()
        ib.push_and_install_apk(runner, "my-android", Path("/tmp/x.apk"), "x.apk")
        install = [c for c in runner.calls if c[:2] == ["instabox", "exec"]][-1][-1]
        self.assertIn("adb_heal || true", install)
        self.assertIn("adb install -r /data/home/flutify_stage/x.apk", install)
        self.assertIn("for attempt in 1 2 3", install)
        self.assertIn("ADB_HEAL_CONTAINER_RESTART=1", install)
        self.assertIn("not enough time left in this step for another install attempt", install)

    def test_apply_inapp_downloaded_apk_if_needed_installs_from_cache(self) -> None:
        def handle(cmd):
            return subprocess.CompletedProcess(cmd, 0, "Success\n", "")

        runner = FakeRunner(handle)
        ok = ib.apply_inapp_downloaded_apk_if_needed(runner, "my-android")
        self.assertTrue(ok)
        self.assertEqual(len(runner.calls), 1)
        self.assertIn("cache/flutify-updates/download-*/*.apk", runner.calls[0][-1])
        self.assertIn("pm install -r /data/local/tmp/flutify_inapp_update.apk", runner.calls[0][-1])

    def test_apply_inapp_downloaded_apk_if_needed_falls_back_to_target_apk(self) -> None:
        def handle(cmd):
            if "cache/flutify-updates" in cmd[-1]:
                return subprocess.CompletedProcess(cmd, 1, "", "")
            return subprocess.CompletedProcess(cmd, 0, "Success\n", "")

        runner = FakeRunner(handle)
        ok = ib.apply_inapp_downloaded_apk_if_needed(
            runner,
            "my-android",
            target_apk=Path("/tmp/target.apk"),
        )
        self.assertTrue(ok)
        self.assertTrue(any(c[:2] == ["instabox", "cp"] for c in runner.calls))
        self.assertTrue(any("adb install -r" in c[-1] for c in runner.calls))

    def test_clean_environment_handles_suspend_timeout_gracefully(self) -> None:
        def handle(cmd):
            if cmd[:2] == ["instabox", "suspend"]:
                raise subprocess.TimeoutExpired(cmd, 120)
            return subprocess.CompletedProcess(cmd, 0, "", "")

        runner = FakeRunner(handle)
        ib.clean_environment(runner, "my-android", suspend=True)
        self.assertTrue(any(c[:2] == ["instabox", "suspend"] for c in runner.calls))

    def test_run_mock_e2e_waits_for_activity_service_and_retries_am_start(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            out_dir = Path(tmp) / "out"
            polls = iter(["", "", "e2e-done\n"])

            def handle(cmd):
                if cmd[:2] == ["instabox", "pull"]:
                    (out_dir / "metrics.json").write_text("{}", encoding="utf-8")
                done = next(polls) if "e2e-done" in cmd[-1] else ""
                return subprocess.CompletedProcess(cmd, 0, done, "")

            runner = FakeRunner(handle)
            with mock.patch.object(ib.time, "sleep"), contextlib.redirect_stdout(io.StringIO()):
                ib.run_mock_e2e_and_collect(runner, "my-android", out_dir)
            exec_calls = [c for c in runner.calls if c[:2] == ["instabox", "exec"]]
            # Launch, one short command per look at the result, then collect
            self.assertEqual(len(exec_calls), 5)
            self.assertIn("adb pull", exec_calls[-1][-1])
            script = exec_calls[0][-1]
            self.assertIn("service check activity", script)
            self.assertIn("Retrying am start", script)
            # When the device drops, recover with the bounded adb_heal instead of
            # wait-for-device, which never returns while offline
            self.assertIn("adb_heal || true", script)
            self.assertNotIn("wait-for-device", script)
            # Never restart Android from this step
            self.assertIn("ADB_HEAL_CONTAINER_RESTART=0", script)
            self.assertIn(f"+ {ib.E2E_LAUNCH_TIMEOUT - 20} ))", script)


if __name__ == "__main__":
    unittest.main()
