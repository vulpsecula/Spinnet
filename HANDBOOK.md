# Spinnet Handbook

- **Use Spinnet** · [First launch](#getting-started) · [Open the Menu](#menu-triggers) · [Edit a Menu](#menu-editor) · [Install Plugins](#installing-plugins) · [Clipboard History](#clipboard-history)
- **Develop the Host** · [Build and run](#build-and-run) · [Spinnet Test](#spinnet-test) · [Configurations](#saved-configurations) · [Verification](#verification) · [Architecture](#architecture)
- **Distribute Spinnet** · [Source and binaries](#source-and-binaries) · [Package a release](#package-a-release) · [Licence](#licence)

For Plugin development, start with [PluginAPI](PluginAPI/README.md) and
[SpinnetPlugins](https://github.com/vulpsecula/SpinnetPlugins). The
[Glossary](GLOSSARY.md) defines the English and Simplified Chinese terms.

## Using Spinnet

### Getting started

The default Menu starts with eight empty Slots. The Host ships without
Plugins. If none are installed, the Welcome Guide opens on launch until
you complete or skip it.
Reopen it from **General → Open Welcome Guide**.

1. Review System Permissions and choose how to [open the Menu](#menu-triggers).
2. Select Official Plugins and choose **Install & Continue**. Recommended
   Plugins start checked. Leaving one checked agrees to its access without
   another prompt. For any others, one sheet lists the extra requests.
   Install accepts the whole selection. Cancel installs none. Each download
   shows progress and can be retried.
3. On an empty default Menu, the Starter Menu can fill Slots with installed
   Ready-to-Use Presets. You can also start empty. **Add a Plugin** walks
   through installing Smart Jump if needed and dragging it from the Library
   to the Menu. Existing Menu Items stay in place.
4. **Try It** runs real Actions on selected text. Try Smart Jump on a link,
   or Copy Selected Text and Paste if both are on the Menu. Practice is
   optional. **More Actions** plays a Lesson without executing the Actions.
5. **Open Menu Editor** becomes available once all installations have
   succeeded or failed.

### Menu triggers

Choose **Open Menu** at the foot of the Settings sidebar. Mouse, keyboard
and trackpad timings are independent. Using the trigger again closes an open
Menu immediately.

| Input | Setup | Timing and permissions |
| --- | --- | --- |
| Mouse | Side Button 1 by default. Record another button in Open Menu. | **Hold for** defaults to 0 s. Requires Accessibility. |
| Keyboard | Record a shortcut or choose modifiers and a key. | **Hold for** defaults to None. Without Accessibility the shortcut opens the Menu immediately. |
| Trackpad | Off by default. Choose Three Fingers or Four Fingers. | **Rest for** ranges from 0.25 to 1 s and defaults to 0.25 s. Requires Accessibility. |

#### Hold for

Set the mouse or keyboard delay from 0 to 1 second in 0.1-second steps.
At zero the Menu opens on press. Hold through the delay to open it at the
pointer's current location. Release earlier and the Current App receives the
original press, motion and release in order, including keyboard repeats.
A short side-button press can still go Back.

With mouse **Click & Drag**, selection starts where the Menu opens. Drag
to a Menu Item or Alternate Action and release to run it. Release outside
the Menu and Alternate Ring to cancel.

#### Trackpad

Land the chosen fingers together and hold still. A resting thumb is ignored.
Quick taps, swipes and pinches remain available to the system. After the
Menu opens, point with one finger and click or tap to run the Primary Action.
Secondary-click for Alternate Actions.

With **Click & Drag**, keep the fingers down, drag and lift to run the
selection. Lift without dragging to switch to pointing. The pointer follows
the selection. Spinnet uses system tracking during three-finger drag and
the trackpad's tracking speed otherwise. Open Menu flags conflicting gestures
such as Look Up, swipes and pinches using the same fingers.

### Menu Editor

In **Settings → Menu**, drag a [Library](#installing-plugins) Preset to a
Slot. A Setup-Required Preset opens a Configuration Sheet. Each Menu Item
has one Primary Action and can expose Alternate Actions from the same Plugin.
Editor Mode lets you edit without running them. Unavailable Actions keep
their Slots for repair.

**Save** commits the Configuration Sheet's changes together. If saving
fails, the draft stays open and the Host reports any failure to restore
credentials. **Cancel** discards the draft. Arrangement, Appearance and
trigger changes save automatically.

- **Name.** A Menu Item Alias applies to one Menu Item. Otherwise the name
  comes from the website, file, folder or App the Primary Action opens, or
  from the Plugin.
- **Icon.** The target's icon takes precedence over the Plugin Icon. A
  non-default Primary Action with its own Command Icon uses it if there is
  no target icon and the Plugin does not represent an App.
- **Custom icon.** Choose a system symbol, Lucide icon, target icon or
  picture. Search by symbol name even if it is absent from the list. A
  single-colour icon can take one of nine colours. Spinnet copies chosen
  pictures and removes unused copies on the next launch.

In **Settings → Appearance**, **Menu Size** scales the whole Menu.
The preview matches the size the Menu opens at on the same display.
If an edge is out of view, drag the preview to see it. The Menu centres
itself again when it fits. Use
**Hub Size** to resize just the centre and its App icon. Drag the slider or
enter a percentage from 60% to 140%. The default is 100%.

To run a Primary Action, open the Menu outside Settings and click its Menu
Item. **Settings → Appearance → Alternate Actions** offers two ways to
reach additional Actions.

- **Right Click** (default) opens a list.
- **Alternate Ring** opens an arc on right-click or when the pointer moves
  beyond the Menu Item's outer edge. Click an Action or release over it
  during Click & Drag. Move back inside the Menu or press Esc to close the
  ring. Unavailable Actions stay disabled. Only items with Alternate Actions
  have a ring. In Appearance, choose Alternate Ring to preview it. Move
  over a Slot to see its Alternate Actions without running them.

### App Overrides

Choose an App in the Menu Editor's App switcher, or add one from running
Apps or Applications. The App needs a bundle identifier. Its icon appears
in the centre. Changes apply only while that App is the Current App.

| To change this App's Menu | In the Menu Editor |
| --- | --- |
| Swap two Slots, leaving others in place | Drag one Slot onto the other. |
| Add a Slot | Click **+** for an empty Slot or drag a Preset between Slots. |
| Copy a Menu Item with its own configuration | Choose **Duplicate Slot** to insert a copy immediately clockwise. |
| Remove a Slot | Drag it off the Menu or choose **Delete Slot**. |
| Clear the contents and keep the Slot | Choose **Empty Slot for This App**. |
| Restore an inherited Menu Item | Choose **Reset to Default**. An App-only Slot has no default. |

Each Menu holds 1 to 12 Slots. Press ⌘Z to undo. Removing the App's Menu
restores the whole default Menu.

An App initially shares the default Slot arrangement. Dragging in the
default Menu reorders Slots along the ring. Apps sharing the arrangement
follow moves, additions and deletions, keeping overrides with their Slots.
If a deletion removes overrides, the undo message names the affected Apps.
Adding or removing a Slot for one App gives it its own arrangement.
Inherited Menu Items still follow the default until you override them.

### Installing Plugins

Browse published Plugins in **Settings → Menu → Marketplace**. Manage
installed Plugins in the **Library**. The same controls apply to Official
Plugins and Plugins from other sources.

1. Search the selected repository. **Add Repository** accepts a public
   GitHub `owner/name` or HTTPS repository URL. Removing a repository
   leaves its installed Plugins in place. The browser keeps the previous
   list during a refresh, offers Retry on failure and warns when more than
   1,000 releases may exist.
2. Click a listing for details, or double-click a Plugin in the Library.
   Details include Actions, access, release notes, version, size, source
   and identifier. The Host can download a package for inspection without
   installing or running it.
3. Choose **Install** for the newest compatible release. For a local
   package, use **Library → Install Plugin from File** in the options menu.
   Review the requested access and each purpose. You agree to all of it
   together. Additional installations wait their turn.
4. Choose **Show in Library** and drag the Preset to a Slot. Installing
   alone leaves the Menu unchanged.

**Installed** on a Marketplace listing offers removal. For updates, use the
Library. It records the Plugin Installation Source separately from the Update
Source. Older installations may have an unknown source.

### Plugin Updates

A Plugin with an Update Source can be checked even if it came from a file
or the Host refused to load it. The Host looks for a newer compatible
version with the same identity and Update Source. See [Update Source](PluginAPI/reference/update-source.md)
for GitHub tags, asset checks and version selection.

- **Update Plugins Automatically** is on by default. It checks at most once
  a day across launches and applies eligible updates. Turning it off cancels
  an automatic check in progress.
- **Check for Update** and **Check All for Updates** find versions. Choose
  **Update** or **Update All** to apply them.
- If a version needs broader access, the existing version stays installed.
  Review what changed in Settings. **Update** accepts the additional access.
  **Not Now** leaves the update available. Settings waits until opened to
  show a pending request.

Updates retain Plugin Storage, Plugin Settings, Menu Items and agreed
access. A failed check leaves the installed version in place. Library entries
explain refusals, connection failures and GitHub rate limits. For a retired
App interface, install the current package from the Marketplace.

The Library summary persists until opened or dismissed. Its options include
**Show Summary After Updates** and **Recent Updates**. Recent Updates shows
the latest five updates or failures. Choose **Show All** to scroll through
up to 20 records and **Show Fewer** to return to the latest five.

### Removing Plugins and clearing data

| Operation | What changes | What remains |
| --- | --- | --- |
| Remove a Plugin | Removes the package and forgets access. Choose whether to keep settings, storage and credentials if present. | Its Menu Items stay unavailable in their Slots. Reinstalling the same identity can reuse kept data and requires fresh agreement. |
| Clear Data | Removes settings, storage, credentials, added hosts and Host view preferences. | The package, agreed access and Menu Items remain. |

Both operations offer **Undo** for 8 seconds. Undoing removal restores the
Plugin, its data and access. **Privacy & Permissions → Plugin Data** lists
data for installed and removed Plugins. You can also remove individual
hosts added to a Plugin.

### Privacy and ongoing work

**Privacy & Permissions** manages Accessibility, Screen Recording, Sensitive
Data Collection and retained Plugin data. Review a Plugin's Capabilities in
its Library details. A Plugin with only partial access from an older version
of Spinnet must be granted the full set with **Allow** before its Actions run.

The Host records access and scope in `plugin-access.json`. At launch it keeps
consent for Refused Plugins and discards it for missing Plugins.

- Reading selected text or the clipboard, writing to the clipboard, typing
  into an App or moving a window requires a recent user action with that
  Plugin. Leaving a page open grants no ongoing access.
- A Plugin uses App Scripts to control a declared App within what that App
  permits. macOS asks for Automation access per App. Plugins cannot control
  command or automation hosts such as Terminal, Script Editor or Shortcuts,
  or open files in them.
- For a website icon the Host requests the site's front page and icon files
  over HTTPS without cookies. It omits the configured path and query and
  skips local network hosts. Icons refresh after seven days and leave the
  cache when no Menu Item uses the site.

#### Clipboard History

Collection starts off. In **Privacy & Permissions**, choose a retention of
one day, one week (default) or one month. Review excluded Apps and confirm
the first time you enable collection. Copies stay in owner-only storage on
this Mac. Turning collection off stops new copies and keeps existing ones
until expiry or deletion.

| Control | Effect |
| --- | --- |
| Row pin or **Pin Item** | Keep an entry above other matching results. Pinned entries never expire. |
| ⌘P in the list | Pin the selection, or unpin it if every selected entry is pinned. |
| **Pin the view** in the title bar | Keep the floating window open when focus moves or you paste. Entry order and expiry stay unchanged. |
| **Clear History** | Confirm deletion of all entries, including pinned copies. Undo within 8 seconds restores the entries and their pins. Empty history needs no confirmation. |

Unpinning restores the original expiry date. An overdue entry disappears
immediately and can be restored with **Undo**.

Opening this Host Surface requires no Capability and reveals nothing to the
requesting Plugin. Reading saved copies requires the type-scoped
`read_clipboard_history` Capability. Pins never extend the Plugin's normal
retention window.

#### Effects and Tasks

The Status Item shows ongoing work and offers **Stop**. Open a Task to see
its status, stage and output. Stopping requests cancellation without undoing
changes. Even a hidden Status Item appears while work is ongoing or ended
Tasks are retained.

General keeps ended Tasks for an hour by default. Choose immediate removal,
one day, seven days or indefinite retention, or clear individual Tasks or
all ended Tasks. The oldest ended entries make room for new Host Activities.

Homebrew changes require Host Confirmation. Homebrew runs as the current
user. When sudo needs a password, the signed askpass helper passes it to
sudo for system authentication. Spinnet neither stores it nor shares it with
Plugins. See the [authorization contract](PluginAPI/reference/homebrew-system-authorization.md).

### Language

In **General → Language**, choose System (default), English or 简体中文 and
relaunch. Plugin names, Commands, Plugin Settings and Plugin Views use the
Plugin's translations for the same preference, with English as the fallback.

### Spinnet updates

Released Official Builds use [Sparkle](https://sparkle-project.org). In
**About**, choose **Check Now** or adjust these settings.

| Setting | Default | Behaviour |
| --- | --- | --- |
| Check for Spinnet updates automatically | On | Checks daily. A result appears in About and first in the Status Item until installed or skipped, including after relaunch. |
| Download and install Spinnet updates automatically | Off | Requires automatic checks. Downloads in the background and installs on quit. |
| Receive beta updates | On for a pre-release, off otherwise | Includes pre-releases. Turning it off keeps the current beta until a newer release is available. |

Open an update to review changes and install it. Spinnet verifies the feed's
app identity and the signatures on the feed and download before installation,
then reopens. Source builds link to GitHub Releases in About and carry no feed.

## Development

### Build and run

Use macOS 13 or later and Xcode's Swift toolchain. For day-to-day work
and packaged-app acceptance, run the [launcher](script/build_and_run.sh)
from the repository root.

**Before switching entry points**, quit other Hosts. The launcher stops a
Host running from the selected path before rebuilding and replacing it.
Launch can migrate settings and save Plugin access.
Reserve `swift run SpinnetHost` for targeted debugging.

```sh
./script/build_and_run.sh --verify
```

| Goal | Launcher argument |
| --- | --- |
| Build and open | No arguments |
| Open in the background and check that the Host stays up for five seconds | `--verify`. Debug also reports installed Plugin versions from disk. Release checks startup only. |
| Package without quitting or opening the Host | `--package`. To keep the current bundle intact, choose another output folder with `SPINNET_DIST_DIR`. |
| Inspect other modes and flag order | `--help` |

For acceptance, confirm the running app's path and installed Plugin versions.
In Release, check versions in [Library → Plugin details](#installing-plugins).

#### Build identities

[SpinnetBuildIdentity](Sources/SpinnetCore/Configuration/SpinnetBuildIdentity.swift)
selects the data folder under `~/Library/Application Support/`. Each identity
has its own settings, System Permissions and Keychain prefix.

| App | Launcher selection | Bundle ID | Data folder |
| --- | --- | --- | --- |
| Development | Debug (default) | `com.vulpsecula.SpinnetHost.dev` | `Spinnet Dev` |
| Spinnet Test | `--test` (Debug) | `com.vulpsecula.SpinnetHost.test` | `Spinnet Test` |
| Spinnet | `SPINNET_BUILD_CONFIGURATION=release` | `com.vulpsecula.SpinnetHost` | `Spinnet` |

Development and Release both build to `dist/SpinnetHost.app` unless redirected.
On first use, Development copies an existing `Spinnet` folder if it has no
folder of its own. Both identities can adopt the settings of the preview
bundle used by 1.0.0-beta.1 and beta.2 once. Re-enter Plugin credentials and
Activation Codes, which remain tied to their original Keychain identity.

- **Official Build.** A leading `--official` or `SPINNET_OFFICIAL_BUILD=1`
  enables Trial and Activation independently of build configuration.
  Debug Official Builds offer **End Trial** and **Remove Activation** in
  General → Developer. Only an Official Build in Release carries the update feed.
- **Signing.** Set `SPINNET_CODESIGN_IDENTITY` to choose an identity. Otherwise
  the launcher prefers Vulpsecula Software, then Apple Development. Ad-hoc
  signing requires `SPINNET_ALLOW_ADHOC_SIGNING=1` and cannot retain
  Accessibility consent. See [Source and binaries](#source-and-binaries)
  for distribution.

### Spinnet Test

Quit the other Host first. Both would respond to the same triggers, so the
test launcher stops if another Host is running. The clipboard and other Apps
are shared. A test launch clears the previous test data before importing or
installing anything. It never copies data from the other identities.

```sh
./script/build_and_run.sh --test --verify
```

The app lives in `dist/test/SpinnetHost.app`. Reopening from inside Spinnet
Test keeps the current session's data. A crash leaves only its own data.

**Clean up after testing.** Run `./script/build_and_run.sh --test --erase`
only when finished. It quits Spinnet Test and removes its data, settings,
caches and Keychain items. System Permissions remain.

### Plugins for development

The packaged Host contains no Plugins and builds independently of
SpinnetPlugins. To start a fresh Spinnet Test with local packages, quit the
other Host and use this command in place of the empty test launch.

**Naming a directory agrees to every requested Capability.** The launcher
installs or updates every `.spinnetplugin` package in that directory, falling
back to its `Plugins/` folder. It uses the Library's installation path before
the Host opens. Updates preserve Plugin Storage.

```sh
./script/build_and_run.sh --test --install-plugins ../SpinnetPlugins --verify
```

Omit `--test` to change the Development app's saved Plugins. Installation,
import and export commands require Debug.

### Saved configurations

In **General**, export a `.spinnetconfig` file. The ZIP contains the Menu,
App Overrides, icons, Plugin packages, settings, storage, agreed access and
preferences. It excludes Plugin credentials, Clipboard History entries
and Activation.

**Before importing**, review changes to Plugin access and clipboard collection.
The new settings can start collection or shorten the retention period,
expiring older local entries. **Import and Relaunch** replaces the current
configuration. **Undo** in General restores the previous configuration
and entries lost to shorter retention.

To copy a development configuration into Spinnet Test, first export from the
matching **Development** bundle. Export uses the last build without quitting
or rebuilding it. It refuses a Release bundle at that path.

```sh
./script/build_and_run.sh --export-configuration ~/Desktop/Menu.spinnetconfig
```

For a Spinnet Test export, add `--test` before `--export-configuration`.
Quit the other Host before launching the test app. The command below clears
the previous test state. Command-line imports accept recorded access without
a review sheet and discard Undo. **Omitting `--test` replaces the Development
configuration.**

```sh
./script/build_and_run.sh --test --import-configuration ~/Desktop/Menu.spinnetconfig --verify
```

Import also accepts an unpacked folder for editing. In this mode the Host
skips checksum validation. Only Release registers Configuration Files with Finder.

## Verification

### Standard checks

Run focused checks locally with [uv](https://docs.astral.sh/uv/) and Xcode 27.3.
[GitHub Actions](.github/workflows/checks.yml) runs tooling, lint, Debug and
Release independently on pull requests, pushes to `main` and manual runs.
To reproduce the full run, `./script/check.py` runs those groups in order and
stops on failure. Each CI job has 60 minutes.
Debug and Release run the Grid rendering measurements in a fresh test process
using the same build. Debug with `--coverage` keeps them in the main run so
one report covers all standard tests.
If an XCTest case takes more than five minutes in CI, the log names the case
and the job fails.

Swift compiler warnings, empty test selections, AppKit constraint conflicts
and collection layout errors fail the run. [SwiftLint errors](.swiftlint.yml) block the lint job.
Lint warnings are advisory. [The launcher](script/lint.sh) downloads a pinned
SwiftLint archive into `.build/swiftlint` and checks its SHA-256 before each use.
No global installation is required.
Native permissions and packaged-app behaviour require separate verification.

| While working on | Focused check |
| --- | --- |
| Plugin schemas, Python tools and icon assets | `./script/check.py tooling` |
| Selected Swift files | `./script/lint.sh Package.swift Sources/SpinnetCore/Views/HostRunSources.swift` |
| Project-wide SwiftLint and rule fixtures | `./script/check.py lint` |
| Debug, optionally with coverage | `./script/check.py debug` or `./script/check.py debug --coverage` |
| Release | `./script/check.py release` |
| One SwiftPM test or suite | `swift test --filter LocalizationCompletenessTests` (substitute a test name) |
| Quick feedback while editing | `SPINNET_FAST_TESTS=1 swift test` skips slow cases. Use the default checks for full verification. |

Reserve `XCTSkipIf(SlowTests.skipped, …)` for timing budgets, real tools or
processes and repository-wide scans. For Xcode-native builds, diagnostics
and previews, follow [Development verification](AGENTS.md#development-verification).

The [schema checker](script/check_plugin_schemas.py) shares the conformance
matrix with `PluginSchemaCompositionTests` and validates Draft 2020-12
meta-schemas. It checks payload patterns and fails on unsupported patterns
or incomplete checks. It skips optional `format` assertions because Python's
regex validator cannot handle the published ICU properties.

### Desktop and data isolation

Default checks use [fixed Plugin fixtures](Tests/Fixtures/OfficialPlugins/).
XCTest windows are transparent and pass clicks through. Tests treat the
pointer as outside and leave the user's front App and keyboard alone.

- [HostScreenPresence](Sources/SpinnetWindowing/HostScreenPresence.swift)
  controls activation, activation policy and presentation outside
  `HostWindow` and `HostPanel`. `ScreenPresenceGuardTests` checks this boundary.
- [HostSystemInput](Sources/SpinnetWindowing/HostSystemInput.swift) blocks
  event taps, global monitors, hot keys and posting input under XCTest.
  [KeyboardGuard](Tests/KeyboardGuard/) protects keyboard focus when a
  panel becomes key. All test targets link it via `SpinnetTestSupport`.
- Use `TestDefaults` from [test support](Tests/Support/) for isolated
  preferences. `TestDefaultsGuardTests` checks for other suites.

The runner resets inherited `SPINNET_*` switches and selects the environment
for each group. Use direct `swift test --filter …` for per-test switches.
Only set `SPINNET_TEST_WINDOWS_ON_SCREEN=1` when deliberately inspecting
visible windows. The keyboard and system input guards still apply.

### Optional checks

Run `./script/check.py GROUP` explicitly for these checks. The default run
excludes them. Snapshots and performance probes use a neighbouring
SpinnetPlugins checkout when present and the fixed fixtures otherwise.

| Group | Scope and prerequisites |
| --- | --- |
| `snapshots` | Write offscreen images to a new directory under `tmp/`. Window Server captures are manual. |
| `performance` | Run Release performance probes. |
| `plugins` | Check Welcome Guide icons and the Library panel against a required neighbouring SpinnetPlugins checkout. |
| `desktop` | Check native window order and visibility on an active desktop. |
| `homebrew` | Read the local Homebrew inventory and public metadata, including network requests. |
| `permissions` | Read menus with existing Accessibility access. For App Scripts, set `SPINNET_TEST_APP_SCRIPT_TARGET` and `SPINNET_TEST_APP_SCRIPT_OTHER` to two running Apps' bundle IDs with Automation consent. |
| `authentication` | Exercise sudo and askpass. Set `SPINNET_SUDO_ASKPASS_RUNNER` to the signed packaged runner. |

### Localization

Keep Host-owned text in the [String Catalog](Sources/SpinnetHost/Resources/Localizable.xcstrings).
Use the English source as the key and add a `zh-Hans` translation using
the [Glossary](GLOSSARY.md#simplified-chinese).

- In the Host, use `localized(…)` or `localized(key:)` for English keys from
  Core. Leave Plugin-supplied text to the Plugin.
- For Host-owned text constructed in Core or Reviewed Tools, use `HostText`
  with `%@` for each argument. Keep names, versions and tool output verbatim.
  Render update failures with `localizedFailure(_:)`. Service failures sent
  through the Plugin interface stay in English.
- Mark non-interface literals with `// Not localized: <why>`.
  [LocalizationCompletenessTests](Tests/SpinnetHostTests/LocalizationCompletenessTests.swift)
  checks the Glossary, keys, arguments, terminology and catalog use. The
  launcher verifies the compiled resources with `--verify-localizations`.

To render Settings in Chinese offscreen, set `SPINNET_UI_LANGUAGE=zh-Hans`
and `SPINNET_UI_ARTIFACT_DIR` on a direct run of
`swift test --filter SettingsWindowControllerTests/testEverySettingsPageRendersAtTheWindowBoundary`.

### Developer tools

| Entry point | Purpose |
| --- | --- |
| `./script/build_and_run.sh --lifecycle-check` | Open the Debug lifecycle window. Temporary Actions exercise progress, timeout, cancellation and retry without editing the saved Menu. |
| [AX insertion matrix](script/ax_insertion_matrix.sh) | [Native insertion probe](Tools/AXInsertionProbe/). Use `--build-only` to build, sign and self-check without driving Apps. The default uses current sources. `--host a2` reproduces historical behaviour only. |
| [View Session measurements](script/measure_view_sessions.sh) | [Measure latency, memory and authority](Tools/ViewSessionMeasurement/) with the real helper. |
| [Lucide library builder](script/build_lucide_library.py) | Regenerate `LucideIcons.deflate` from the specified Lucide release. |

**General → Developer → Record Task logs** is off by default in Debug.
When enabled, the runner saves up to 20 sanitized lines per Task in
`TaskLogs/<activity_id>.log`. The newest 64 files are owner-only and limited
to 64 KiB each. Changes take effect on the next output or completion, so a
snapshot can include earlier output. Turning logging off or clearing Tasks
leaves existing files. Use **Reveal Data Folder** to remove them. Release
omits these logs. Task Output and recovery work independently.

## Architecture

### Repository layout

| Location | Responsibility |
| --- | --- |
| [Sources/](Sources/) | Host, shared modules and independently signed helpers. [Package.swift](Package.swift) defines targets and dependencies. |
| [PluginAPI/](PluginAPI/README.md) | Published reference, schemas, SDK and contract fixtures. `engines.spinnet` declares the compatible Host release range. |
| [Tests/](Tests/) | Behaviour tests, fixtures, isolation guards and Python tooling tests. |
| [script/](script/) and [Tools/](Tools/) | Build and check commands, Swift tools and probes. |
| `dist/` and `.build/` | Packaged apps, release outputs and rebuildable caches. |
| `tmp/` and `docs/` | Local working outputs and optional internal context. Neither is required in a clean checkout. |

Git ignores `dist/`, `.build/`, `tmp/` and `docs/`. Group temporary outputs
by run and remove them after recording results. Use [Spinnet Test cleanup](#spinnet-test)
for registered test state. See [AGENTS.md](AGENTS.md) for repository workflow.

### Documentation and module responsibilities

| When changing | Start here |
| --- | --- |
| Manifests, configuration, registration, Action editing, Menu geometry and storage | [SpinnetCore](Sources/SpinnetCore/) owns persistence, including Clipboard History. It defines `HostActionRunner` and validates Reviewed Tool requests. |
| AppKit Menu, Settings, triggers, clipboard collection, feedback and Host Command adapters | [SpinnetHost](Sources/SpinnetHost/) and [SpinnetWindowing](Sources/SpinnetWindowing/). |
| Welcome Guide checklist, Starter Menu and practice choices | [OfficialPlugins.swift](Sources/SpinnetHost/Settings/OfficialPlugins.swift) also supplies [Plugin details](Sources/SpinnetHost/Menu/PluginDetailsView.swift) when a manifest omits its explanation. |
| Plugin script execution | [SpinnetPluginHelper](Sources/SpinnetPluginHelper/). [SpinnetPluginTestKit](Sources/SpinnetPluginTestKit/README.md) runs scripts against recorded Host Service answers. Neither links the native tool execution module. |
| External App control | [SpinnetAppScriptRunner](Sources/SpinnetAppScriptRunner/) runs the Plugin's scoped App Scripts. |
| Reviewed Tool execution and Task recovery | [SpinnetReviewedTools](Sources/SpinnetReviewedTools/), [SpinnetToolTaskRunner](Sources/SpinnetToolTaskRunner/) and [SpinnetHomebrewAskpass](Sources/SpinnetHomebrewAskpass/). |
| Public limits | [PluginAPI](PluginAPI/README.md) defines the contract. [Budget tests](Tests/SpinnetCoreTests/DocumentedBudgetsTests.swift) compare it with types including `ScriptedActionBudgets` and `ClipboardHistoryBudgets`. |

#### Action execution

The Host serializes Actions and View Events per Plugin. It owns progress,
cancellation, deadlines and feedback. A scripted Action starts the Plugin's
helper on demand. Registration, idle time, opening the Menu and Host Commands
need no Plugin helper. Disabling, removing or updating the Plugin, revoking
access or shutting down the Host retires its helper.

[Standard actions](PluginAPI/reference/views.md#standard-actions) run in the
Host without sending a View Event. [View Events](PluginAPI/reference/views.md)
can carry user input or asynchronous results.

#### Trigger delivery

Mouse presses are intercepted and short presses replayed at the HID stage,
so utilities such as Mac Mouse Fix can apply their mappings. Replayed events
are marked to pass through Spinnet. Listener order is restored after a press
if filters change. Button recording installs a fresh listener immediately,
even with runtime triggers off. It consumes the recording gesture. Drivers
that consume input before Quartz are outside this mechanism.

A delayed keyboard shortcut uses an event tap with Accessibility. A
zero-delay shortcut or one without access uses a system hot key. The
trackpad uses public AppKit events only while enabled. Touches pass through.
During a trigger gesture, Spinnet suppresses clicks synthesized by
three-finger drag while those fingers remain down.

## Release and distribution

### Source and binaries

The complete source is on GitHub. Building Spinnet yourself is free. GPL
rights to read, modify, build and redistribute the source and to publish
compliant forks apply to all distributions, including sold binaries and
the Trial and Activation code. See [Licence](#licence).

The distribution package for Apple silicon Macs is a DMG on GitHub Releases.
The app uses the self-signed **Vulpsecula Software** certificate and is
unnotarized. On first open, macOS may require **System Settings → Privacy &
Security → Open Anyway**. Reuse the signing certificate across releases to
preserve Accessibility consent. With no Team ID, the login Keychain can ask
for the login password the first time each saved Plugin credential is used
by a new build. Back up the certificate and private key outside the repository.

An Official Build starts a 30-day Trial on first launch on a Mac. Afterwards
every feature keeps working. About shows the Trial state, and a launch
reminder appears at most once a day. **Buy Spinnet** opens pricing. Paste an
Activation Code in About to activate permanently. Verification is offline.
The Keychain retains the Trial start and code across reinstalls. A code that
no longer verifies falls back to the Trial. Source builds need no activation.

### Package a release

1. Start from a clean `main` checkout with the signing certificate, Sparkle
   key and `uv` available. The release label must match
   [`HostVersion.currentString`](Sources/SpinnetCore/Plugins/HostCompatibility.swift)
   and can include a pre-release suffix. Sparkle compares `CFBundleVersion`,
   derived from the commit count.
2. Run `./script/package_release.sh VERSION[-PRERELEASE] [--notes FILE]`.
   For example, `1.0.0-beta.1` corresponds to tag `v1.0.0-beta.1`. The
   optional Markdown file supplies release notes for the update window.
3. Check the [packager](script/package_release.sh) output in `dist/release/`.
   It builds an Official Build in Release without touching the running Host,
   verifies the signed `Spinnet.app` inside the unsigned DMG, writes the
   DMG's SHA-256 and signs `appcast.xml`. It extends the published
   [feed](https://spinnet.vulpsecula.com/appcast.xml) or starts a new one.
4. Publish the tag and DMG on GitHub Releases before publishing the feed on
   the website. Any hand edit to the signed feed invalidates its signature.

### Signing keys

**Updates.** The release Mac stores Sparkle's EdDSA key in the login
Keychain under `spinnet`. During initial setup, run the following command
and use the printed public key for `UPDATE_PUBLIC_KEY` in the launcher.

```sh
.build/artifacts/sparkle/Sparkle/bin/generate_keys --account spinnet
```

Back up the private key outside the repository. Without a Developer ID,
losing the key requires users to download a replacement build manually.

```sh
.build/artifacts/sparkle/Sparkle/bin/generate_keys --account spinnet -x ~/.spinnet/sparkle-signing.key
```

**Activation.** Use [SpinnetActivationSigner](Tools/ActivationSigner/) for
Activation Codes. Keep the private key and backup outside the repository.
For a new key, add the printed public key to
[`ActivationCodeVerifier.officialPublicKeys`](Sources/SpinnetCore/Activation/ActivationCode.swift).

```sh
swift run SpinnetActivationSigner generate-key --out ~/.spinnet/activation-signing.key
```

Manual issuance and website orders use separate keys. Keep retired public
keys trusted so earlier codes remain valid. If a private key is lost, issue
later codes with a new key.

```sh
swift run SpinnetActivationSigner sign --key ~/.spinnet/activation-signing.key --count 1
swift run SpinnetActivationSigner verify SPN1-…
```

## Licence

Copyright © 2026 Vulpsecula Software and the Spinnet contributors.

Spinnet is free software: you can redistribute it and/or modify it under the
terms of the **GNU General Public License, version 3 only**
(`GPL-3.0-only`), as published by the Free Software Foundation. The full text
is in [`LICENSE`](LICENSE).

Spinnet is distributed in the hope that it will be useful, but WITHOUT ANY
WARRANTY; without even the implied warranty of MERCHANTABILITY or FITNESS FOR
A PARTICULAR PURPOSE. See the GNU General Public License for more details.

`Sources/SpinnetCore`, `Sources/SpinnetHost`, `Sources/SpinnetPluginHelper`,
the remaining first-party application source, and the historical Host test
fixtures are covered by that licence unless a file states otherwise. The
exception is [`PluginAPI/`](PluginAPI/), the versioned Documented Plugin
Interface, which is published under the MIT licence in
[`PluginAPI/LICENSE`](PluginAPI/LICENSE) so that Plugins can copy its schemas
and type definitions.

### Plugins

A Plugin that is not based on Spinnet-Owned Code and reaches Spinnet only
through the Documented Plugin Interface in [`PluginAPI/`](PluginAPI/) keeps
its own licence. Running inside Spinnet does not place it under the GPL. Community Plugins may
use any OSI-approved open-source licence, and their authors keep their
copyright. Official Plugins are maintained separately in
[SpinnetPlugins](https://github.com/vulpsecula/SpinnetPlugins) under MIT; their
exact third-party notices remain applicable. The official Plugin registry is
for open-source Plugins.

### Third-party material

Third-party dependencies, third-party Plugins, and separately licensed assets
stay under their own licences. Spinnet claims no copyright over them.

### Contributions

Contributions are accepted under this repository's `GPL-3.0-only` licence.
There is no contributor licence agreement.

### Name and branding

The licence covers the code. It does not grant rights to the Spinnet name,
logo, or branding beyond accurate references to the project. Forks must not
present themselves as official Spinnet releases.
