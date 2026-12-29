# The manifest

A Plugin is a local `.spinnetplugin` directory holding a `manifest.json` and
the scripts its Commands run. The shape of the manifest is published as
the [manifest schema](../schemas/manifest.schema.json). This page states semantic
rules the Host checks when it loads the package.

```json
{
  "protocol_version": "1.0",
  "engines": {"spinnet": "^1.0.0"},
  "id": "com.example.plugin",
  "name": "Example Plugin",
  "description": "Opens a page and tidies the selected text.",
  "version": "1.0.0",
  "capabilities": ["read_selected_text", "write_clipboard", "open_url"],
  "capability_purposes": {
    "read_selected_text": "Reads the text you select, to tidy it.",
    "write_clipboard": "Copies the tidied text.",
    "open_url": "Opens the page you choose."
  },
  "preset": {
    "readiness": "ready_to_use",
    "is_configurable": true,
    "default_primary_command_id": "example.open",
    "default_alternate_command_ids": [],
    "default_inputs": {
      "example.open": "https://example.com"
    }
  },
  "commands": [
    {
      "id": "example.open",
      "title": "Open URL",
      "execution": "host",
      "is_configurable": true,
      "host_command": "open.url",
      "configuration_field": {
        "kind": "url",
        "title": "URL",
        "placeholder": "https://example.com"
      }
    },
    {
      "id": "example.transform",
      "title": "Transform Text",
      "execution": "javascript",
      "is_configurable": false,
      "script": "transform.js"
    }
  ]
}
```

## Identity and Host compatibility

`id`, `name`, `version`, Command IDs, and Command titles must be non-empty and
no longer than 256 characters. Command IDs must be unique, and the protocol
version must be `1.0`.

An optional `description`, under the same rule, says in one sentence what the
Plugin does for the user. Its details in the Library and the Marketplace show it
under the name, before the Actions, so write it for someone who has not
installed the Plugin yet, and leave out how to use it. Without one the details
start with the Actions. It is display text: it
may change in any version and is [translated](localization.md) like the name.

