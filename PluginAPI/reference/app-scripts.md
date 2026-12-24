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
digits, dots, hyphens and underscores. System Events is refused. Each script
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

Before an initial Command starts, the Host checks its current grant, opens
installed stopped Apps whose declarations request launching in the background
(up to ten seconds), and checks Automation consent for running Apps. macOS may
ask once. A changed Current App after launching or asking requires the user
to run the Command again. Later View Events never launch Apps or ask for
Automation. External App Connections must already be ready when a Command
requires them. The Host rechecks the target, permission and grant on every
call.

An AppleScript error becomes an Error with `code: "app_script_failed"`,
`number` and `message`. Scripts can catch it, as well as
`external_app_not_running` and `automation_permission_needed`. A denied
optional Capability is catchable under the usual rules. A required denial,
`automation_permission_denied`, `external_app_missing` and `timed_out`
end the invocation. Unreadable or uncompilable scripts and absent handlers
fail with `host_service_failed`.

The separate runner can send Apple Events only to the declared App. It cannot
run shell commands, start other processes, access files, read the clipboard,
use the network or display dialogs. Some Apps, Finder among them, hold the
sender of an event to its own file access and refuse this runner: read an
item's `URL` text rather than coercing it to an alias, and open what it names
with `open.path`. The grant allows anything that the App
lets scripts do, including reading and changing its content. An App may
itself perform work requested of it. A script may quit its target App and
macOS can open it again when the next Apple Event is sent, irrespective of
`launches_app`.

The runner shares the invocation's four-second deadline and has a 64 MiB
memory limit. Cancel, revocation, disabling, update, removal, helper loss and
Host exit stop the runner. Work the App already performed remains done.
Changing script source retains the decision; adding a target or enabling
scripting changes the scope and asks for a new decision.
