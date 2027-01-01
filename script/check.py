#!/usr/bin/env -S uv run --script
# /// script
# requires-python = ">=3.11"
# dependencies = []
# ///
"""Run the repository checks serially without taking over the desktop."""
import argparse
import os
from pathlib import Path
import re
import signal
import subprocess
import sys
import tempfile

ROOT = Path(__file__).resolve().parents[1]
STANDARD_GROUPS = ("tooling", "lint", "debug", "release")

# A whole class belongs here only when every method is an opt-in check.
GROUPS = {
    "snapshots": (
        "UISnapshotTests",
        "ConfigurationTransferTests/testPictures",
    ),
    "performance": (
        "SettingsPerformanceProbeTests",
        "ClipboardHistoryPerformanceProbeTests",
        "MenuLayersTests/testWhatEachChangeCosts",
    ),
    "plugins": (
        "OfficialPluginInstallTests/testTheGuideMatchesIconsFromCheckout",
        "PluginLibraryTwinTests/testWholePanelWithPluginsFromCheckout",
    ),
    "homebrew": (
        "HomebrewManagementNativeTests",
        "HomebrewReadBootstrapNativeTests",
        "HomebrewCommandOutputTests/testNativeVersionReadWithTheInstalledHomebrew",
        "HomebrewManagementReadTests/testNativeReadOnlyLinkPreviewIncludesRealKegMetadataWithoutChangingLinks",
        "HomebrewManagementReadTests/testActualLocalAutoremovePreviewNeverStartsAMutation",
        "HomebrewTaskProgressTests/testTerminalOutputSupportsHomebrewsActualDownloadRenderer",
    ),
    "desktop": (
        "HostWindowSpaceTests/testAPluginViewAppearsInFrontOfTheActiveApp",
        "HostActivityPresentationTests/testActualPanelWorkspaceVisibilityPausesNativeActivityUpdatesAndCloseLeavesEffectHeld",
        "HostRunSourcesNativeTests/testPanelVisibilityFollowsOcclusionDisplayAndActiveSessionThenCloses",
    ),
    "permissions": (
        "DesktopRunningAppsTests/testTheLiveMenuReadingFindsQuitWithinItsBound",
        "RealAppScriptRunnerTests/testOptInConsentedTargetAndOtherRunningApp",
    ),
    "authentication": (
        "HomebrewNativeCLITests/testSignedAskpassAcceptsActualSudoCallbackWithoutReadingCredentials",
        "HomebrewSystemAuthenticationTests/testNativeWorkerRefusesAnUnsignedParentBeforeAuthenticationOrExecution",
        "HomebrewSystemAuthenticationTests/testHomebrewSudoWithoutAControllingTerminalFallsBackToAskpass",
    ),
}


def selection(names):
    alternatives = [re.escape(name) + ("$" if "/" in name else "/") for name in names]
    return r"(?:^|\.)(?:" + "|".join(alternatives) + ")"


def environment(group):
    env = {k: v for k, v in os.environ.items()
           if not k.startswith(("SPINNET_", "MENU_PICTURES", "PAGE_MEASURE_"))
           and k not in {"CONFIGURATION_PICTURES", "SWIFTPM_TESTS_SKIP"}}
    # Without line flushing a stalled XCTest can hide the last 16 KiB of test names.
    env.update(SPINNET_TEST_WINDOWS_ON_SCREEN="0", SPINNET_UI_SNAPSHOT_ONSCREEN="0", NSUnbufferedIO="YES")
    if group == "performance":
        env["SPINNET_PERF_PROBE"] = "1"
    elif group == "plugins":
        if not (ROOT.parent / "SpinnetPlugins/Plugins").is_dir():
            raise SystemExit("The plugins checks require a SpinnetPlugins checkout beside this repository.")
    elif group == "snapshots":
        folder = ROOT / "tmp"
        folder.mkdir(exist_ok=True)
        output = tempfile.mkdtemp(prefix="snapshots-", dir=folder)
        print(f"Offscreen images in {output}", flush=True)
        env.update(SPINNET_UI_SNAPSHOT_DIR=output, CONFIGURATION_PICTURES=output)
    elif group == "homebrew":
        env.update(SPINNET_HOMEBREW_NATIVE_PROBE="1", SPINNET_HOMEBREW_BROWSER_NATIVE="1",
                   SPINNET_HOMEBREW_MANAGEMENT_NATIVE="1", SPINNET_PACKAGE_METADATA_NATIVE="1",
                   SPINNET_PUBLIC_METADATA_NATIVE="1", SPINNET_PREVIEW_METADATA_NATIVE="1",
                   SPINNET_PREVIEW_NATIVE="1", SPINNET_TEST_LOCAL_AUTOREMOVE_PREVIEW="1")
    elif group == "permissions":
        for key in ("SPINNET_TEST_APP_SCRIPT_TARGET", "SPINNET_TEST_APP_SCRIPT_OTHER"):
            if os.environ.get(key):
                env[key] = os.environ[key]
    elif group == "authentication":
        if not os.environ.get("SPINNET_SUDO_ASKPASS_RUNNER"):
            raise SystemExit("Set SPINNET_SUDO_ASKPASS_RUNNER to a signed packaged runner for the sudo checks.")
        env["SPINNET_SUDO_ASKPASS_RUNNER"] = os.environ["SPINNET_SUDO_ASKPASS_RUNNER"]
        env["SPINNET_TEST_HOMEBREW_SUDO"] = "1"
    return env


