import os
from contextlib import redirect_stdout, redirect_stderr
from io import StringIO
from pathlib import Path
import re
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch

from script import check


class RepositoryChecksTests(unittest.TestCase):
    def test_swift_checks_fail_on_appkit_layout_errors_and_empty_test_selections(self):
        for message, expected in [
            ("Test Case 'A' passed.", 0),
            ("warning: No matching test cases were run", 1),
            ("warning: -[Suite testCard] : Conflicting constraints detected: <private>.", 1),
            ("The behavior of the UICollectionViewFlowLayout is not defined because:", 1),
        ]:
            with self.subTest(message=message), redirect_stdout(StringIO()) as output, redirect_stderr(StringIO()):
                code = check.run_swift([sys.executable, "-c", "import sys; print(sys.argv[1], file=sys.stderr)", message],
                                       os.environ)
                self.assertEqual(code, expected)
                self.assertIn(message, output.getvalue())

    def test_a_stalled_xctest_reports_its_name_and_fails_the_job(self):
        name = "Test Case '-[Suite testStalls]'"
        stub = "import time; print(\"" + name + " started.\", flush=True); time.sleep(30)"
        with redirect_stdout(StringIO()), redirect_stderr(StringIO()) as errors:
            code = check.run_swift([sys.executable, "-c", stub], os.environ, case_timeout=1)
        self.assertEqual(code, 124)
        self.assertIn(name, errors.getvalue())

    def test_ci_jobs_together_cover_the_default_checks(self):
        workflow = (check.ROOT / ".github/workflows/checks.yml").read_text()
        matrix = re.search(r"^\s*group: \[([^\]]+)\]", workflow, re.MULTILINE)
        self.assertIsNotNone(matrix)
        groups = [name.strip() for name in matrix[1].split(",")]
        self.assertCountEqual(groups, check.STANDARD_GROUPS)
        commands = [command for group in check.STANDARD_GROUPS for command in check.commands(group)]
        self.assertEqual(commands, list(check.commands("all")))

    def test_default_checks_are_serial_strict_and_cover_both_builds(self):
        commands = list(check.commands("all", coverage=True))
        self.assertEqual(commands[:3], list(check.commands("tooling")))
        self.assertIn("--locked", commands[0])
        self.assertIn("Tests/Tooling", commands[1])
        self.assertIn("script/check_icon_assets.py", commands[2])
        lint = list(check.commands("lint"))
        self.assertEqual(commands[3:5], lint)
        self.assertEqual(lint[0], ["./script/lint.sh"])
        self.assertIn("Tests/Tooling/swiftlint_rules.py", lint[1])
        debug, release, release_measurements = commands[5:]
        for command, config in [(debug, "debug"), (release, "release"), (release_measurements, "release")]:
            self.assertEqual(command[:4], ["swift", "test", "-c", config])
            self.assertIn("--no-parallel", command)
            self.assertIn("-warnings-as-errors", command)
            self.assertEqual("--enable-code-coverage" in command, config == "debug")
        for command in (debug, release):
            self.assertIn("--skip", command)
            self.assertNotIn("--filter", command)

    def test_grid_measurements_run_once_in_a_fresh_process_in_each_build(self):
        panel_tests = (check.ROOT / "Tests/SpinnetHostTests/PluginPagePanelTests.swift").read_text()
        suite = "PluginPageRenderingMeasurementTests"
        body = panel_tests.split(f"final class {suite}:", 1)[1].split("\n}", 1)[0]
        tests = re.findall(r"\bfunc (test\w+)\(", body)
        self.assertGreaterEqual(len(tests), 2)
        covered, = check.commands("debug", coverage=True)
        for group in ("debug", "release"):
            with self.subTest(group=group):
                commands = list(check.commands(group))
                self.assertEqual(len(commands), 2)
                main, measurements = commands
                self.assertIn("--skip-build", measurements)
                self.assertNotIn("--skip", measurements)
                self.assertNotIn("--filter", main)
                skipped = re.compile(main[main.index("--skip") + 1])
                isolated = re.compile(measurements[measurements.index("--filter") + 1])
                for name in tests:
                    identifier = f"SpinnetHostTests.{suite}/{name}"
                    self.assertRegex(identifier, skipped)
                    self.assertRegex(identifier, isolated)
                    self.assertNotRegex(identifier, covered[covered.index("--skip") + 1])
                other = "SpinnetHostTests.PluginPagePanelTests/testTheSearchFieldTypesAndDrivesTheGrid"
                self.assertNotRegex(other, skipped)
                self.assertNotRegex(other, isolated)

    def test_opt_in_selectors_exist_and_do_not_drop_other_tests_in_the_same_class(self):
        default, measurements = check.commands("debug")
        skipped = re.compile(default[default.index("--skip") + 1])
        isolated = re.compile(measurements[measurements.index("--filter") + 1])
        for group, selectors in check.GROUPS.items():
            command, = check.commands(group)
            included = re.compile(command[command.index("--filter") + 1])
            for selector in selectors:
                suite, _, method = selector.partition("/")
                files = list((check.ROOT / "Tests").glob(f"*/{suite}.swift"))
                self.assertEqual(len(files), 1, selector)
                tests = re.findall(r"\bfunc (test\w+)\(", files[0].read_text())
                self.assertTrue(tests, selector)
                if method:
                    self.assertIn(method, tests, selector)
                for name in tests:
                    identifier = f"{files[0].parent.name}.{suite}/{name}"
                    self.assertNotRegex(identifier, isolated)
                    owners = [key for key, members in check.GROUPS.items()
                              if suite in members or f"{suite}/{name}" in members]
                    self.assertLessEqual(len(owners), 1, identifier)
                    self.assertEqual(bool(skipped.search(identifier)), bool(owners), identifier)
                    self.assertEqual(bool(included.search(identifier)), group in owners, identifier)

    def test_an_inherited_export_or_probe_cannot_turn_a_normal_run_into_a_live_run(self):
        inherited = dict(SPINNET_TEST_WINDOWS_ON_SCREEN="1", SPINNET_UI_SNAPSHOT_ONSCREEN="1",
                         SPINNET_UI_SNAPSHOT_DIR="/tmp", SPINNET_PERF_PROBE="1", SPINNET_FAST_TESTS="1",
                         SPINNET_SUDO_ASKPASS_RUNNER="/tmp/runner", SPINNET_TEST_HOMEBREW_SUDO="1",
                         SPINNET_HOMEBREW_NATIVE_PROBE="1",
                         SPINNET_TEST_APP_SCRIPT_TARGET="other", SWIFTPM_TESTS_SKIP=".*",
                         CONFIGURATION_PICTURES="/tmp", MENU_PICTURES="/tmp")
        with patch.dict(os.environ, inherited, clear=True):
            for group in ("all", "debug", "release", "tooling", "lint", "desktop"):
                self.assertEqual(check.environment(group), {
                    "SPINNET_TEST_WINDOWS_ON_SCREEN": "0", "SPINNET_UI_SNAPSHOT_ONSCREEN": "0",
                    "NSUnbufferedIO": "YES",
                })
            performance, = check.commands("performance")
            self.assertIn("release", performance)
            self.assertEqual(check.environment("performance")["SPINNET_PERF_PROBE"], "1")
            self.assertNotIn("SPINNET_SUDO_ASKPASS_RUNNER", check.environment("homebrew"))
            self.assertNotIn("SPINNET_TEST_HOMEBREW_SUDO", check.environment("homebrew"))
            self.assertEqual(check.environment("authentication")["SPINNET_TEST_HOMEBREW_SUDO"], "1")

    def test_images_are_offscreen_in_a_fresh_folder(self):
        with tempfile.TemporaryDirectory() as root, patch.object(check, "ROOT", Path(root)):
            env = check.environment("snapshots")
            self.assertEqual(env["SPINNET_UI_SNAPSHOT_ONSCREEN"], "0")
            self.assertEqual(env["SPINNET_UI_SNAPSHOT_DIR"], env["CONFIGURATION_PICTURES"])
            self.assertTrue(Path(env["SPINNET_UI_SNAPSHOT_DIR"]).is_dir())
            command, = check.commands("snapshots")
            self.assertRegex("SpinnetHostTests.UISnapshotTests/testRuntimeMenuPanelOnScreen",
                             command[command.index("--skip") + 1])

    def test_only_the_checkout_checks_require_a_neighboring_plugins_repository(self):
        with tempfile.TemporaryDirectory() as root, patch.object(check, "ROOT", Path(root) / "Spinnet"):
            check.environment("all")
            with self.assertRaisesRegex(SystemExit, "SpinnetPlugins checkout"):
                check.environment("plugins")
            (Path(root) / "SpinnetPlugins/Plugins").mkdir(parents=True)
            self.assertEqual(check.environment("plugins")["SPINNET_TEST_WINDOWS_ON_SCREEN"], "0")

    def test_a_failed_check_stops_the_run_and_returns_its_status(self):
        with patch.object(sys, "argv", ["check.py"]), patch.object(subprocess, "run") as run:
            run.return_value.returncode = 17
            self.assertEqual(check.main(), 17)
            run.assert_called_once()
            self.assertEqual(run.call_args.kwargs["cwd"], check.ROOT)
            self.assertEqual(run.call_args.kwargs["stdin"], subprocess.DEVNULL)
