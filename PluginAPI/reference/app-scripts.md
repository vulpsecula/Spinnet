# App Scripts

Plugins can supply AppleScript source to control a declared External App through
`spinnet.apps.runScript({script, handler, arguments?})`. This service is a
JavaScript call only, including calls from View Events.

Declare each script in the manifest:

```json
"app_scripts": [
  {"id": "tabs", "file": "scripts/tabs.applescript",
   "bundle_id": "com.google.Chrome", "command_ids": ["chrome.copy-link"],
   "launches_app": false}
]
```

The corresponding `control_external_app` Capability scope must include
`{"bundle_id":"com.google.Chrome","name":"Google Chrome","scripting":true}`
and the affected Command IDs. Bundle IDs are case-insensitive ASCII letters,
digits, dots, hyphens and underscores. [Some Apps are
refused](#apps-a-plugin-cannot-control). Each script
has one target and a UTF-8 source file of at most 64 KiB in the package.
Symbolic links in the path and compiled scripts are refused. The Host reads
source during package admission.

Omit `command_ids` to allow every JavaScript Command of the scope. Otherwise
each named Command must be a JavaScript Command in the scope. Commands cannot
call scripts outside their lists. Multiple declarations may use one file.
Scripts for the same App and Command must agree on `launches_app`, which
defaults to false.

## Calling a handler

`handler` starts with an ASCII letter and contains at most 64 letters, digits
or underscores. `arguments` is an optional list of up to 16 positional
arguments, with at most 512 KiB of UTF-8 text before JSON escaping. The entire
helper message must fit 1 MiB. The runner invokes the handler using typed
Apple Event descriptors.

```applescript
on currentPage()
    tell application id "com.google.Chrome"
        if (count windows) = 0 then error "No window is open" number 1001
        return {|title|:title of active tab of window 1, |link|:URL of active tab of window 1}
    end tell
end currentPage
```

```js
const page = spinnet.apps.runScript({script: "tabs", handler: "currentPage"});
```

Null becomes missing value. Booleans, numbers, text, lists and records with
user-defined keys convert in both directions. Use escaped record keys such as
`|name|` to avoid AppleScript's four-character property codes. Return the
properties of App objects such as windows and tabs. Dates become ISO 8601 text
and file references become POSIX paths. Results fit 512 KiB of JSON and 32
levels.

## Permission and lifetime

Before an initial Command starts, the Host checks its access, opens
installed stopped Apps whose declarations request launching in the background
(up to ten seconds), and checks Automation consent for running Apps. macOS may
ask once. A changed Current App after launching or asking requires the user
to run the Command again. Later View Events never launch Apps or ask for
Automation. External App Connections must already be ready when a Command
requires them. The Host rechecks the target, permission and access on every
call, and runs a script only while the Plugin [answers the
user](host-services.md#calls-that-wait-for-the-user).

An AppleScript error becomes an Error with `code: "app_script_failed"`,
`number` and `message`. Scripts can catch it, as well as
`external_app_not_running` and `automation_permission_needed`.
`capability_denied`, `automation_permission_denied`, `external_app_missing`
and `timed_out` end the invocation. Unreadable or uncompilable scripts and absent handlers
fail with `host_service_failed`.

The separate runner can send Apple Events only to the declared App. It cannot
run shell commands, start other processes, access files, read the clipboard,
use the network or display dialogs. Some Apps, Finder among them, hold the
sender of an event to its own file access and refuse this runner: read an
item's `URL` text rather than coercing it to an alias, and open what it names
with `open.path`. `control_external_app` allows anything that the App
lets scripts do, including reading, changing and deleting its content, so the
user reads it first and marked High Risk. An App may
itself perform work requested of it. A script may quit its target App and
macOS can open it again when the next Apple Event is sent, irrespective of
`launches_app`.

The runner shares the invocation's four-second deadline and has a 64 MiB
memory limit. Cancel, disabling, update, removal, helper loss and
Host exit stop the runner. Work the App already performed remains done.
Changing script source asks the user nothing; another target does.

## Apps a Plugin cannot control

Some Apps run whatever they are told to: a terminal, a script editor, or an App
that presses keys and clicks in every other one. Controlling one would give a
Plugin everything no permission covers, so the Host refuses these, for every
Plugin:

| App | Bundle ID |
| --- | --- |
| System Events | `com.apple.systemevents` |
| VoiceOver | `com.apple.VoiceOver` |
| Terminal | `com.apple.Terminal` |
| Script Editor | `com.apple.ScriptEditor2` |
| Automator | `com.apple.Automator` |
| Shortcuts | `com.apple.shortcuts`, `com.apple.shortcuts.events` |
| Folder Actions | `com.apple.FolderActionsSetup`, `com.apple.FolderActionsDispatcher` |
| Apple Remote Desktop | `com.apple.RemoteDesktop` |
| iTerm2 | `com.googlecode.iterm2` |
| Ghostty | `com.mitchellh.ghostty` |
| Script Debugger | `com.latenightsw.ScriptDebugger8` |
| FastScripts | `com.red-sweater.fastscripts3` |
| Keyboard Maestro | `com.stairways.keyboardmaestro.engine`, `com.stairways.keyboardmaestro.editor`, `com.stairways.keyboardmaestro.editor.engine` |
| Hammerspoon | `org.hammerspoon.Hammerspoon` |
| BetterTouchTool | `com.hegenberg.BetterTouchTool`, `com.hegenberg.bettertouchtool-setapp` |
| Alfred | `com.runningwithcrayons.Alfred` |
| LaunchBar | `at.obdev.LaunchBar` |
| Spinnet | `com.vulpsecula.SpinnetHost`, `com.vulpsecula.SpinnetHost.dev` |

- A package that names one is refused: in a `control_external_app` or
  `open_app_links` scope, in `app_scripts`, or as the `bundle_id` of a
  `keyboard.press` Command.
- `open.path` refuses a file that one of them would open, named in
  `application` or by default, when the Plugin chose the file: a script, a
  page action, a request, or a Command whose manifest gives the path. A folder
  still opens in a terminal, and so does a file the user configured.

Every other App is the user's to allow. Several can still do a great deal when
asked, such as a browser running JavaScript in its pages, which is why the user
always reads which App it is. A later Host release may add to the list.