def commands(group, coverage=False):
    if group == "all":
        for name in STANDARD_GROUPS:
            yield from commands(name, coverage)
        return
    if group == "tooling":
        yield ["uv", "run", "--locked", "--script", "script/check_plugin_schemas.py"]
        yield ["uv", "run", "--no-project", "python", "-B", "-m", "unittest", "discover", "-s", "Tests/Tooling", "-v"]
        yield ["uv", "run", "--script", "script/check_icon_assets.py"]
        return
    if group == "lint":
        yield ["./script/lint.sh"]
        yield ["uv", "run", "--no-project", "python", "-B", "Tests/Tooling/swiftlint_rules.py"]
        return
    config = "release" if group in ("release", "performance") else "debug"
    command = ["swift", "test", "-c", config, "--disable-automatic-resolution", "--no-parallel",
               "-j", "4", "-Xswiftc", "-warnings-as-errors"]
    if config == "debug" and coverage:
        command.append("--enable-code-coverage")
    if group in GROUPS:
        command += ["--filter", selection(GROUPS[group])]
        if group == "snapshots":
            command += ["--skip", "UISnapshotTests/.*OnScreen$"]
        yield command
        return

    opt_in = [name for names in GROUPS.values() for name in names]
    if config == "debug" and coverage:
        # A second SwiftPM invocation would replace the first coverage report.
        yield command + ["--skip", selection(opt_in)]
        return

    # A fresh process keeps earlier AppKit tests out of the memory and frame timings.
    isolated = ["PluginPageRenderingMeasurementTests"]
    yield command + ["--skip", selection(opt_in + isolated)]
    yield command + ["--skip-build", "--filter", selection(isolated)]


def test_output(process, case_timeout):
    if not case_timeout:
        yield from process.stdout
        return

    def expired(*_):
        raise TimeoutError(f"{current} exceeded {case_timeout} seconds.")

    previous = signal.signal(signal.SIGALRM, expired)
    try:
        for line in process.stdout:
            if line.startswith("Test Case '"):
                signal.alarm(0)
                if line.rstrip().endswith(" started."):
                    current = line.rstrip().removesuffix(" started.")
                    signal.alarm(case_timeout)
            yield line
    finally:
        signal.alarm(0)
        signal.signal(signal.SIGALRM, previous)


def run_swift(command, env, *, case_timeout=0):
    # Both SwiftPM and XCTest can report these diagnostics with a successful exit.
    layout_errors = 0
    no_matches = False
    with subprocess.Popen(command, cwd=ROOT, env=env, stdin=subprocess.DEVNULL,
                          stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                          encoding="utf-8", errors="replace", start_new_session=bool(case_timeout)) as process:
        try:
            for line in test_output(process, case_timeout):
                print(line, end="", flush=True)
                if line.strip() == "warning: No matching test cases were run":
                    no_matches = True
                if ("Conflicting constraints detected:" in line
                        or "The behavior of the UICollectionViewFlowLayout is not defined" in line):
                    layout_errors += 1
        except TimeoutError as error:
            # The test runner and its helpers inherit SwiftPM's output pipe.
            os.killpg(process.pid, signal.SIGKILL)
            print(error, file=sys.stderr)
            return 124
        status = process.wait()
    if layout_errors:
        print(f"Found {layout_errors} AppKit layout errors. Check the preceding test names and messages.", file=sys.stderr)
    if no_matches:
        print("SwiftPM ran no matching tests. Check the test names and filters above.", file=sys.stderr)
    return status or int(bool(layout_errors) or no_matches)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("group", nargs="?", default="all",
                        choices=["all", *STANDARD_GROUPS, *GROUPS],
                        help="Default: tooling, lint, Debug and Release. Other groups require an explicit selection.")
    parser.add_argument("--coverage", action="store_true", help="Measure Debug code coverage.")
    args = parser.parse_args()
    if args.coverage and args.group not in ("all", "debug"):
        parser.error("--coverage requires all or debug")
    env = environment(args.group)
    for command in commands(args.group, args.coverage):
        print("+", " ".join(command), flush=True)
        if command[0] == "swift":
            status = run_swift(command, env, case_timeout=300 if env.get("GITHUB_ACTIONS") == "true" else 0)
        else:
            status = subprocess.run(command, cwd=ROOT, env=env, stdin=subprocess.DEVNULL).returncode
        if status:
            return status
    return 0


if __name__ == "__main__":
    sys.exit(main())
