# Reviewed Services Host Surface (current)

`tools.showServices` shows a controlled native Host Surface for Homebrew's
current user-owned services. Any installed Plugin declaring and granted
`read_reviewed_tools` for Homebrew operation `services`, kind `formula`, may
request it. No System Permission is needed.

Input is `{tool:"homebrew", presentation?:"surface"|"menu"}`. The default
`surface` is a nonactivating native panel. `menu` registers a Host-generated
Homebrew Services section in the Spinnet Status Item, without activating the
Host or starting a Plugin helper. No labels or arbitrary menu content can be
supplied by a Plugin. It is offered as a Host Command,
Requested Host Operation or View Action; no script call or source is offered.
The SDK provides `spinnet.tools.showServices.operation({tool:"homebrew"})`
and `.action({tool:"homebrew"}, {title:"Services"})`. Success means the Host
accepted presentation, not that a service was changed.

The Host reads names and statuses through the reviewed `tools.read` adapter,
with the same scopes, 15-second read deadline, cancellation and 512 KiB result
bounds. It accepts at most 2000 unique service records; names follow the
reviewed package-name grammar and status strings are bounded to 64 characters.
Only the latest result is kept. No Plugin helper runs for status or controls.
One Services presentation is registered at a time. A new request replaces its
owner, with the invoking Plugin registration and Action retained for current
read and control authorization. Revocation, disable, removal or replacement
removes the menu section or closes the panel.

The panel reads once on show, then with a five-second fixed delay after each
answer while visible; after a failed read it offers Retry. The menu reads only while its Services
submenu is expanded, with the same five-second delay; registering a closed
menu does not collect status. At most one read is in
flight; it cancels on hide, close, display sleep, inactive user session,
owner replacement or revocation. A hidden interval creates no backlog and
late results never redraw a closed or replaced Surface.

Native Start, Stop and Restart controls stand in the row of the service they
change, only for a currently shown user-owned service; the Status Item's rows
offer Start or Stop. Each control independently checks the calling
Command's current `run_reviewed_tool_tasks` scope for `serviceStart`,
`serviceStop` or `serviceRestart`, kind `formula`, then uses the standard
`tools.startTask` admission path. The Host re-resolves service ownership
before confirmation and again before launch, generates the confirmation,
and refuses a changed/foreign/root target. There are no Plugin-supplied
commands, flags, paths, usernames, environment or `launchctl` calls.

A Plugin can make the Task grant optional on a JavaScript Command requesting
the Surface, so users may inspect status without the controls that change a service.
The Host Command entry follows ordinary declarative Command capability rules.
Closing/replacing the panel or removing/replacing the menu registration
cancels pending confirmation. Collapsing the menu pauses reads and leaves an
explicitly selected Host Confirmation available; already confirmed
Tasks follow their usual independent lifetime, prevent idle sleep, and remain
stoppable in the Spinnet Status Item. Stopping never promises rollback.
