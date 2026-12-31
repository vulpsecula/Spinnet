# Spinnet Handbook

This handbook covers using and developing the Host. Plugin authors should
start with the [Documented Plugin Interface](PluginAPI/README.md); package
behaviour and Plugin development live in
[SpinnetPlugins](https://github.com/vulpsecula/SpinnetPlugins).

## Using Spinnet

A first launch without a saved Menu starts with eight empty Slots. A launch with
no Plugin installed opens the Welcome Guide, which walks through System
Permissions and how to open the Menu, offers the Official Plugins as a checklist
with the recommended ones checked, has the user add one more Plugin and run
Spinnet once, then shows more Actions. Install & Continue downloads each checked
Plugin's newest acceptable version from SpinnetPlugins, every row with its own
progress, failure and Retry. Checking a recommended Plugin agrees to its access;
when others are checked too, one sheet lists what those ask for: Install
installs everything checked, Cancel nothing. If the default Menu is empty, the
Starter Menu is placed next, unless the user chose an empty one. Add a Plugin
then goes through the Marketplace and the Library: the user drags Smart Jump
onto the default Menu, which keeps what its Slots hold, after installing it
there if it was left unchecked. In Try It the user opens the real Menu with
their own trigger and runs what is on it, on a text they select first: Smart
Jump on one with a link, and Copy Selected Text and Paste when the Menu has
both; each part is ticked off as it really happens, and none has to be done to
go on. A step whose parts are all done continues by itself after a moment,
unless the user went back to it. The last step, More Actions, is played, not
run: Window Position and Clipboard History, which work in every App, then
Finder's Actions on an App Override and Go to Directory in an Open panel. Open
Menu Editor waits, and says so, until every install the guide started has
installed or failed, so no lookup or review is left behind the closed guide.
Once completed or skipped it does not open by itself again; General's Open
Welcome Guide reopens it. Open Settings → Menu and add a Plugin's Preset to a
Slot. Each Menu Item has one Primary Action and optional Alternate Actions.
Settings → Appearance chooses how to reach them: Right Click (the default) opens
the Action list. Alternate Ring opens an arc of Alternate Actions when the
pointer moves past the Menu Item's outer edge or the Item is right-clicked. Move
back into the Menu or press Esc to close the ring; click an available Action to
run it. With Click & Drag, release over an Action to run it, or elsewhere
outside the Menu to cancel. Items without Alternate Actions have no ring, and
unavailable Actions remain visible but disabled. Its Configuration Sheet saves
or cancels edits together; Menu arrangement, appearance and triggers save
automatically. The sheet's icon picker offers system symbols, Lucide icons, the
icons of what the Menu Item opens and, with Choose, a picture of the user's own,
and nine colours for an icon in a single colour. Typing the name of any system
symbol finds it, listed or not. Spinnet keeps a copy of a picture, so the icon
stays when the original file is moved or deleted, and removes copies no Menu
Item uses at the next launch. Unavailable Actions keep their Slots and can be
repaired in Settings.

`script/build_lucide_library.py` writes the picker's Lucide icons,
`LucideIcons.deflate`, from the Lucide release it names.

To customize the Menu for one App, choose it in the Menu Editor's App
switcher or add it from running Apps or Applications. The App needs a bundle
identifier. Its icon appears in the centre of the Menu. Edits here apply only
while that App is the Current App. They leave the default Menu and other Apps
unchanged.

Drag a Slot onto another to swap their contents for this App. The Slots in
between stay put. Click + to add an empty Slot, or drag a Preset from the
Library between two Slots. Drag a Slot off the Menu to remove it, or
right-click it and choose Delete Slot. To keep the Slot but clear its
contents, choose Empty Slot for This App.

Right-click an occupied Slot and choose Duplicate Slot to insert a copy
immediately clockwise from it. The copy has its own Menu Item Configuration.
Each Menu can have 1 to 12 Slots. Press ⌘Z to undo a change.

An App starts with the default Menu's Slots. Adding or deleting a Slot for
the App gives it its own arrangement. Slots inherited from the default Menu
still follow changes to their Menu Items until you override them. Choose
Reset to Default to restore that link. Slots added just for the App have no
default to restore. Removing the App's Menu restores the entire default Menu.

Dragging in the default Menu rearranges Slots along the ring. Apps that
still share that arrangement follow additions, moves and deletions, keeping
their App Overrides with the corresponding Slots. When deleting a Slot also
deletes App Overrides, the undo message names the affected Apps.

Mouse Side Button 1 opens the Menu by default. Change the mouse trigger or
record or enter a keyboard shortcut in Open Menu, at the foot of the Settings
sidebar. The Library
contains Plugins, including those whose Commands directly call Host Services.
Spinnet itself contains no Plugins: install a package from the Library. Official
Plugins from [SpinnetPlugins](https://github.com/vulpsecula/SpinnetPlugins)
are installed, updated and removed like any other Plugin; the Host's fixed list
of them, in `OfficialPlugins.swift`, only feeds the Welcome Guide's checklist.

Without a mouse, choose Trackpad → Three Fingers or Four Fingers in Open Menu
(off by default). Rest that many fingers on the trackpad,
landing together and staying still, for the time under Rest for (0.25 s by
default and never less, separate from the mouse and keyboard's Hold for), and the Menu opens at the pointer; a tap of the same fingers on an
open Menu closes it. Then point with one finger to select, click or tap to
run the Primary Action, and secondary-click (a two-finger tap) for the
Alternate Actions. A resting thumb is not counted, and quicker taps, swipes
and pinches stay with the system. With Click & Drag, once the Menu has
opened keep the fingers down, drag to a Menu Item and lift to run it, or lift
without dragging to point instead; landing them on an open Menu closes it.
The pointer moves with the selection, so the next Menu opens where this one
ended. When three-finger drag is on, the system already moves the pointer
with those fingers, and the selection follows it with the system's own
tracking; otherwise Spinnet moves the pointer itself, accelerating fast
motion like the pointer and scaled by the trackpad's tracking speed. Spinnet
reads the touches through public AppKit events and never holds them back
from the App; only while the fingers that opened or closed the Menu stay
down does it keep from the App the clicks three-finger drag makes with them.
It needs the same Accessibility permission as the mouse trigger, and reads
the trackpad only while a trackpad trigger is chosen and Spinnet is on.
Settings names system gestures that use the same fingers: Look Up & data
detectors set to a three-finger tap and, with Click & Drag, swipes or
pinches of the same finger count.

Beside the Library on the Menu page, Marketplace lists published Plugins from
SpinnetPlugins. Add Repository accepts another public GitHub repository as
`owner/name` or an HTTPS GitHub repository URL; added repositories are saved
and can be removed from the browser without removing their installed Plugins.
Search the selected repository and choose Install. Spinnet downloads the newest
compatible release; when it asks for access, a sheet lists all of it, the most
serious first and each with what the Plugin uses it for, and Install agrees to
it. There are no switches: a Plugin gets everything on the list and nothing
else, and removing it takes that back. An already installed Plugin is
marked Installed and is updated from its own Update Source instead; click
Installed to remove it. Plugins chosen while another installs wait for their
turn. Installing does not place a Menu Item in a Slot: the row then offers Show
in Library, which leads to the Plugin's card there, to drag onto the Menu.
Install Plugin from File, in the Library's options, chooses a local package.

Click a published Plugin, or double-click a Plugin in the Library, for its
details: the Actions it contains, the access it has, its release notes, and
its version, size, source and identifier. Before a Plugin is installed, its
Actions and access are read from its downloaded package, which is neither
installed nor run.
The browser reads published releases on request, shows failures and lets the
user retry; a list that is already there stays meanwhile. The list is limited
to the first 1,000 releases, with a notice when more may exist.

Each Library entry shows where its installed package was obtained: a local
package, a GitHub repository, or an unknown source for older installs that did
not record one. The installation source is separate from the Update Source
declared in the package. Removing a Plugin that has Plugin Settings, Plugin
Storage or credentials offers to keep them; one that has none is removed at
once. What the user agreed to is forgotten in either case, and its Menu Items
stay unavailable in their Slots. For 8 seconds, Undo brings the Plugin back
with its data and access. A later install can use data the user kept, but asks
for the access again. Privacy & Permissions → Plugin Data lists what installed
and removed Plugins keep, and under a Plugin the hosts the user added for it,
each with its own Remove. Clear Data removes settings, storage, credentials,
those hosts and Host view preferences, while leaving the installed package, its
access and Menu Items in place, and can be undone the same way.

A Plugin whose access the user has not agreed to in full shows Allow on its
Library card and in its details, and none of its Actions run until then. That
happens after moving from a Spinnet that had a switch for each access, with
one of them off.

### Hold for

Hold for, in the Open Menu panel (0 to 1 s in stops of 0.1 s, 0 by default), lets the trigger
keep its usual job. At 0 the Menu opens on the press, as it always has. Above
0, Spinnet holds the press back: held for the delay, the Menu opens where the
pointer is then and the press never reaches the App; released sooner, the
original press, any motion and the release go to the Current App in their
original order, so a short Side Button 1 press still goes Back. Re-delivered
events are marked, and Spinnet's own trigger lets them through. Mouse presses
are intercepted at the HID stage, before utilities such as Mac Mouse Fix can
consume them, and short presses are re-delivered at that same stage so those
utilities can still perform their click assignments. This lets a short press
go Back through Mac Mouse Fix while holding the same button opens the Menu
without also going Back. Spinnet checks for newly installed or enabled
HID button filters and recovers its listening order after the current press
finishes. Starting mouse-button recording in Settings immediately inserts a
fresh listener ahead of existing filters, even while runtime triggers are
switched off. The recording press, its drag and its release never open the
Menu or run another utility's mapping. This does not cover drivers that
consume input before the Quartz event stream. A trigger press while the Menu
is open closes it at once; the delay governs opening only.

The keyboard shortcut follows the same rule with its original key events,
autorepeats included. With a delay it is read from Spinnet's event tap
instead of being registered as a system hot key, so it needs Accessibility;
without that permission, or at 0, it stays a hot key that opens at once;
General says so next to the delay when a shortcut is set without Accessibility.

With Click & Drag, the delay comes first: a press-drag-release shorter than
the delay is a short press and goes to the App, motion included. Once the Menu
opens, drag selection measures from where it opened, so motion during the
delay is not a selection. The trackpad trigger has its own Trackpad Opening
Delay, at least 0.25 s, and follows the same rule: the fingers must stay down
and still for it before the Menu opens at the pointer, and a drag selects
only from there. Lifted or moved sooner, nothing opens and the touches, which
Spinnet never holds back, stay with the App and the system.

### Plugin Updates

A Plugin that declares an Update Source, a GitHub repository, offers Check for
Update on its Library entry, however it was installed, even when this Host
refused to load it. The check asks GitHub's public API for that repository's
tags starting `<plugin-id>/v`, looks up their releases newest first, and
offers the highest newer version it accepts: same Plugin identity and Update
Source, a strictly greater SemVer version, a compatible Host range, and a
package downloaded over HTTPS from the repository's release asset. The
top of the Library then says which versions were applied and what failed,
until you open it or dismiss it, also across launches. Show Summary After
Updates in the Library's options turns that off. Plugin Storage, Plugin
Settings, Menu Items and what the user agreed to are kept.
A refused version, being offline or GitHub's rate limit is shown on the
Library entry, and the installed version keeps working. A Plugin without an
Update Source shows no update controls. A Plugin refused for a retired App interface is replaced with its current version from the Marketplace.

Update Plugins Automatically, in the Library's options (on by default), checks
each Plugin with an Update Source at most once a day across launches and
applies accepted updates. Turning it off cancels an automatic check in progress.
The Library's Check All for Updates and a Library entry's Check for Update only
find updates: each one shows on its Plugin until it is applied with Update, or
with Update All. An update applies at once unless its version asks for more
access. Then the installed version stays as it is and a sheet lists the new
access: Update agrees to it and applies the update, and Not Now leaves the
update available. If Settings is closed, the sheet waits until you open it. Tags are listed once per repository. Recent Updates, in the
Library's options, shows the last 20 applied updates and failures and
notes when a version asks for more access. Authors publish releases
as described in [Update Source](PluginAPI/reference/update-source.md).

### Spinnet updates

A released Official Build updates itself through
[Sparkle](https://sparkle-project.org). About's "Check for Spinnet updates
automatically" (on by default) reads Spinnet's update feed once a day, and
Check Now reads it at once. An update found by the daily check opens no
window: it is shown on About and first in the Status Item, also after a
relaunch, until it is installed or skipped. Opening it shows what is new and
downloads, verifies and installs it, then reopens Spinnet. "Download and
install Spinnet updates automatically" (off by default) downloads it in the
background and installs it when Spinnet quits. "Receive beta updates" offers
pre-releases too; until it is changed, it is on in a pre-release and off in a
release. Turning it off stops offering betas but keeps the running one, until
a newer release comes out.

The feed and each download must carry a valid signature from Spinnet's update
key, and the feed must name this app. A source build carries no feed and never
updates itself, so it is never replaced by an Official Build, which has a
Trial; its About page links to the releases on GitHub.

### Language

General's Language chooses System (the default), English or 简体中文 for
Spinnet's own text, and offers Relaunch: the choice is saved as the app's
preferred language and applies from the next launch. Plugin-supplied text,
such as Plugin names, Command titles, Plugin Settings labels and Plugin View
content, uses the Plugin's own translations when available, following the
same language preference. English is the fallback. The Settings window is
translated; the remaining Host surfaces follow.

### Privacy and ongoing work

Privacy & Permissions holds the macOS System Permissions, Sensitive Data
Collection and what Plugins keep. A Plugin's Capabilities are agreed to when it
is installed, all together, and shown in its details in the Library. The Host
saves what the user agreed to for each Plugin, with what each Capability
reached, in `plugin-access.json`; a version that reaches further needs their
agreement before it is installed. Removing a Plugin forgets it. Startup keeps
what was agreed to for Refused Plugins and drops that of Plugins no longer
installed. Menu Items of a Plugin that is not installed stay in their Slots as
unavailable until a Plugin with the same identity is installed.

Two limits hold whatever the user agreed to. No Plugin controls an App whose
job is to run commands or automate the Mac, such as Terminal, Script Editor or
Shortcuts, or opens a file in one. And a Plugin reads the selected text or the
clipboard, writes to it, types into or moves a window only in answer to
something the user just did with that Plugin, never on its own while a page is
open.

A Plugin that controls another App runs its own App Scripts. The Capability
covers whatever that App lets scripts do, and macOS asks once per App before
Spinnet may control it.

Clipboard History collection defaults off. When enabled, the Host retains
copies locally in owner-only storage. Click a row's pin to keep that copy at
the top of matching results, or press ⌘P in the list to pin or unpin a
selection. Pinned items never expire. Unpinning restores the original expiry
date, so an overdue item disappears immediately. Clear History removes pinned
items too.

A Plugin needs a type-scoped `read_clipboard_history` Capability to read copies
and can read them only within the normal retention period, even when pinned.
Opening the Host-rendered history window needs no Capability. The user reads
their own data there and the Plugin learns nothing from the window.

A Menu Item that opens a website shows that site's icon. Spinnet fetches it
from the site over HTTPS, asking only for its front page and icon files,
without cookies and never for the configured address. The icon is kept in
Spinnet's caches, asked for again after 7 days, and deleted once no Menu Item
opens the site. Hosts on the local network are not contacted.

The Status Item shows ongoing Effects and Tasks and offers their Stop
controls. Open a Task there to see its live status, stage and output in
a Host window. Ended Tasks stay listed with their outcome for one hour by default.
General can change this to immediately, one day, seven days, or never; clear one
Task or use Clear Ended Tasks at any time. Retained history is bounded, and the
oldest ended entries make room for new Host Activities. A hidden Status Item
appears for ongoing work and remains visible while ended Tasks are retained.
Reviewed Homebrew Tasks use typed, scoped requests and Host
confirmation before package changes. Native Homebrew runs as the current
user; system sudo/PAM owns authentication where needed. Spinnet does not save
passwords or share them with Plugins; when sudo needs one, its signed askpass
passes it directly to sudo. The [authorization contract](PluginAPI/reference/homebrew-system-authorization.md)
describes this interface.

## Build and run

The project requires macOS 13 or later and Xcode's Swift toolchain. Use the
packaged app for normal development:

```sh
./script/build_and_run.sh
```

The launcher signs with the self-signed "Vulpsecula Software" certificate
when it is in the Keychain, otherwise an Apple Development identity, or uses
`SPINNET_CODESIGN_IDENTITY`. An ad-hoc build requires the explicit
`SPINNET_ALLOW_ADHOC_SIGNING=1` opt-in and cannot establish persistent
Accessibility consent. Launcher modes are listed by
`./script/build_and_run.sh --help`; their implementation lives in
[the launcher](script/build_and_run.sh).

The launcher's debug configuration builds a development app,
`com.vulpsecula.SpinnetHost.dev`, which keeps its saved data in
`~/Library/Application Support/Spinnet Dev`. A release
(`com.vulpsecula.SpinnetHost`) uses `Spinnet` there and its own System Permissions
and settings, so both can be installed on one Mac. The first development launch copies an existing
`Spinnet` folder once. 1.0.0-beta.1 and beta.2 shipped as
`com.vulpsecula.SpinnetHost.preview`; both identities adopt its settings once. Keychain items are not adopted:
the betas' items trust only the beta app, so each identity keeps its Activation
Code and Plugin credentials under its own prefix and beta users enter them
again.
[SpinnetBuildIdentity](Sources/SpinnetCore/Configuration/SpinnetBuildIdentity.swift)
and the launcher hold the identities.

Reserve `swift run SpinnetHost` for targeted debugging. Quit existing Hosts
before switching entrypoints because they share saved user data. Confirm the
running app path and Plugin versions when reporting packaged-app acceptance.
Launch can write what the user agreed to for each Plugin and migrate existing
settings, even before the user edits a Menu.

### Spinnet Test

To try Spinnet or a Plugin without touching the saved data you use, run a test
build:

```sh
./script/build_and_run.sh --test --install-plugins ../SpinnetPlugins --verify
./script/build_and_run.sh --test --erase
```

It is a separate app, Spinnet Test (`com.vulpsecula.SpinnetHost.test`), in
`dist/test`, with its own data folder, settings, caches and Keychain items. It
starts empty at every launcher run, copies nothing from another Spinnet, and
`--erase` quits it and erases what it saved; a crash leaves only its own data.
Reopening Spinnet from inside the app keeps the data, as a relaunch should.
System Permissions are granted to it once. The clipboard and other Apps are
still shared. Quit the Spinnet in use first: both would answer the same trigger,
and the launcher stops rather than quit it for you.

### Saved configurations

A `.spinnetconfig` file, exported from General or with the launcher, sets up a
test build in one step:

```sh
./script/build_and_run.sh --test --export-configuration ~/Desktop/Menu.spinnetconfig
./script/build_and_run.sh --test --import-configuration ~/Desktop/Menu.spinnetconfig --verify
```

The file is a ZIP of the saved data: the Menu and its icons, the Plugin packages
with their settings and storage, and the preferences. It leaves out Plugin
credentials, Clipboard History entries and Activation. `--import-configuration`
also takes a folder the file was unpacked into, whose checksums are not
checked, so it can be edited; it agrees to everything the file says was agreed
to. `--export-configuration` uses the app built last and changes nothing.
Without `--test` both use your development app's saved data, and importing
replaces it. Only a release opens these files from Finder.

### Plugins for development

The packaged app contains no Plugins. Official packages live in the
independent MIT repository
[SpinnetPlugins](https://github.com/vulpsecula/SpinnetPlugins); the Host has no
submodule, SwiftPM or packaging dependency on it. To try local packages,
install them through the path a user takes:

```sh
./script/build_and_run.sh --install-plugins ../SpinnetPlugins --verify
```

`--install-plugins DIR` installs or updates every `.spinnetplugin` package in
`DIR`, or in `DIR/Plugins` for a SpinnetPlugins checkout, into the user's saved
data before the app opens; after `--test` they go into Spinnet Test instead. Naming the folder agrees to everything its Plugins
ask for. An update keeps Plugin Storage. `--verify` reports the installed Plugin versions, as saved on disk,
once the app has stayed up. Both modes write or read your real saved data.
A leading `--official` builds an [Official Build](#source-and-binaries) instead
of a source build.

## Verification

Run `./script/check.py` with [uv](https://docs.astral.sh/uv/) and Xcode 27
to run the same checks as GitHub Actions. It checks the Plugin schemas, Python
tools and icon assets, then builds and tests Debug and Release in sequence.
Swift compiler warnings and AppKit constraint or collection layout errors
fail the run. Use `./script/check.py debug --coverage` for Debug coverage,
`./script/check.py release` for Release only, or `./script/check.py tooling`
to check the tools and assets without building the Host.

The following groups run separately. None is part of the default checks.

| Argument to `./script/check.py` | Scope |
| --- | --- |
| `snapshots` | Export offscreen images to a new folder under `tmp/`. Window Server captures stay manual. |
| `performance` | Run the Release performance probes. |
| `plugins` | Check the Guide icons and Library panel against a neighboring SpinnetPlugins checkout. |
| `desktop` | Check native window order and visibility on an active desktop. |
| `homebrew` | Read the installed Homebrew inventory and public metadata, including network requests. |
| `permissions` | Read menus with existing Accessibility access. Set `SPINNET_TEST_APP_SCRIPT_TARGET` and `SPINNET_TEST_APP_SCRIPT_OTHER` to two running Apps' bundle IDs with existing Automation consent to check App Scripts. |
| `authentication` | Exercise sudo and askpass with `SPINNET_SUDO_ASKPASS_RUNNER` set to the signed packaged runner. |

Default checks use the Plugin fixtures in `Tests/Fixtures/OfficialPlugins`.
Snapshots and performance probes use a neighboring SpinnetPlugins checkout
when present and the same fixtures otherwise. They leave installed Plugins alone.

Use `swift test --filter …` for individual package tests. Direct SwiftPM
runs keep each test's own environment switches. For Xcode-native builds,
tests and diagnostics, follow [development verification](AGENTS.md#development-verification).

While editing, `SPINNET_FAST_TESTS=1 swift test` skips the tests that take
seconds: timing budgets, real processes and tools on this Mac, and scans of the
whole repository. Each calls `XCTSkipIf(SlowTests.skipped, …)` from
`Tests/Support/SlowTests.swift`; mark a new test that way only for one of those
reasons. Report the full `swift test` run, never the fast one.

A test run stays out of the way: under XCTest, Host windows are ordered in as
usual but drawn fully transparent and let clicks through, and Spinnet never
activates itself or another App, so the front App keeps focus. `HostScreenPresence` in
`Sources/SpinnetWindowing` is the only place that activates, changes the
activation policy or shows a window that is not a `HostWindow` or `HostPanel`;
`ScreenPresenceGuardTests` fails on any other path. A panel can take the
keyboard without activating its App, so `Tests/KeyboardGuard` keeps the user's
keys where they are while a test's window is key; every test target gets it
through `SpinnetTestSupport`. `HostSystemInput` blocks global hot keys, event taps,
global monitors and posting system events under XCTest, even with visible test
windows. Host windows also report the pointer as away from
them, so where the user's pointer is cannot change a result. To watch a run's
windows, set `SPINNET_TEST_WINDOWS_ON_SCREEN=1`; the keyboard still stays with
the user.
Tests open their settings with `TestDefaults` from `Tests/Support`, which keeps
them in a temporary folder; `TestDefaultsGuardTests` fails on any other suite.
Passing package tests does not establish native permissions or actual App
behaviour. Report native acceptance with the change being verified.

With [uv](https://docs.astral.sh/uv/), run schema and tooling checks without
building the macOS Host:

```sh
uv run --locked --script script/check_plugin_schemas.py
uv run --no-project python -B -m unittest discover -s Tests/Tooling -v
```

The schema checker reads the same current conformance fixture matrix as
`PluginSchemaCompositionTests` and validates every schema's Draft
2020-12 meta-schema structure. It reports actual payload/check/schema counts
and fails on mismatches or incomplete checks. Optional `format` annotations
are not asserted: Python's regex-format checker cannot validate the published
ICU Unicode properties. Payload `pattern` constraints still execute; an
unsupported pattern fails the check rather than counting as an expected
refusal. The Python suite also covers packaging, the development install
option and developer-tool entry points.

Host-owned interface text comes from
`Sources/SpinnetHost/Resources/Localizable.xcstrings`, looked up with
`localized(...)` (or `localized(key:)` for SpinnetCore's English), never for
Plugin-supplied text. English source text is the key; each key needs a
`zh-Hans` translation using the Chinese recorded for its terms in
[GLOSSARY.md](GLOSSARY.md#simplified-chinese). Host-owned text built outside
the Host, such as a Host Confirmation from SpinnetCore or the Reviewed Tools,
is a `HostText`: its key is the English with `%@` per argument, and names,
versions and tool output stay verbatim. Plugin Update and Spinnet release
check failures and the Plugin updater's refusal reasons are `HostText`s too,
shown with `localizedFailure(_:)`; a reset time is written in the interface
language. Failures a Host Service returns
through the Plugin interface stay English, as SpinnetCore's do; the Host
localizes the failures it shows itself. `LocalizationCompletenessTests`
fails on a missing translation, a mismatched argument, a different term, a
`HostText` key without a translation, or interface text in a Host source that
bypasses the catalog; every `Sources/SpinnetHost` file is scanned except those
it lists as showing no interface text. Mark a literal that is not interface
text `// Not localized: <why>`. The launcher
copies the compiled catalog into the app's own resources and checks it with
`--verify-localizations`. `SPINNET_UI_LANGUAGE=zh-Hans` with
`SPINNET_UI_ARTIFACT_DIR` renders the Settings pages in Chinese from
`testEverySettingsPageRendersAtTheWindowBoundary`.

For scripted Action progress, timeout, cancellation and explicit retry checks,
`./script/build_and_run.sh --lifecycle-check` opens the Debug-only lifecycle
window with temporary Actions. Saved Menu configuration stays unchanged;
the window is excluded from release builds.

### Developer tools

`script/` holds command entry points and build or validation orchestration.
`Tools/` holds the Swift implementations of developer-only probes.

In a development build, General → Developer offers Record Task logs, off by
default. When on, the runner saves a snapshot of up to 20 sanitized lines per
Task in the data folder's `TaskLogs/<activity_id>.log`; Reveal Data Folder
locates the data folder in Finder. Each file is at most 64 KiB, the folder and
files are owner-only, and the 64 most recently updated files are kept. These snapshots
survive clearing Tasks and can be deleted from Finder. Turning the setting on
or off affects Tasks already running under this version on their next output
or when they end. Enabling can include recent output from before the change;
disabling leaves previously recorded files intact. Task Output and recovery
continue independently. Release builds do not record these developer files.

| Entry point | Implementation | Purpose |
| --- | --- | --- |
| [`script/ax_insertion_matrix.sh`](script/ax_insertion_matrix.sh) | [`Tools/AXInsertionProbe/`](Tools/AXInsertionProbe/) | Native insertion checks using current Host sources by default; `--build-only` builds, signs and self-checks the probe. |
| [`script/measure_view_sessions.sh`](script/measure_view_sessions.sh) | [`Tools/ViewSessionMeasurement/`](Tools/ViewSessionMeasurement/) | Current View Session latency, memory and authority measurements using the real helper. |

The insertion matrix's explicit `--host a2` mode reproduces historical Host A2.
It establishes historical results, not acceptance of the current Host.

## Repository layout

| Location | Responsibility |
| --- | --- |
| `Sources/` | Production modules and independently signed runtime helpers. |
| `PluginAPI/` | Public Plugin contract: reference, schemas, SDKs and deterministic contract fixtures. |
| `Tests/` | Behaviour tests, test-only executable fixtures and Python tooling regressions. |
| `script/` | Build, validation and measurement command entry points. |
| `Tools/` | Developer-only probe and measurement sources. |
| `dist/` | The packaged Host app. |
| `.build/` | Rebuildable compiler and verification caches. |
| `tmp/` | Local task and verification working outputs, grouped by task or run. |
| `docs/` | Optional local agent workflows, ADRs and internal rationale. |

The output, cache, state and local `docs/` directories above are Git-ignored.
Keep temporary outputs under one named task or run directory.
After reviewing the results, record what matters in `docs/` or the commit and
remove the working copies. Retain only the currently needed task tracker
while work is active. Build caches can be recreated; registered test state
needs its dedicated cleanup flow.

### Documentation and module responsibilities

The [README](README.md) introduces the product; this handbook covers usage and
development; [AGENTS.md](AGENTS.md) supplies agent workflow instructions;
[GLOSSARY.md](GLOSSARY.md) defines domain terms. `PluginAPI/` is the sole
published Plugin interface. Plugins declare Host SemVer compatibility through
`engines.spinnet`; all compatible packages use the current interface. Its README indexes the
reference, schemas, `sdk/` sources and contract fixtures. Interface changes
belong there. Local `docs/` supplies optional internal context; a clean
checkout uses the committed documentation, source and tests.

`SpinnetCore` owns manifest/configuration validation, Plugin registration,
Action editing, persistence, Menu geometry, the Clipboard History Store and
the `HostActionRunner` seam. It keeps Reviewed Tool request models and input
validation, while `SpinnetReviewedTools` owns concrete tool discovery, execution
and historical Task recovery. The Plugin helper and public TestKit depend on
Core without linking that execution module.

`SpinnetHost` owns the AppKit overlay, triggers, settings, common Host Command
adapters, clipboard collection and feedback. Its Action dispatcher owns the
invocation queues shared by Actions and View Events. Configuration Sheets
persist before publishing their new Menu state; a failed save keeps the draft
open and reports any failure to restore a partially written credential.

Scripted Actions launch `SpinnetPluginHelper` on demand. Registration, idle
state, Menu opening and Host Commands do not launch a Plugin helper.
Scripted Actions reuse one serialized helper per Plugin. Disable, removal,
update, loss of access and Host shutdown retire the relevant helpers.
The Host owns progress, cancellation, deadlines and terminal feedback.

Capability-checked Host Services use the documented helper protocol. Timing,
size and resource budgets are declared in types such as
`ScriptedActionBudgets` and `ClipboardHistoryBudgets` and checked against the
published contract by `DocumentedBudgetsTests`.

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
fixtures are covered by that licence unless a file states otherwise. The exception is [`PluginAPI/`](PluginAPI/), the versioned
Documented Plugin Interface, which is published under the MIT licence in
[`PluginAPI/LICENSE`](PluginAPI/LICENSE) so that Plugins can copy its schemas
and type definitions.

### Source and binaries

The complete source is on GitHub, and building Spinnet yourself is free. The
GPL rights — to read, modify, build, and redistribute the source, and to
publish GPL-compliant forks — always apply, including to any licensing and
trial code itself.

Official Builds are released as a DMG on GitHub Releases, for Apple silicon
Macs; a Homebrew tap may follow. They are signed with Spinnet's own self-signed "Vulpsecula
Software" certificate, not an Apple Developer ID, and are not notarized: on
first open macOS cannot verify the developer, and the user allows Spinnet in
System Settings › Privacy & Security. Every release is signed with that same
certificate, so Accessibility consent survives updates; signing with another
certificate makes macOS treat Spinnet as a new app. The certificate has no Team
ID, so the login Keychain still ties each saved Plugin credential to the build
that wrote it: after any new version, macOS asks for the login password the
first time one is used. Keep the certificate and
its private key backed up outside the repository. Buy in About opens the website's pricing. Distributed binaries, including sold builds, retain the recipient's
rights under the GPL.

An Official Build, built with `SPINNET_OFFICIAL_BUILD`, starts a 30-day Trial
on its first launch on a Mac. After it every feature keeps working; About says
the Trial has ended and a small window reminds at most once a day at launch.
An Activation Code bought once activates it for good: paste it into About.
Codes are verified offline against the public keys in
`ActivationCodeVerifier.officialPublicKeys`; nothing is sent anywhere. The
Trial start and the code are kept in the user's Keychain, so reinstalling does
not restart the Trial, and a stored code that no longer verifies falls back to
the Trial. Any other build, including `swift run SpinnetHost` and the default
launcher, is a source build: About says no activation is needed and nothing
is stored.

`./script/build_and_run.sh --official` (or `SPINNET_OFFICIAL_BUILD=1`) builds
an Official Build in `.build/official`. In a DEBUG Official Build, General's
Developer section can end the Trial and remove the Activation, for acceptance.

`./script/package_release.sh 1.0.0-beta.1` packages a release from a clean
HEAD: an Official Build in the release configuration, signed with the
Vulpsecula Software certificate, as `Spinnet.app` in
`dist/release/Spinnet-1.0.0-beta.1.dmg` with its SHA-256 beside it. The label
is the Host version, optionally with a pre-release suffix, and the release
tag is `v` followed by it. `--notes FILE` adds the Markdown the update window
shows.

It also writes `dist/release/appcast.xml`, the signed update feed: the one
published at `https://spinnet.vulpsecula.com/appcast.xml` with this release
added. While none is published it starts one. Publish in this order:
the tag and the DMG on GitHub Releases, then the feed on the website, since
installed copies download what the feed names. Do not edit the feed by hand;
any change breaks its signature. Updates are compared by `CFBundleVersion`,
the number of commits in the release, so release from `main` only.

Updates are signed with Sparkle's own EdDSA key, kept in the login Keychain
of the Mac that packages releases:

```sh
.build/artifacts/sparkle/Sparkle/bin/generate_keys --account spinnet
.build/artifacts/sparkle/Sparkle/bin/generate_keys --account spinnet -x ~/.spinnet/sparkle-signing.key
```

The first command prints the public key for `UPDATE_PUBLIC_KEY` in
`script/build_and_run.sh`; the second exports a backup to keep outside the
repository. Without a Developer ID the key cannot be replaced by an update: if
it is lost, everyone has to download Spinnet again by hand.

`SpinnetActivationSigner` makes the signing key and signs codes. The private
key never enters the repository; keep it, and a backup, outside it:

```sh
swift run SpinnetActivationSigner generate-key --out ~/.spinnet/activation-signing.key
swift run SpinnetActivationSigner sign --key ~/.spinnet/activation-signing.key --count 1
swift run SpinnetActivationSigner verify SPN1-…
```

`generate-key` prints the public key to add to `officialPublicKeys`. Two keys
are trusted: one for codes signed by hand, and one held only by the website,
which signs a code for each paid Paddle order; either can be replaced without
the other. Keep a
retired key's public key there so the codes it signed keep working. A lost
private key cannot be recovered: issue later codes from a new key.

### Plugins

A Plugin that is not based on Spinnet-Owned Code and reaches Spinnet only
through the Documented Plugin Interface in [`PluginAPI/`](PluginAPI/) keeps
its own licence;
running inside Spinnet does not place it under the GPL. Community Plugins may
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