`engines.spinnet` declares the Host versions the Plugin supports. Use exact
`M.m.p` or caret `^M.m.p`; see [compatibility](compatibility.md) for the bounded
grammar and legacy-declaration refusal. `protocol_version` only frames
[helper messages](scripts.md#the-helper-protocol).

A Command that runs no script names its Host Service by [catalogue ID](namespaces.md),
such as `"host_command": "open.url"`, and may fix members of its input in `input`
([input](namespaces.md#input)). Only entry points offered by the catalogue are
admitted. Historical Host Command names are refused.

## Plugin Icon

A Plugin may declare an optional top-level `icon`, its Plugin Icon, either as a
system symbol by its SF Symbols name or as a [picture](#icon-pictures) inside
its package:

```json
"icon": {"symbol": "rectangle.split.2x1"}
"icon": {"image": "icons/mark.pdf", "template": true}
```

A symbol name follows the rule for a page [`icon` component](pages.md#icons):
lower-case letters, digits and dots, not starting or ending with a dot or
holding two together, at most 64 characters. Any other value, including
`null`, a bare string or another member, refuses the package with a reason
naming `icon`. The [TypeScript types](../sdk/plugin-icon.d.ts) describe this
manifest data.

The Library shows the Plugin Icon beside the Plugin's Menu Item Preset, and a
Menu Item made from the Preset shows the same one, with a symbol or template
tinted in the Menu's accent colour and scaled with its size
([which icon a Menu Item shows](#which-icon-a-menu-item-shows)). A Plugin
without an icon is identified by its default Primary Action's Command Icon,
and with neither by a neutral Host symbol. A Menu Item whose Plugin is removed or refused or whose
Command is gone, shows the neutral symbol too, so the ring has no gap.
Any other unavailable Menu Item, such as one whose Plugin is disabled or whose
Command changed, keeps its icon and is dimmed. A
name the running macOS lacks also shows the neutral symbol. VoiceOver keeps
reading Menu Item titles.

### Command Icons

Each Command may declare its own optional `icon`, its Command Icon, in the
same shape and under the same rules as the Plugin Icon, including
[pictures](#icon-pictures) and their bounds:

```json
"commands": [
  {"id": "left", "title": "Left Half", "execution": "javascript", "script": "left.js",
   "icon": {"symbol": "rectangle.lefthalf.filled"}},
  {"id": "right", "title": "Right Half", "execution": "javascript", "script": "right.js",
   "icon": {"image": "icons/right.pdf", "template": true}}
]
```

An invalid Command Icon refuses the package with the Plugin Icon's reason,
naming the Command, such as `Command left's icon`.

Each Action shows the icon of its own Command in the Alternate Ring, the
runtime Actions menu and the Configuration Sheet's Primary Action picker and
Alternate Action list. Declare Command Icons only where they help; a Command
without one inherits the Plugin Icon.

### Which icon a Menu Item shows

The first of these that applies:

1. the user's own icon for the Menu Item;
2. the icon of [what its Primary Action opens](#icons-of-what-an-action-opens);
3. the Plugin Icon, as the Library shows it, while the Primary Action runs the
   Preset's default Command, or when the Plugin [stands for an
   App](#plugins-that-stand-for-an-app);
4. the Command Icon of the Primary Action's Command, once the user chooses
   another than the default, so Menu Items made from one Plugin look different
   when they do different things;
5. the Plugin Icon.

### Icons of what an Action opens

A configurable Command that runs `open.path`, `open.application` or `open.url`
and declares no Command Icon shows the icon of what the user configured: the
one Finder shows for the file, folder or App, or the website's own. While
there is none to show, as for a missing file, it shows its usual icon.

The Host fetches a website's icon itself, for configured Actions only, and
keeps it for 7 days before asking again. It shows the icon a browser shows in
the site's tab, at the largest size offered, and the touch icon only when
there is no other. It asks for the site's front page,
the icons that page names, `/favicon.ico` and `/apple-touch-icon.png`, over
HTTPS and without cookies, and never for the configured address. It leaves
out SVG icons, and does not contact hosts on the local network.

### Names of what an Action opens

An Action of a Command that runs `open.path`, `open.application` or `open.url`
goes by the name of what the user configured: the file's, folder's or App's as
Finder shows it, or the website's title. A Menu Item shows it unless the user
gave it an Alias, and an Alternate Action shows it in the Menu. An input that
equals the Preset's `default_inputs` keeps the usual names, since the Plugin
chose it.

A website's title comes from the same front page as its icon, under the same
rules, so every page of one site has the same one: the `og:site_name` or
`application-name` the page declares, else the part of its `<title>` that names
the site. Until it is known, and for a Command with a Command Icon, the name is
the domain.

### Plugins that stand for an App

A Plugin whose Plugin Icon is a full-colour picture, and whose Capability
Scopes name one external App only, stands for that App: wherever the Plugin
Icon is shown, the Host shows the icon of the installed App instead. The
packaged picture shows while the App is not installed.

### Icon pictures

An icon may instead name a PNG or PDF file in the package:

```json
"icon": {"image": "icons/mark.png", "dark_image": "icons/mark-dark.png"}
```

- `image` is the picture's path from the package root, resolved like a
  package [Image Source](pages.md#images): plain components separated by `/`,
  none empty or starting with a dot (so never `.` or `..`), no backslash, at
  most 256 characters, ending in `.png` or `.pdf` in any case. The file, links
  followed, must be a regular file inside the package.
- `template: true` marks a template picture: the Host uses only its shape and
  tints it the way it tints a system symbol, so it suits Light and Dark Menus
  alike. Draw it in one colour on a clear background.
- `dark_image` names the picture a full-colour icon shows in a Dark
  appearance, under the same rules; without it the Host shows `image` in both.
  `dark_image` together with `template: true` is refused.

Each picture file is at most 256 KiB (262,144 bytes), and a PNG is at most
1,024 pixels on either side. A file must be the format its name says. A
missing file, a path leaving the package, another format, an oversized
picture or an unknown member refuses the package with a reason naming `icon`.

The Host draws a PDF's first page as vectors, so it stays sharp at every Menu
Size and display scale; prefer PDF. A PNG is resampled from its own pixels:
give it at least 128 pixels on a side for a Large Menu on a Retina display.
The Host reads a picture from the installed package whenever it shows it and
keeps no copy, so a Menu Item whose Plugin is removed shows the neutral
symbol. A full-colour picture fades where an unavailable Menu Item's symbol
would be dimmed.

Plugin Icons and Command Icons are display-only, like a Command's
`description`. They grant nothing, changing one in a Plugin Update does not
make any configured Action's Command count as changed, and installing
or updating a Plugin never creates or edits Menu Items or App Overrides.

## Plugin Tags

A Plugin may declare optional top-level `tags`, its Plugin Tags: the
categories the Library files its Menu Item Preset under, so a user can
filter the Library for a kind of task.

```json
"tags": ["window", "apps"]
```

The [published vocabulary](../plugin-tags.json) lists each tag the Host
offers as a Library filter, in the order it offers them, with the English
and Simplified Chinese title it shows:

| Tag | English | 简体中文 |
| --- | --- | --- |
| `window` | Window | 窗口 |
| `media` | Media | 媒体 |
| `apps` | Apps | App |
| `text` | Text | 文本 |
| `clipboard` | Clipboard | 剪贴板 |
| `files` | Files | 文件 |
| `browser` | Browser | 浏览器 |
| `developer` | Developer | 开发者 |
| `system` | System | 系统 |

A Plugin declares at most 3 tags, each at most 32 characters of lower-case
ASCII letters and digits in parts joined by single hyphens, and none more
than once. Too many tags, a duplicate, `null`, or anything other than a list
of such identifiers refuses the package with a reason naming `tags`.

A well-formed tag outside the vocabulary, such as one a newer Host
publishes, is admitted and kept, but the Library offers no filter for it, so
a Plugin written for a newer vocabulary still installs. Declare the tags
that describe the Plugin's Commands best; order does not matter to the
Library.

The Library offers All, which lists every Plugin, and one filter for each
vocabulary tag declared by an installed Plugin. A Plugin with several tags
appears under each of them; a Plugin declaring no vocabulary tag appears
under All only. Each Plugin's card in the Library shows its vocabulary tags
by title. Refused Plugins
are listed after the Presets whatever filter is chosen. The filter row always offers All.

Plugin Tags are display-only like Plugin Icons: they grant nothing,
changing them in a Plugin Update leaves configured Actions available, and
they are distinct from a page's Item Marks. The
[TypeScript types](../sdk/plugin-tags.d.ts) describe this manifest data.

## Commands

A Command has an `id`, a `title`, and an `execution`: `host` names a
`host_command` the Host performs itself, and `javascript` names a `script`,
a UTF-8 file relative to the package root that does not leave it (see
[Scripts](scripts.md)).

A Command may add an optional `description`: one sentence saying what it does,
under the same non-empty, 256-character rule as its title. The Host shows it in
the Configuration Sheet under the Primary Action picker, each Alternate Action,
and each parameter field, and as the tooltip of the runtime Actions menu.
The title and description are display text and may change, including through
[localization](localization.md). Existing Actions show the Command's current
title and description.

An Action keeps the Command's ID, execution and target it was configured from.
Before it runs, the Host compares these with the Command registered now. A
missing or disabled Plugin, a missing Command, or a changed executable
definition leaves the Action unavailable with the `command_unavailable`
outcome.

### Host Commands

| Host Command ID | Action input | Authority |
| --- | --- | --- |
| `open.url` | URL string or `{ "url": "…" }` | None for a link the user configures; `open_url` for one [the manifest gives](#input-a-manifest-gives) |
| `open.application` | Application path or bundle identifier | None for an App the user configures; `open_local_path` for one the manifest gives |
| `open.path` | File/folder path or `{ "path": "…", "application": "…" }`; `application` is optional | None for a path the user configures; `open_local_path` for one the manifest gives; path must exist |
| `keyboard.press` | `{ "key": "P", "modifiers": ["command"] }` or `key_code` | Accessibility |
| `system.runService` | Service name or `{ "name": "…", "input": "…" }` | Always a Service the user configures; context must support it |
| `system.runShortcut` | Shortcut name or `{ "name": "…", "input": "…" }` | Always a Shortcut the user configures |
| `selection.copy` | `null` | Accessibility |
| `clipboard.write` | Text string or `{ "text": "…" }` | `write_clipboard` |
| `selection.paste`, `selection.cut` | `null` | Accessibility |
| `host.toast` | Text string or `{ "text": "…" }` | None |
| `screen.capture` | Fixed `input: {"source": "area"}`, `fullscreen` or `window` | `capture_screen`, Screen Recording; user screenshot preferences |
| `apps.openDeepLink` | Declared template's configured parameters | `open_app_links` |
| `host.showPluginSettings` | `null` | Opens the calling Plugin's settings |
| `clipboardHistory.show` | `null` | None; the history is Host-rendered |
| `system.keepAwake` | Typed keep-awake Effect input | `keep_awake` |
| `window.toggleFullScreen` | `null` | `position_focused_window`, Accessibility |
| `window.restore` | `null` | `position_focused_window`, Accessibility |
| `window.togglePin` | `null` | `pin_focused_window`, Screen Recording and Accessibility |
| `tools.showServices` | Reviewed Homebrew Services presentation input | Scoped `read_reviewed_tools` |

The [catalogue](../catalogue.json) specifies every Command entry point and its
input, output and authority rules. A Command may fix input members
while its configuration supplies the rest; see [input assembly](namespaces.md#input).

For `system.runService`, use the exact item title shown in the active
application's Services menu; nested paths use `/` separators. Services are
context-sensitive and may require selected text.

An `apps.openDeepLink` Command names `deep_link_template`, declared in its
`open_app_links` scope. Configuration fields fill the template's named
parameters. It needs no script.

The Host checks an Action's input against its Host Command, and the Capability
and System Permission it needs, before it performs it. An unavailable
application, file, folder, Service, Shortcut, or system request produces a
stable failure; access the user has not agreed to produces `capability_denied`
and a missing System Permission `system_permission_denied`. The Host never
falls back to a different Command.

### Input a manifest gives

A Command needs no Capability for a link, path or App the user configures. One
the manifest gives, in the Command's `input`, in the Preset's `default_inputs`
or among a configuration field's `choices`, is the Plugin's choice, so it
follows the rules of a script's call: the Plugin declares `open_url` or
`open_local_path` for the Command, and the link is http or https with a host. A
link into another App is a Deep Link Template instead.

A manifest never gives `system.runShortcut` or `system.runService` any input,
since a Shortcut or Service can do anything: only the user names one. A package
that does is refused.

## Capabilities and scopes

`capabilities` declares the access the Plugin asks for. The user agrees to all
of it by installing the Plugin; there are no switches, and a Plugin never runs
with part of its access. The Host stores what the user agreed to, each
Capability with its scope, and refuses every call it does not cover, so declare
what the Commands use and nothing for later: each entry is one more thing the
user reads before installing.

The user sees the access in this order, whatever the manifest's own. The first
two are marked High Risk.

| Capability | What the user reads | Scope |
| --- | --- | --- |
| `control_external_app` | Control External Apps, or Control and the App's name | Required: `external_apps` with `scripting` |
| `insert_into_focused_app` | Insert Text into the Current App | Required |
| `read_clipboard_history` | Read Clipboard History | Required: `data_types`, `includes_existing_host_data` |
| `read_selected_text` | Read Selected Text | Optional |
| `read_current_clipboard` | Read Current Clipboard | Required: `data_types` |
| `contact_https` | Exchange Data with Websites | Required: `https_hosts` |
| `open_url` | Open Links | Optional |
| `open_app_links` | Open External App Links, or with the App's name | Required: `external_apps` with `deep_link_templates` |
| `open_local_path` | Open Files, Folders and Apps | Optional |
| `run_reviewed_tool_tasks` | Manage Homebrew Packages and Services | Required: `reviewed_tools` |
| `quit_frontmost_app` | Close Windows and Quit Apps | Optional |
| `capture_screen` | Capture the Screen | Optional |
| `write_clipboard` | Write to the Clipboard | Optional |
| `position_focused_window` | Move and Resize the Focused Window | Optional |
| `pin_focused_window` | Keep the Focused Window on Top | Optional |
| `navigate_file_panels` | Choose the Folder in Open and Save Panels | Optional |
| `read_frontmost_app` | Identify the Current App | Optional |
| `read_reviewed_tools` | Read Homebrew Packages and Services | Required: `reviewed_tools` |
| `read_system_status` | Read System Status | Optional |
| `keep_awake` | Keep the Mac Awake | Optional |

### What each access is for

`capability_purposes` says what the Plugin uses each Capability for, one
sentence per Capability ID:

```json
"capability_purposes": {
  "control_external_app": "Opens Bob's windows and hands it text to translate."
}
```

It is the line the user reads under the Capability when installing, when
updating and in the Plugin's details, so say what it does for them, not which
Host Service it calls. A purpose is one line of at most 120 characters, names a
declared Capability, and is [translated](localization.md) like the Plugin's
name. Without one, the Host names the Commands that use the Capability.
Changing a purpose asks the user nothing.

### Scopes

A `capability_scopes` entry says how far a Capability reaches. Each entry has
`capability`, `command_ids`, `data_types`, `includes_existing_host_data`,
`https_hosts`, and `external_apps` (use empty arrays for unused fields), and the
two Homebrew Capabilities add `reviewed_tools` ([Reviewed Tool
reads](tools.md)). Command IDs must belong to the manifest; HTTPS hosts are
exact hostnames without schemes, paths, ports, credentials, or wildcards.

Each External App entry has a `bundle_id` and a `name`. In a
`control_external_app` scope it has `scripting: true`, for its
[App Scripts](app-scripts.md); in an `open_app_links` scope it has
`deep_link_templates`, for its [Deep Link
Templates](host-services.md#appsopendeeplink). A Plugin that uses both declares
both Capabilities. [Some Apps are refused](app-scripts.md#apps-a-plugin-cannot-control)
in either.

A scope declared for a Capability that needs none, like the required one for
`insert_into_focused_app`, may name Command IDs, and for `read_selected_text`,
`write_clipboard` and `insert_into_focused_app` also the `text` data type.
`read_frontmost_app` and `quit_frontmost_app` cover [the App in front](apps.md).
No declaration enables background collection, network access, Automation, or
general App control by itself.

An update asks the user again only when it reaches further than what they agreed
to: another Capability, App, link template, host, data type, or Homebrew
operation or package kind, or retained Host data. Reaching less, naming other
Commands, reordering, or renaming an App asks nothing.

Hosts a user adds through an `https_endpoint` field are kept with their
agreement; a manifest declaring `consented_https_hosts` is rejected. They last
until the user takes them back in Privacy & Permissions, clears the Plugin's
data or removes it.

### What waits for the user

Reading or writing what the user is working on, opening something, and
controlling an App work only while the Plugin answers the user, never on its
own: see [Calls that wait for the
user](host-services.md#calls-that-wait-for-the-user).

## Installing, updating and removing

Installing a Plugin, from the Marketplace or from a file, first checks the
package without copying it into Host-owned storage. A sheet then lists the
access it asks for with each purpose, and any unmet environment prerequisites,
such as a missing External App or System Permission, which do not prevent the
installation. Choosing Install agrees to everything listed. A package with no
access and no unmet prerequisites installs at once. So do the Plugins the
Welcome Guide recommends, when installed there: checking one agrees to its
access, which its details in the Library list.

Replacing an installed Plugin with another version keeps the user's agreement
when the new version reaches no further. Otherwise a sheet lists what it adds,
and the installed version stays, working as before, until the user chooses
Update ([Update Source](update-source.md)). Settings summarizes applied updates
unless the user turned summaries off, and the Library's Recent Updates records
updates and refusals.

The Plugin's details in the Library list its access. Taking it back means
removing the Plugin, which stops its running work at once. Should an installed
Plugin ever lack the user's agreement, all its Actions are unavailable until the
user reviews the same list and chooses Allow.

Removing a Plugin forgets the agreement. The user can keep its Plugin
Settings, [Plugin Storage](host-services.md#plugin-storage) and credentials for
a later installation, or delete them; for a few seconds the removal can be
undone, which brings back the Plugin, its data and the agreement. Menu Items
made from it stay in their Menu Slots, unavailable. Clearing a Plugin's data
forgets its settings, storage, credentials and the hosts the user added, while
leaving the package, the agreement and Menu Items in place.
Every Plugin follows the same rules, whoever publishes it; the app itself
contains no Plugins.

A Plugin that declares an `update_source` also offers Check for Update on its
Library entry. Update applies an accepted version, and the Library's Update All
applies all of them. See [Update Source](update-source.md) for the
declaration, the release format and how a version is chosen.

## The Preset

Every Plugin appears once in the Library through its single `preset`.
`readiness`
is `ready_to_use` when every configurable default Primary and Alternate Command
has a valid, immediately executable value in `default_inputs`; a
non-configurable Command does not need an input. Otherwise use
`setup_required`: the Library shows the Preset, which needs the Configuration
Sheet before it can be added. The sheet cannot be saved while such a Command
has neither an input nor a value in `default_inputs`. Preset-level `is_configurable` says whether the
Menu Item can be edited; each Command's `is_configurable` independently says
whether that Command has an Action parameter editor. A manifest without
`preset` appears as a configurable, Setup-Required Preset whose Primary Command
is the first declared Command.

When a ready Preset is placed into a Menu Slot, the Host creates one Action for
the declared Primary Command and one for each `default_alternate_command_ids`
entry. Configurable Actions take their `default_inputs` value; non-configurable
Actions receive a null input and show no parameter field. The normal gesture
runs the Primary Action; the right-click Actions menu lists the Primary Action
and every configured Alternate Action. Commands left out of the defaults are
not bound to the Menu Slot, but the Configuration Sheet may add any other Command of
the same Plugin as an Alternate Action.

## Fields

A configurable Command may declare a `configuration_field` to choose the
Host-rendered field kind: `text`, `multiline_text`, `toggle`, `choice`,
`application`, `file`, `folder`, `shortcut`, `keyboard_shortcut`, `url`,
`size`, or `position`. It may instead declare `configuration_fields`: an array
of fields, each with a unique `key` (at most 64 characters) and a kind of
`text`, `toggle`, `choice`, `file`, `folder`, or `url`. The Configuration
Sheet shows one row per field, and the Action input is then an object with
exactly one member per key: a boolean for `toggle`, one of the declared
`choices` for `choice`, and a string otherwise. A Command declares
`configuration_field` or `configuration_fields`, not both.

`configuration_fields` may also hold `multiline_text`, `credential`, and
`https_endpoint`; these two last kinds are valid only inside
`configuration_fields` and `settings_fields`. `url` accepts any link.
`https_endpoint` is an https base URL without a user name, query, fragment, or
a port other than 443. On a Command in the `contact_https` scope, an
`https_endpoint` host that is neither declared nor already added must be
disclosed and allowed before the Configuration Sheet saves. A `credential`
field stores only a reference, the name the Host keeps the secret under, which
the field's default value must give: in `default_settings` for a setting, such
as `"deepl_credential": "deepl"`, or in the Command's `default_inputs`. Without
one there is nowhere to keep a secret, and the field stays missing. The secret
the user types is kept by the Host in the Keychain, per Plugin and reference.
The Host-rendered field shows the stored secret, hidden behind a reveal
button, so the user can check and correct a key; a Plugin never reads it, and
uses it only through [Credential Uses](host-services.md#credential-uses).

`size` and `position` fields render as text and store a string of two
comma-separated lengths, each in points or as a percentage of the visible frame
(`800, 600`, `50%, 100%`). The Host rejects empty, negative, or over-100%
values, and zero in `size`, when the Configuration Sheet saves and in
Ready-to-Use `default_inputs`.

`choice` and `ordered_choices` fields provide a non-empty `choices` array, and
may add `choice_titles`, one display name per choice in the same order, so a
stored code such as `ZH-HANS` is shown as the name the user reads.

A field inside a field set may declare `used_when`,
`{"key": "…", "values": […]}`, naming another `choice` field in the same set
and some of its choices; the field is used only while that field holds one of
them. The Host ignores an unused field's value, so a folder used only when
another field chooses to save cannot make an Action that does not save
unavailable.

The Host supplies native application, file and folder pickers and keyboard
shortcut recording controls. Plain text and URL fields use the standard macOS
editing commands.

## Plugin Settings

`settings_fields` declares Plugin Settings: values every Menu Item made from
the Plugin shares, such as an endpoint or an API key. They take the same kinds
as `configuration_fields`, plus `ordered_choices` and `list`, and
`default_settings` gives their starting values.

- An `ordered_choices` setting holds some of its `choices`, each at most once,
  in the order the user put them (a JSON array of strings); the sheet shows
  every choice with a checkbox and moves checked ones up and down.
- A `list` setting holds rows of typed cells in the order the user put them: a
  JSON array of objects with one string per column. It declares `columns` (one
  to eight, each a `key`, a `kind`, and optionally a `title`, a `placeholder`,
  and `unique`) and optionally `max_rows` (1–100, default 100). A `text` cell
  is one non-blank line of at most the column's `max_length` characters
  (1–256, default 256); a `url_template` cell is an https address holding
  `{query}` exactly once, in its path or query, never its authority. A
  `unique` column never holds the same cell twice, ignoring surrounding
  whitespace. The sheet edits a list as rows that can be added, moved, and
  removed. A list saved as text by an earlier version (one row per line, cells
  separated by `|`) is rewritten as its rows, once, when the Host registers or
  updates the Plugin.

`ordered_choices` and `list` are valid only in `settings_fields` and cannot be
overridable. A setting may declare `used_when` naming another `choice` or
`ordered_choices` setting and some of its choices; it is in use while that
setting holds (or, for `ordered_choices`, contains) one of them. The sheet
shows only settings in use, each choice's settings under it, and a setting not
in use is never missing, never checked, and never asks about its host.

A setting may declare a `group`, the heading it sits under in the Plugin
Settings sheet, so a Plugin with many settings reads as a few short groups;
settings with no group come first, each group keeps the order its settings
were declared in, and a missing value names its group ("DeepL API Key").
`group` is only valid in `settings_fields`. Every change in the sheet applies at
once; a value that cannot be used says why, and the last good one stays in use.

The user fills Plugin Settings in from the Library before placing anything; the
Library marks the Preset "Needs Plugin Settings" until every setting in use has
a usable value (non-blank text, at least one choice for `ordered_choices`, at
least one row for a `list`, a stored secret for a `credential`, an https
address for an `https_endpoint`), and the Plugin's Menu Items are unavailable
(`plugin_settings_incomplete`) meanwhile. A field marked `"overridable": true`
may also be set on one Menu Item: its Configuration Sheet offers "Plugin
Setting (…)" or a value of its own, and the Action stores only the override. A
settings key may not also be a key of a Command's `configuration_fields`.

A script receives one input object: the settings, then the Menu Item's
overrides, then the Command's own fields. An `https_endpoint` setting reaches
every Command, so the user is asked in the Plugin Settings sheet about a host
the Plugin did not declare before the address is used. A Plugin View may show some of its `choice` and
`toggle` settings as [controls](views.md#components).

## Migrations

`migrations` maps data an earlier version of the Plugin left behind onto this
one.

- `rename_commands` maps retired Command IDs to declared ones, and their
  Actions move over keeping their IDs, so Menu Slots, aliases and Alternate Actions
  are kept.
- `rename_settings` maps retired settings keys to declared ones; a stored value
  moves to its new key unless one is already stored there.
- `drop_input` names declared Commands that are not configurable, whose Actions
  drop any input an earlier version stored.

Each step must start from something this version no longer declares and end at
something it does. The Host applies the block whenever it registers or updates
the Plugin, before Plugin Settings take values from Actions, and applying it
again changes nothing. It may do nothing else: a manifest whose `migrations`
has any other member is refused, so a migration can never grant a Capability.

## What the schema checks

The schema checks the shape of each member: which members exist, their types,
the allowed Capabilities, Host Commands, and field kinds, and the length limits.
The Host checks the rest when it loads a package, such as that the Preset names
declared Commands, that each Capability scope belongs to a declared Capability
and names the data and targets it affects, that each purpose names a declared
Capability, that default inputs and settings suit their fields, and that each `migrations` step moves a retired Command or
settings key onto a declared one and drops only the input of a Command that is
not configurable.

External App connection prerequisites use the [connection schema](../schemas/external-app-connections.schema.json).
They name Apps and dependent Command IDs that have App Scripts. Connection setup belongs to
Host-owned Plugin Settings and grants no operation by itself. A Preset can be
placed before its App is connected; the Host then names what is missing.

The optional `app_scripts` array declares package AppleScript source, targets, Command IDs and launch policy. See [App Scripts](app-scripts.md).
