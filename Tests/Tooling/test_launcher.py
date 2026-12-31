"""Exercise launcher argument and package boundaries in an isolated fake checkout."""
import json
import re
import os
import plistlib
from pathlib import Path
import shlex
import shutil
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch


ROOT = Path(__file__).resolve().parents[2]
HELPERS = {
    "SpinnetPluginHelper": None,
    "SpinnetToolTaskRunner": "task-runner",
    "SpinnetHomebrewAskpass": "homebrew-askpass",
    "SpinnetAppScriptRunner": "app-script-runner",
}
STUB = r'''
import json, os, shutil, sys
from pathlib import Path
name = Path(sys.argv[0]).name
args = sys.argv[1:]
with open(os.environ["LAUNCHER_TEST_LOG"], "a") as stream:
    stream.write(json.dumps({"tool": name, "args": args}) + "\n")
if name == "swift":
    if os.environ.get("LAUNCHER_TEST_STOP_AT_BUILD") == "1":
        sys.exit(79)
    build = Path(os.environ["LAUNCHER_TEST_BUILD"])
    build.mkdir(exist_ok=True)
    if "--show-bin-path" in args:
        print(build)
    elif "--product" in args:
        binary = build / args[args.index("--product") + 1]
        binary.write_text("#!" + sys.executable + "\n" + Path(__file__).read_text().split("\n", 1)[1])
        binary.chmod(0o755)
        resource = build / "Spinnet_SpinnetCore.bundle"
        resource.mkdir(exist_ok=True)
        (resource / "resource.rb").write_text("fixture")
        strings = build / "Spinnet_SpinnetHost.bundle/Contents/Resources/zh-Hans.lproj"
        strings.mkdir(parents=True, exist_ok=True)
        (strings / "Localizable.strings").write_text("fixture")
        (strings.parent / "StatusItemTemplate.pdf").write_text("fixture template")
        for name in ["HubSpinnetSubject.png", "StageVideo.mp4", "StageVideoDark.mp4",
                     "StagePoster.jpg", "StagePosterDark.jpg",
                     "LucideIcons.deflate", "Lucide-LICENSE.txt", "Sparkle-LICENSE.txt"]:
            (strings.parent / name).write_text("fixture")
        for part in ["Autoupdate", "Updater.app/Contents", "XPCServices/Installer.xpc"]:
            (build / "Sparkle.framework/Versions/B" / part).mkdir(parents=True, exist_ok=True)
elif name == "xcrun" and args[0] == "actool":
    resources = Path(args[args.index("--compile") + 1])
    (resources / "AppIcon.icns").write_text("fixture icon")
    (resources / "Assets.car").write_text("fixture compiled icon")
    Path(args[args.index("--output-partial-info-plist") + 1]).write_text("fixture icon metadata")
elif name == "xcrun" and "--show-sdk-version" in args:
    print("27.0")
elif name == "xcrun" and args[0] == "vtool":
    print("      sdk 27.0")
elif name == "xcrun" and args[0] == "otool":
    for path in ["/usr/lib/swift", "@loader_path", "/build machine/Products"]:
        print("          cmd LC_RPATH\n      cmdsize 32\n         path " + path + " (offset 12)")
elif name == "security":
    print('1) FIXTURE_ID "Apple Development: Fixture"')
    if os.environ.get("LAUNCHER_TEST_RELEASE_IDENTITY"):
        print('2) RELEASE_ID "Vulpsecula Software"')
elif name == "git":
    if "rev-parse" in args:
        print("fixture")
    elif "rev-list" in args:
        print(os.environ.get("LAUNCHER_TEST_COMMITS", "1234"))
elif name == "ditto":
    shutil.copytree(args[0], args[1], dirs_exist_ok=True)
elif name == "pgrep" and "-x" in args and os.environ.get("LAUNCHER_TEST_RUNNING"):
    print("4242")
elif name == "pgrep" and "-f" in args and os.environ.get("LAUNCHER_TEST_EXITED"):
    sys.exit(1)
elif name == "SpinnetHost" and "--report-installed-plugins" in args:
    print("com.example.fixture 1.2.3 Fixture")
'''


class LauncherTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory(prefix="spinnet launcher ")
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        self.script = self.root / "script/build_and_run.sh"
        self.script.parent.mkdir()
        shutil.copy2(ROOT / "script/build_and_run.sh", self.script)
        self.version_source = self.root / "Sources/SpinnetCore/Plugins/HostCompatibility.swift"
        self.version_source.parent.mkdir(parents=True)
        shutil.copy2(ROOT / "Sources/SpinnetCore/Plugins/HostCompatibility.swift", self.version_source)
        self.log = self.root / "commands.jsonl"
        self.stubs = self.root / "commands"
        self.stubs.mkdir()
        for name in ["swift", "security", "git", "pkill", "codesign", "ditto", "open", "pgrep", "sleep", "lldb", "xcrun"]:
            self.executable(self.stubs / name, STUB)
        # Opening an app is the one absolute command; point it at the stub so
        # no test can open a real app.
        launcher = self.script.read_text()
        self.assertEqual(launcher.count("/usr/bin/open "), 2)
        self.script.write_text(launcher.replace("/usr/bin/open ", shlex.quote(str(self.stubs / "open")) + " "))
        self.packages = self.root / "SpinnetPlugins checkout"
        package = self.packages / "Plugins/Example.spinnetplugin"
        package.mkdir(parents=True)
        (package / "manifest.json").write_text('{}')
        resources = self.root / "Resources"
        resources.mkdir(parents=True)
        (resources / "SpinnetHost.entitlements").write_text('fixture')
        (resources / "AppIcon.icon").mkdir()
        (resources / "AppIcon.icon/icon.json").write_text('{}')
        self.sentinel = self.root / "dist/SpinnetHost.app/sentinel"
        self.sentinel.parent.mkdir(parents=True)
        self.sentinel.write_text("existing app")

    @staticmethod
    def executable(path, body):
        path.write_text("#!" + sys.executable + "\n" + body)
        path.chmod(0o755)

    def launch(self, *args, **overrides):
        self.log.unlink(missing_ok=True)
        env = {key: value for key, value in os.environ.items()
               if not key.startswith(("SPINNET_", "LAUNCHER_TEST_"))}
        env.update(PATH=str(self.stubs) + os.pathsep + os.defpath,
                   LAUNCHER_TEST_LOG=str(self.log), LAUNCHER_TEST_BUILD=str(self.root / "built"))
        env.update(overrides)
        result = subprocess.run(["/bin/bash", str(self.script), *args], env=env,
                                cwd=self.temp.name, text=True, capture_output=True)
        commands = [json.loads(line) for line in self.log.read_text().splitlines()] if self.log.exists() else []
        return result, commands

    def test_help_leaves_the_existing_app_and_invokes_no_external_commands(self):
        for flag in ["--help", "-h"]:
            with self.subTest(flag=flag):
                result, commands = self.launch(flag, LAUNCHER_TEST_STOP_AT_BUILD="1")
                self.assertEqual(result.returncode, 0, result.stderr)
                self.assertIn("usage:", result.stdout)
                self.assertEqual(commands, [])
                self.assertEqual(self.sentinel.read_text(), "existing app")

    def test_bad_or_extra_arguments_are_rejected_before_any_side_effect(self):
        cases = [("--typo",), ("",), ("--package", "ignored"), ("--help", "ignored"),
                 ("--install-plugins",), ("--install-plugins", ""),
                 ("--install-plugins", str(self.packages), "--package"),
                 ("--install-plugins", str(self.packages), "--help"),
                 ("--install-plugins", str(self.packages), "--verify", "ignored"),
                 ("--verify", "--install-plugins", str(self.packages)),
                 ("--import-configuration",), ("--import-configuration", ""), ("--export-configuration",),
                 ("--import-configuration", str(self.packages), "--package"),
                 ("--test", "--import-configuration", str(self.packages), "--erase"),
                 ("--export-configuration", "file", "--verify"), ("--verify", "--export-configuration", "file"),
                 ("--import-configuration", str(self.packages), "--export-configuration", "file"),
                 ("--background-lifecycle-check",), ("--erase",), ("--official", "--erase"),
                 ("--test", "--erase", "ignored"), ("--test", "--test"), ("--test", "--official"),
                 ("--test", "--install-plugins", str(self.packages), "--erase"), ("--verify", "--test")]
        for args in cases:
            with self.subTest(args=args):
                result, commands = self.launch(*args, LAUNCHER_TEST_STOP_AT_BUILD="1")
                self.assertEqual(result.returncode, 2, result.stderr)
                self.assertIn("usage:", result.stderr)
                self.assertEqual(commands, [])
                self.assertEqual(self.sentinel.read_text(), "existing app")

    def test_invalid_release_version_is_rejected_before_touching_the_app(self):
        for source in ['public static let currentString = "01.0.0"\n',
                       'public static let currentString = "1.0.0-beta"\n',
                       'missing version\n']:
            with self.subTest(source=source):
                self.version_source.write_text(source)
                result, commands = self.launch("--package")
                self.assertNotEqual(result.returncode, 0)
                self.assertIn("cannot read the Host release version", result.stderr)
                self.assertEqual(commands, [])
                self.assertEqual(self.sentinel.read_text(), "existing app")

    def test_package_preserves_every_helper_and_signing_policy_without_restart(self):
        for identity, optin in [("FIXTURE_ID", "0"), ("-", "1")]:
            with self.subTest(identity=identity):
                result, commands = self.launch("--package", SPINNET_CODESIGN_IDENTITY=identity,
                                               SPINNET_ALLOW_ADHOC_SIGNING=optin)
                self.assertEqual(result.returncode, 0, result.stderr + result.stdout)
                products = [call["args"][-1] for call in commands if call["tool"] == "swift" and "--product" in call["args"]]
                self.assertEqual(set(products), {"SpinnetHost", *HELPERS})
                self.assertEqual(len(products), len(HELPERS) + 1)
                contents = self.root / "dist/SpinnetHost.app/Contents"
                self.assertEqual({path.name for path in (contents / "Helpers").iterdir()}, set(HELPERS))
                self.assertFalse((contents / "Resources/Spinnet_SpinnetCore.bundle").exists(),
                                 "An obsolete incremental-build bundle must not ship retired Ruby adapters")
                self.assertFalse((contents / "Resources/Plugins").exists(), "The app contains no Plugins")
                self.assertTrue((contents / "Resources/zh-Hans.lproj/Localizable.strings").exists(),
                                "The app carries the Host's String Catalog in its own resources")
                self.assertTrue((contents / "Resources/en.lproj").is_dir())
                self.assertEqual((contents / "Resources/AppIcon.icns").read_text(), "fixture icon")
                self.assertEqual((contents / "Resources/Assets.car").read_text(), "fixture compiled icon")
                self.assertEqual((contents / "Resources/StatusItemTemplate.pdf").read_text(), "fixture template")
                self.assertIn("<key>CFBundleIconFile</key>\n  <string>AppIcon</string>",
                              (contents / "Info.plist").read_text())
                self.assertIn("<key>CFBundleIconName</key>\n  <string>AppIcon</string>",
                              (contents / "Info.plist").read_text())
                icon_compile = next(call["args"] for call in commands if call["tool"] == "xcrun" and call["args"][0] == "actool")
                self.assertEqual(icon_compile[0], "actool")
                self.assertEqual(icon_compile[icon_compile.index("--minimum-deployment-target") + 1], "13.0")
                self.assertIn(["--verify-localizations"],
                              [call["args"] for call in commands if call["tool"] == "SpinnetHost"])
                signed = [call["args"] for call in commands if call["tool"] == "codesign" and "--sign" in call["args"]]
                self.assertEqual(len(signed), len(HELPERS) + 4)
                for name, suffix in HELPERS.items():
                    args = next(args for args in signed if args[-1] == str(contents / "Helpers" / name))
                    self.assertEqual(args[args.index("--sign") + 1], identity)
                    self.assertEqual("--options" in args, identity != "-")
                    if suffix:
                        self.assertEqual(args[args.index("--identifier") + 1], "com.vulpsecula.SpinnetHost.dev." + suffix)
                    else:
                        self.assertNotIn("--identifier", args)
                rpaths = [call["args"][1:3] for call in commands
                          if call["tool"] == "xcrun" and call["args"][0] == "install_name_tool"]
                self.assertEqual(rpaths, [["-delete_rpath", "@loader_path"], ["-delete_rpath", "/build machine/Products"],
                                          ["-add_rpath", "@executable_path/../Frameworks"]],
                                 "Without library validation the Host loads frameworks only from its own bundle")
                sparkle = str(contents / "Frameworks/Sparkle.framework")
                self.assertEqual([args[-1] for args in signed[-4:]],
                                 [sparkle + "/Versions/B/Autoupdate", sparkle + "/Versions/B/Updater.app", sparkle,
                                  str(contents.parent)], "Nested code is signed before what seals it")
                self.assertFalse((contents / "Frameworks/Sparkle.framework/Versions/B/XPCServices").exists())
                self.assertIn("<key>CFBundleVersion</key>\n  <string>1234</string>", (contents / "Info.plist").read_text())
                host_sign = next(args for args in signed if args[-1] == str(contents.parent))
                self.assertEqual(host_sign[host_sign.index("--entitlements") + 1], str(self.root / "Resources/SpinnetHost.entitlements"))
                self.assertNotIn("pkill", [call["tool"] for call in commands])

    def test_install_option_installs_every_package_through_the_host_before_opening(self):
        result, commands = self.launch("--install-plugins", str(self.packages), "--verify",
                                       SPINNET_CODESIGN_IDENTITY="FIXTURE_ID")
        self.assertEqual(result.returncode, 0, result.stderr + result.stdout)
        tools = [call["tool"] for call in commands]
        install = next(index for index, call in enumerate(commands)
                       if call["tool"] == "SpinnetHost" and call["args"][:1] == ["--install-plugins"])
        self.assertEqual(commands[install]["args"], ["--install-plugins", str(self.packages)])
        self.assertEqual([call["args"][:1] for call in commands if call["tool"] == "SpinnetHost"].count(["--install-plugins"]), 1)
        self.assertLess(tools.index("pkill"), install, "The running Host quits before its data changes")
        self.assertLess(max(index for index, tool in enumerate(tools) if tool == "codesign"), install)
        self.assertLess(install, tools.index("open"), "Packages install before the app opens")
        report = next(index for index, call in enumerate(commands)
                      if call["tool"] == "SpinnetHost" and call["args"] == ["--report-installed-plugins"])
        self.assertLess(tools.index("open"), report)
        self.assertIn("Running " + str(self.root / "dist/SpinnetHost.app"), result.stdout)
        self.assertIn("Installed Plugins, as saved on disk:\ncom.example.fixture 1.2.3 Fixture", result.stdout)

    def test_verify_reports_installed_plugin_versions_without_installing(self):
        outside = self.root / "other build"
        with patch.dict(os.environ, SPINNET_DIST_DIR=str(outside), SPINNET_BUILD_CONFIGURATION="release"):
            result, commands = self.launch("--verify", SPINNET_CODESIGN_IDENTITY="FIXTURE_ID")
        self.assertEqual(result.returncode, 0, result.stderr + result.stdout)
        self.assertFalse(outside.exists(), "An isolated test must ignore the caller's output directory")
        self.assertIn("-g", next(call["args"] for call in commands if call["tool"] == "open"))
        host_calls = [call["args"] for call in commands if call["tool"] == "SpinnetHost"]
        self.assertNotIn("--install-plugins", [args[0] for args in host_calls if args])
        self.assertEqual(host_calls.count(["--report-installed-plugins"]), 1)
        self.assertIn("Installed Plugins, as saved on disk:\ncom.example.fixture 1.2.3 Fixture", result.stdout)

    def test_release_verify_checks_one_running_app_without_calling_debug_commands(self):
        for args in [("--verify",), ("--official", "verify")]:
            with self.subTest(args=args):
                result, commands = self.launch(*args, SPINNET_BUILD_CONFIGURATION="release",
                                               SPINNET_UPDATE_PUBLIC_KEY="A" * 43 + "=")
                self.assertEqual(result.returncode, 0, result.stderr + result.stdout)
                opens = [call["args"] for call in commands if call["tool"] == "open"]
                self.assertEqual(len(opens), 1)
                host_calls = [call["args"] for call in commands if call["tool"] == "SpinnetHost"]
                self.assertNotIn(["--report-installed-plugins"], host_calls)
                self.assertIn("-g", opens[0])
                self.assertIn("Running " + str(self.root / "dist/SpinnetHost.app"), result.stdout)
                self.assertNotIn("Installed Plugins, as saved on disk:", result.stdout)

    def test_verify_fails_if_the_host_exits_in_either_configuration(self):
        for configuration in ["debug", "release"]:
            with self.subTest(configuration=configuration):
                result, commands = self.launch("--verify", SPINNET_BUILD_CONFIGURATION=configuration,
                                               LAUNCHER_TEST_EXITED="1")
                self.assertEqual(result.returncode, 1)
                self.assertIn("SpinnetHost exited", result.stderr)
                host_calls = [call["args"] for call in commands if call["tool"] == "SpinnetHost"]
                self.assertNotIn(["--report-installed-plugins"], host_calls)

    def test_release_rejects_the_debug_lifecycle_check_before_touching_the_app(self):
        result, commands = self.launch("--lifecycle-check", SPINNET_BUILD_CONFIGURATION="release",
                                       LAUNCHER_TEST_STOP_AT_BUILD="1")
        self.assertEqual(result.returncode, 2, result.stderr)
        self.assertEqual(commands, [])
        self.assertEqual(self.sentinel.read_text(), "existing app")

    def test_signs_with_the_release_certificate_when_it_is_installed(self):
        for release, expected in [("", "FIXTURE_ID"), ("1", "RELEASE_ID")]:
            with self.subTest(release=bool(release)):
                result, commands = self.launch("--package", LAUNCHER_TEST_RELEASE_IDENTITY=release)
                self.assertEqual(result.returncode, 0, result.stderr + result.stdout)
                identities = {call["args"][call["args"].index("--sign") + 1]
                              for call in commands if call["tool"] == "codesign" and "--sign" in call["args"]}
                self.assertEqual(identities, {expected})

    def test_only_an_official_build_compiles_activation_in_its_own_scratch_directory(self):
        official = ["--scratch-path", ".build/official", "-Xswiftc", "-DSPINNET_OFFICIAL_BUILD"]
        cases = [((), {}, False), (("--official",), {}, True), ((), {"SPINNET_OFFICIAL_BUILD": "1"}, True)]
        for args, env, is_official in cases:
            with self.subTest(args=args, env=env):
                result, commands = self.launch(*args, "--package", SPINNET_CODESIGN_IDENTITY="FIXTURE_ID", **env)
                self.assertEqual(result.returncode, 0, result.stderr + result.stdout)
                builds = [call["args"] for call in commands if call["tool"] == "swift"]
                self.assertEqual(len(builds), len(HELPERS) + 2)
                for build in builds:
                    self.assertEqual(build[1:5] == official, is_official, build)
                    self.assertEqual("-DSPINNET_OFFICIAL_BUILD" in build, is_official, build)

    def test_only_a_released_official_build_carries_an_update_feed(self):
        key = "A" * 43 + "="
        for official, configuration, updates in [("0", "debug", False), ("1", "debug", False),
                                                 ("0", "release", False), ("1", "release", True)]:
            with self.subTest(official=official, configuration=configuration):
                result, _ = self.launch("--package", SPINNET_CODESIGN_IDENTITY="FIXTURE_ID",
                                        SPINNET_OFFICIAL_BUILD=official, SPINNET_BUILD_CONFIGURATION=configuration,
                                        SPINNET_UPDATE_PUBLIC_KEY=key, SPINNET_RELEASE_LABEL="1.0.0-beta.9")
                self.assertEqual(result.returncode, 0, result.stderr + result.stdout)
                info = plistlib.loads((self.root / "dist/SpinnetHost.app/Contents/Info.plist").read_bytes())
                self.assertEqual(info["SpinnetReleaseLabel"], "1.0.0-beta.9")
                self.assertEqual(info["CFBundleShortVersionString"], "1.0.0", "Plugins compare the Host version")
                self.assertEqual("SUFeedURL" in info, updates)
                if updates:
                    self.assertEqual(info["SUPublicEDKey"], key)
                    for required in ["SUVerifyUpdateBeforeExtraction", "SURequireSignedFeed", "SURequireFeedBundleIdentifier"]:
                        self.assertIs(info[required], True)
                    self.assertIs(info["SUAllowsPackageUpdates"], False)

    def test_a_released_official_build_needs_a_key_a_build_number_and_a_matching_label(self):
        good = dict(SPINNET_CODESIGN_IDENTITY="FIXTURE_ID", SPINNET_OFFICIAL_BUILD="1",
                    SPINNET_BUILD_CONFIGURATION="release", SPINNET_UPDATE_PUBLIC_KEY="A" * 43 + "=")
        for change, message in [({"SPINNET_UPDATE_PUBLIC_KEY": "short"}, "Sparkle public key"),
                                ({"LAUNCHER_TEST_COMMITS": ""}, "CFBundleVersion"),
                                ({"SPINNET_RELEASE_LABEL": "2.0.0"}, "release label")]:
            with self.subTest(change=change):
                result, commands = self.launch("--package", **{**good, **change})
                self.assertNotEqual(result.returncode, 0)
                self.assertIn(message, result.stderr)
                self.assertNotIn("swift", [call["tool"] for call in commands])
                self.assertEqual(self.sentinel.read_text(), "existing app")

    def test_the_release_configuration_reaches_every_build_and_dist_can_move(self):
        dist = self.root / "release dist"
        for configuration, extra in [("release", {"SPINNET_DIST_DIR": str(dist)}), ("", {})]:
            with self.subTest(configuration=configuration):
                result, commands = self.launch("--package", SPINNET_CODESIGN_IDENTITY="FIXTURE_ID",
                                               SPINNET_BUILD_CONFIGURATION=configuration or "debug", **extra)
                self.assertEqual(result.returncode, 0, result.stderr + result.stdout)
                builds = [call["args"] for call in commands if call["tool"] == "swift"]
                for build in builds:
                    self.assertIn(["-c", configuration or "debug"], [build[i:i + 2] for i in range(len(build))], build)
                if configuration:
                    self.assertTrue((dist / "SpinnetHost.app/Contents/Info.plist").exists())
                    self.assertEqual(self.sentinel.read_text(), "existing app")

    def test_the_release_configuration_is_spinnet_and_debug_is_a_separate_app(self):
        identity = (ROOT / "Sources/SpinnetCore/Configuration/SpinnetBuildIdentity.swift").read_text()
        for configuration, bundle_id, prefix in [("release", "com.vulpsecula.SpinnetHost", "com.vulpsecula.SpinnetHost"),
                                                 ("debug", "com.vulpsecula.SpinnetHost.dev", "com.vulpsecula.SpinnetHost.dev")]:
            with self.subTest(configuration=configuration):
                self.assertIn(f'hostBundleIdentifier: "{bundle_id}",\n        identifierPrefix: "{prefix}"', identity)
                result, commands = self.launch("--package", SPINNET_CODESIGN_IDENTITY="FIXTURE_ID",
                                               SPINNET_BUILD_CONFIGURATION=configuration)
                self.assertEqual(result.returncode, 0, result.stderr + result.stdout)
                contents = self.root / "dist/SpinnetHost.app/Contents"
                self.assertIn(f"<key>CFBundleIdentifier</key>\n  <string>{bundle_id}</string>",
                              (contents / "Info.plist").read_text())
                signed = [call["args"] for call in commands if call["tool"] == "codesign" and "--identifier" in call["args"]]
                self.assertEqual({args[args.index("--identifier") + 1] for args in signed},
                                 {prefix + "." + suffix for suffix in HELPERS.values() if suffix})
                self.assertFalse((contents / "Library").exists(), "The app installs nothing as root")
        result, commands = self.launch("--package", SPINNET_BUILD_CONFIGURATION="fast",
                                       LAUNCHER_TEST_STOP_AT_BUILD="1")
        self.assertEqual(result.returncode, 2, result.stderr)
        self.assertEqual(commands, [])

    def test_a_test_build_is_an_app_of_its_own_beside_the_everyday_one(self):
        identity = (ROOT / "Sources/SpinnetCore/Configuration/SpinnetBuildIdentity.swift").read_text()
        test_id = "com.vulpsecula.SpinnetHost.test"
        self.assertIn(f'hostBundleIdentifier: "{test_id}",\n        identifierPrefix: "{test_id}"', identity)
        for args, scratch in [(["--test"], ".build/test"), (["--official", "--test"], ".build/official-test")]:
            with self.subTest(args=args):
                result, commands = self.launch(*args, "--install-plugins", str(self.packages), "--verify",
                                               SPINNET_CODESIGN_IDENTITY="FIXTURE_ID")
                self.assertEqual(result.returncode, 0, result.stderr + result.stdout)
                for build in [call["args"] for call in commands if call["tool"] == "swift"]:
                    self.assertEqual(build[build.index("--scratch-path") + 1], scratch)
                    self.assertIn("-DSPINNET_TEST_BUILD", build)
                    self.assertEqual("-DSPINNET_OFFICIAL_BUILD" in build, "--official" in args)
                info = plistlib.loads((self.root / "dist/test/SpinnetHost.app/Contents/Info.plist").read_bytes())
                self.assertEqual((info["CFBundleIdentifier"], info["CFBundleName"]), (test_id, "Spinnet Test"))
                signed = [call["args"] for call in commands if call["tool"] == "codesign" and "--identifier" in call["args"]]
                self.assertEqual({args[args.index("--identifier") + 1] for args in signed},
                                 {test_id + "." + suffix for suffix in HELPERS.values() if suffix})
                self.assertEqual(self.sentinel.read_text(), "existing app")
                for quit_call in [call["args"] for call in commands if call["tool"] == "pkill"]:
                    self.assertEqual(quit_call, ["-f", str(self.root / "dist/test/SpinnetHost.app/Contents/MacOS/SpinnetHost")])
                steps = [call["args"][0] if call["tool"] == "SpinnetHost" else call["tool"] for call in commands
                         if call["tool"] in ("SpinnetHost", "open") and call["args"][:1] != ["--verify-localizations"]
                         and call["args"][:1] != ["--verify-homebrew-transport"]]
                self.assertEqual(steps, ["--erase-test-data", "--install-plugins", "open", "--report-installed-plugins"])

    def test_erasing_a_test_build_only_quits_it_and_runs_its_own_erase(self):
        result, commands = self.launch("--test", "--erase")
        self.assertEqual(result.returncode, 1)
        self.assertEqual(commands, [])
        self.launch("--test", "--package", SPINNET_CODESIGN_IDENTITY="FIXTURE_ID")
        result, commands = self.launch("--test", "--erase")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual([call["tool"] for call in commands], ["pkill", "pgrep", "SpinnetHost"])
        self.assertEqual(commands[-1]["args"], ["--erase-test-data"])
        self.assertEqual(self.sentinel.read_text(), "existing app")

    def test_a_configuration_is_imported_into_the_erased_test_build_before_plugins(self):
        file = self.root / "a file.spinnetconfig"
        file.write_text("fixture")
        for source in [str(file), file.name]:
            result, commands = self.launch("--test", "--import-configuration", source, "--install-plugins", str(self.packages),
                                           "--verify", SPINNET_CODESIGN_IDENTITY="FIXTURE_ID")
            self.assertEqual(result.returncode, 0, result.stderr + result.stdout)
            steps = [call["args"][:1] if call["tool"] == "SpinnetHost" else call["tool"] for call in commands
                     if call["tool"] in ("SpinnetHost", "open") and not call["args"][0].startswith("--verify-")]
            self.assertEqual(steps, [["--erase-test-data"], ["--import-configuration"], ["--install-plugins"], "open",
                                     ["--report-installed-plugins"]])
            imported = next(call["args"][1] for call in commands if call["args"][:1] == ["--import-configuration"])
            self.assertTrue(os.path.isabs(imported) and os.path.samefile(imported, file))
        result, commands = self.launch("--test", "--import-configuration", "absent.spinnetconfig")
        self.assertEqual(result.returncode, 1)
        self.assertIn("missing configuration", result.stderr)
        self.assertEqual(commands, [])

    def test_exporting_runs_the_app_built_last_and_nothing_else(self):
        for args in [(), ("--test",)]:
            with self.subTest(args=args):
                result, commands = self.launch(*args, "--export-configuration", "out.spinnetconfig")
                self.assertEqual(result.returncode, 1)
                self.assertEqual(commands, [])
                built, _ = self.launch(*args, "--package", SPINNET_CODESIGN_IDENTITY="FIXTURE_ID")
                self.assertEqual(built.returncode, 0, built.stderr)
                result, commands = self.launch(*args, "--export-configuration", "out.spinnetconfig")
                self.assertEqual(result.returncode, 0, result.stderr)
                self.assertEqual([call["tool"] for call in commands], ["SpinnetHost"])
                self.assertEqual(commands[0]["args"][0], "--export-configuration")
                self.assertTrue(os.path.isabs(commands[0]["args"][1]))

    def test_export_never_launches_a_release_left_in_the_development_bundle_path(self):
        result, _ = self.launch("--package", SPINNET_BUILD_CONFIGURATION="release")
        self.assertEqual(result.returncode, 0, result.stderr)
        result, commands = self.launch("--export-configuration", "out.spinnetconfig")
        self.assertEqual(result.returncode, 1)
        self.assertIn("Debug", result.stderr)
        self.assertEqual(commands, [])

    def test_only_a_release_opens_configuration_files(self):
        for configuration, opens in [("debug", False), ("release", True)]:
            self.launch("--package", SPINNET_BUILD_CONFIGURATION=configuration, SPINNET_CODESIGN_IDENTITY="FIXTURE_ID")
            info = plistlib.loads((self.root / "dist/SpinnetHost.app/Contents/Info.plist").read_bytes())
            self.assertEqual("CFBundleDocumentTypes" in info, opens)
            if opens:
                declared = info["UTExportedTypeDeclarations"][0]
                self.assertEqual(declared["UTTypeTagSpecification"]["public.filename-extension"], ["spinnetconfig"])
                self.assertEqual(info["CFBundleDocumentTypes"][0]["LSItemContentTypes"], [declared["UTTypeIdentifier"]])

    def test_a_test_build_does_not_start_beside_another_spinnet_or_quit_it(self):
        result, commands = self.launch("--test", LAUNCHER_TEST_RUNNING="1")
        self.assertEqual(result.returncode, 1)
        self.assertIn("another Spinnet is running", result.stderr)
        self.assertNotIn("swift", [call["tool"] for call in commands])

    def test_no_other_build_erases_saved_data(self):
        for args in [("--verify",), ("--official", "--verify"), ("--test", "--package")]:
            with self.subTest(args=args):
                _, commands = self.launch(*args, SPINNET_CODESIGN_IDENTITY="FIXTURE_ID")
                self.assertNotIn(["--erase-test-data"], [call["args"] for call in commands])
        result, commands = self.launch("--test", SPINNET_BUILD_CONFIGURATION="release")
        self.assertEqual(result.returncode, 2)
        self.assertEqual(commands, [])

    def test_release_packaging_rejects_a_label_that_is_not_the_host_version(self):
        version = re.search(r'currentString = "([0-9.]+)"', self.version_source.read_text()).group(1)
        package = self.script.parent / "package_release.sh"
        shutil.copy2(ROOT / "script/package_release.sh", package)
        for label in ["9.9.9", version + "beta", version + "-", "v" + version, ""]:
            with self.subTest(label=label):
                result = subprocess.run(["/bin/bash", str(package), label], text=True, capture_output=True,
                                        env=dict(os.environ, PATH=str(self.stubs) + os.pathsep + os.defpath,
                                                 LAUNCHER_TEST_LOG=str(self.log)))
                self.assertEqual(result.returncode, 2, result.stderr)
                self.assertFalse(self.log.exists())

    def test_bad_official_build_requests_are_rejected_before_any_side_effect(self):
        for args, env in [(("--official", "--official"), {}), (("--package", "--official"), {}),
                          (("--package",), {"SPINNET_OFFICIAL_BUILD": "yes"})]:
            with self.subTest(args=args, env=env):
                result, commands = self.launch(*args, LAUNCHER_TEST_STOP_AT_BUILD="1", **env)
                self.assertEqual(result.returncode, 2, result.stderr)
                self.assertEqual(commands, [])
                self.assertEqual(self.sentinel.read_text(), "existing app")

    def test_missing_install_directory_is_rejected_before_building(self):
        result, commands = self.launch("--install-plugins", str(self.root / "missing"), "--verify")
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("missing Plugin package directory", result.stderr)
        self.assertEqual(commands, [])
        self.assertEqual(self.sentinel.read_text(), "existing app")

    def test_ad_hoc_signing_requires_optin_before_building(self):
        result, commands = self.launch("--package", SPINNET_CODESIGN_IDENTITY="-")
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("ad-hoc signing is disabled", result.stderr)
        self.assertEqual(commands, [])
        self.assertEqual(self.sentinel.read_text(), "existing app")


if __name__ == "__main__":
    unittest.main()
