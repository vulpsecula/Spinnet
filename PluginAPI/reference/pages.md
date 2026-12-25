# Pages and collections (current interface)

A Plugin may describe its Plugin View as **pages**: trees of
identified View Components that the Host draws natively, with a searchable,
selectable List or Grid. The Host keeps what the user is doing in a page
(typed text, caret, input-method composition, focus, selection, scroll)
across the Plugin's answers until the Plugin resets it, and an Explicit Call
of the Plugin runs inside its open View Session. Everything in
[Plugin Views](views.md) still applies unless this page says otherwise.

```json
{
  "protocol_version": "1.0",
  "engines": {"spinnet": "^1.0.0"}
}
```

[`pages.schema.json`](../schemas/pages.schema.json) publishes the shapes,
[`fixtures/pages/`](../fixtures/pages/index.json) valid and invalid answers
and events, [`spinnet.d.ts`](../sdk/spinnet.d.ts) the types, and
[`spinnet.js`](../sdk/spinnet.js) the SDK. Identified components let refreshes preserve typing, caret, IME composition,
selection and scroll without a Plugin-owned patch protocol. The Host owns
keyboard navigation and bounded Collection Windows; the Plugin owns data and
search. No Host-drawn collection action bar is added: actions remain on the
items and their context menu, with a Host-owned insertion target hint.

## Answering with a page

A script answers `{page, state}`, optionally with `toast` and, from a
gesture, `operation` ([Requested Host Operations](host-operations.md)). It may answer a form/detail `{view, state}` using that shape's rules, but never both.
`{operation}` or `{toast}` alone, or `null`, leave the page and state as
they are.

```js
const ui = spinnet.ui, c = ui.components;
ui.showPage(ui.page({
  id: "search", title: "Emoji", showsInsertionTarget: true, reset: queryChanged ? ["results"] : undefined,
  content: [
    c.row({ id: "bar", content: [
      c.textField({ id: "query", title: "Search", value: "", collection: "results", status }),
      c.choiceField({ id: "category", title: "Category", choices, choiceTitles, value: "all" })
    ] }),
    c.grid({ id: "results", columns: 8, rows: 6, emptyText: "No emoji match",
      total: found.length, start, items: found.slice(start, start + count).map((e) =>
        c.item({ id: e.hex, title: e.name, symbol: e.emoji, marks: favourite(e) ? ["favourite"] : undefined })),
      actions: [c.itemAction({ id: "insert", title: "Insert", default: true }),
                c.itemAction({ id: "copy", title: "Copy", perform: "clipboard.write", notify: true }),
                c.itemAction({ id: "favourite", title: "Favourite", toggle: "favourite" })] })
  ]
}), { state });
```

## Components

Every component has an `id`, unique in its page, row children included. A
page has at most 40 components and at most one collection.

| `kind` | Members | What the Host draws |
| --- | --- | --- |
| `row` | `content`: up to 4 components, `style` | Its components side by side; columns inside, but no row directly and no collection |
| `column` | `content`: up to 8 components, `style` | Its components top to bottom; no columns or collections inside |
| `icon` | `source` `{symbol}` or `{app, symbol?}`, `label`, `size`, `style` | A system symbol or App icon |
| `image` | `source`, `label`, `width`, `height`, `fit`, `style` | A picture the Host loads |
| `progress` | `title`, `value`, `status`, `stages`, `stage`, `state`, `cancel`, `style` | A task's progress |
| `text_field` | `title`, `placeholder`, `value`, `status`, `accent`, `collection` | A one-line field; `collection` makes it that collection's search field |
| `multiline_text_field` | `title`, `placeholder`, `value`, `status`, `accent` | A text field of several lines that grows with its text, then scrolls; no `collection` |
| `choice_field` | `title`, `choices`, `choice_titles`, `value` | A pop-up |
| `toggle_field` | `title`, `value` (true or false, false by default) | An on/off checkbox |
| `text` | `title`, `text`, `style` | Text in the Markdown subset |
| `actions` | `actions`: up to 8 buttons | Event buttons (`id`, `title`) and page actions |
| `list` | collection members, `rows` (1 to 12, default 8) | Rows: `symbol`, `title`, `subtitle`, `accessory` |
| `grid` | collection members, `columns` (2 to 12 columns, default 8, or `"auto"` with `min_cell_size`; see [Resizable pages](#resizable-pages)), `rows` (1 to 12, default 6) | Square cells showing `symbol`, else `title` |
| `activity_list` | `empty_text` | This Plugin's active Host resources and native Stop controls; see [Host activities](keep-awake.md#live-activity-control) |

An `activity_list` is a top-level Host resource control, separate from a
Collection. A page may contain at most one. It accepts no owner, items or
actions from the Plugin. The Host updates its own rows and remaining seconds
while visible; Stop invokes no Plugin View Event.

The page lays its components out top to bottom. With a collection, the
components before it stay above, those after it stay below, and the
collection takes `rows` rows and scrolls. Without one, the page scrolls when
it is taller than the panel.

A **page action** performs a Host Service by its catalogue ID, `{perform,
input, id?, title?, closes_view?, notify?}`, on the user's click and without a View
Event, under the Capability that operation needs, as current standard
actions do. It may perform `host.showPluginSettings`, `selection.replace`,
`clipboard.write`, `clipboardHistory.show`, `open.url`, `open.path`,
`open.application` or `apps.openDeepLink`, with the input a
request of the same ID takes; its title defaults to the catalogue's. The SDK
builds one from its operation: `spinnet.open.url.action(url, { title:
"Homepage" })`, `spinnet.clipboard.write.action(text)`. An insert button
names the App it inserts into beside its title. A refusal or failure shows in
the view with the way to repair it, and the page action runs in the Plugin's
operation slot after anything it requested before.

No component, button or item action takes a `shortcut`. A page the Host
would not draw ends the View Session as a protocol violation, as in
The Host rejects unknown members or kinds, duplicate IDs, two collections, two
default item actions, an item offering an action the collection lacks, a
`collection`, `focus`, `reset` or `selected` naming nothing, or a
description over 256 KiB.

## Identity and immediate state

`page.id` identifies the View Page; within it, a component is identified by
`id` and `kind`.

- **Same page ID**: the Host keeps each component's immediate state, even
  when the component moved within the page or its other members changed. A
  `value`, a collection's `selected` and `page.focus` are initial values,
  applied only to a new or reset component or page. A kept field shows a new
  `status` or `accent` at once.
- **New ID, or the same ID with another kind**: a new component, from its
  description. A component left out of an answer is discarded; one that
  comes back later is new.
- **Another page ID**: the Host remembers the page on screen and shows the
  new one with its remembered state if it is among the last 4 pages shown
  besides the one on screen, or else new. This page memory lasts as long as
  the View Session and is not a stack: there is no Host Back. A
  `view` answer counts as a page change.
- **`reset`**: `["id", ...]` starts those components again from their
  description; `"page"` starts the whole page and its memory again. A reset
  applies to the answer that carries it only. A reset of a `text_field` or
  `multiline_text_field` whose input-method composition is open is dropped
  for that field.

The Host never replaces a kept field's text, caret or composition, so an
answer to any event (typing, `load_range`, `operation_finished`, `called`)
cannot undo or interrupt typing. A `multiline_text_field` follows the same
rules and also keeps where its text is scrolled. Composing text is never sent: `field_changed` follows
committed text, after a 100 ms pause. A `toggle_field` keeps its position
the same way; a click on it, or Space while it has focus, delivers
`field_changed` at once, without the pause. `values` carries a toggle as
true or false and every other field as its text. Answers cannot move focus;
`page.focus`, else the first `text_field` or `multiline_text_field`, else
the collection, is focused when a page is new or reset.

## Collections

A `list` or `grid` has `items`, or `sections` of `{id, title?, items}`, up to
2,000 items and 32 sections in all; or, with `total`, a window of them (see
[Windows of items](#windows-of-items)). Each item:

| Member | Bound | Use |
| --- | --- | --- |
| `id` | 64 characters, unique in the collection | Echoed in events |
| `title` | 256 | Row text, cell tooltip, VoiceOver label |
| `subtitle` | 256 | Secondary row text |
| `symbol` | 32 | Grid cell content, row's leading glyph |
| `accessory` | 64 | Trailing row text |
| `text` | 4,096 | Text for Copy and Insert item actions; else `symbol`, else `title` |
| `actions` | item action IDs | The item actions this item offers; all by default. Valid, but use a toggle and `marks` to offer one of two states |
| `marks` | up to 6 marks | The marks it carries, each named by a toggle item action of its collection |

**Item actions** are declared once per collection, up to 6 item actions:
`{id, title, default?}` delivers `item_action`; `{id, title, toggle,
default?}` does too, and toggles a mark; `{id, title, perform:
"clipboard.write" | "selection.replace", closes_view?, notify?}` is performed by the
Host on the item's text, as the operation's primary member `text`, without an
event and under the Capability that operation needs. The `default: true`
action (at most one) runs on Return and double-click; every action the item
offers is in its context menu, the default first, a toggle apart from the
others. An action may have an [`icon`](#icons), drawn before its title there:
give one to every action that does something, or to none, and none to a
toggle. Say in `title` what the action does to the item. The Host draws no
buttons for item actions and no bar below the collection. ⌘C performs a
`clipboard.write` item action when the collection has exactly one.

**Selection** is one item, kept by ID across answers; when its item leaves,
the item now at its position is selected, clamped to the last; when nothing
is selected and items exist, the first is. A new or reset collection selects
`selected`, else its first item, scrolled to the top. Scrolling keeps the
first visible item in place when items are added above it.

## Multiple selection

A `list` or `grid` may declare `selection: "multiple"` (`"single"` is the
default and behaves as above). The user then ⌘-clicks to add or remove an
item (the last selected item stays selected), Shift-clicks or presses
Shift with an arrow, Page or Home/End key to select the range from the
anchor, the item last clicked, and presses ⌘A to select every item. One
selected item is focused: the one last clicked or moved to. `"multiple"` is
refused on a collection with `total`.

- **`selected`** may be a list of item IDs, each once, for a multiple
  collection; the first of them in collection order is focused. A list is
  refused on a single collection.
- **Kept by ID.** Across answers the selected items still in the collection
  stay selected, wherever they moved; those that left drop out. When none is
  left and items exist, the item a single selection falls back to is
  selected.
- **One gesture, one event.** Return, double-click and a context-menu item
  action act on the whole selection: one `item_action` carries `items`,
  every selected item as shown (`{id, section?, text?, marks?}`) in
  collection order, and `item`, the item the gesture started on: the
  clicked or context-menu item, or the focused one for Return. A
  double-click or right click on an item of the selection keeps the
  selection; on another item it selects that item first. A row's toggle
  checkbox acts on its row alone.
- **What the menu offers.** The context menu of a selected item lists the
  item actions every selected item offers. An item action with
  `single: true` is disabled there, and ignored for Return and
  double-click, while more than one item is selected; `single` is refused
  on a single collection. A toggle shows checked only when every selected
  item carries its mark; the Plugin, which owns the marks, usually sets the
  mark on all unless all already carry it, then clears it on all.
- **Copy and Insert.** A `clipboard.write` or `selection.replace` item
  action, and ⌘C, use the selected items' resolved texts joined by newlines
  in collection order, under the same Capability as for one item. With
  `notify`, `operation_finished` carries `items` as well as `item`.
- **`selection`** in `submitted` and `action_chosen` maps a multiple
  collection to the list of its selected IDs in collection order.
- **VoiceOver** reads every selected item as selected and the collection as
  how many items are selected.

```js
c.list({ id: "clips", selection: "multiple", selected: ["a", "b"], items, actions: [
  c.itemAction({ id: "open", title: "Open", default: true }),
  c.itemAction({ id: "rename", title: "Rename", single: true }),
  c.itemAction({ id: "copy", title: "Copy", perform: "clipboard.write" })] })
```

## Selection changes

A `list` or `grid`, single or multiple, may declare
`selection_events: true` (`selectionEvents` in the builders) to keep, for
example, a detail pane in step with the item the user moves to. The Host
then delivers `selection_changed` once the selection has been stable for 250 ms
(at least the `field_changed` pause), with `page`, `collection`, `items`
(every selected item as shown, `{id, section?, text?, marks?}`, in
collection order: one in a single collection) and `values`. Without it no
such event is ever sent.

- **Settled.** Holding an arrow key moves the selection without an event
  and delivers one after the key is released; a selection that comes back
  to where the Plugin last heard it was sends nothing. A newer
  `selection_changed` for the collection replaces one still waiting.
- **Only the user's.** Clicks, ⌘-click, Shift ranges, ⌘A and keys send it.
  The initial selection, a reset, and changes an answer causes (items
  leaving, the selection clamped or falling back) never do, so an answer
  cannot cause another event. A selection waiting for its item in a
  collection with `total` is sent once the item comes.
- **Before a gesture.** A selection change still settling when the user
  performs an item action, a page action or Return is delivered first.
- **Provenance.** It is a page event: it is dropped when its page or
  collection is no longer on screen, changed kind or was reset.
- **Not a gesture.** Its answer may update or replace the page; one that
  carries a Requested Host Operation is a protocol violation.

```js
if (event?.type === "selection_changed") {
  return ui.showPage(page({ ...state, detail: event.items[0].id }), { state });
}
```

## Windows of items

A collection with `total` (at most 2,000) gives one slice of its items per
answer: `items` are positions `start` (default 0) onwards, and `start` plus
their number is at most `total`. Its `sections`, if any, are headers
`{id, title?, count}` whose counts add up to `total`; an item's section is
the one its position falls in. Without `total` every item is given.

- **The window.** The Host keeps the items within two screens (`columns` ×
  `rows` positions each) of what is on screen, at most 600, and lets the
  rest go. The scroll bar spans all `total` positions, so the user can drag
  or jump anywhere; a position whose item the Host does not hold shows a
  placeholder.
- **`load_range`.** When a position within one screen of what is on screen
  is missing, the Host sends `{"type": "load_range", "page", "collection",
  "start", "count"}` for the missing positions within its window, at most
  600. It is no gesture and not the user's doing, since the Host also asks by
  itself, so the answer cannot make the [calls that wait for the
  user](host-services.md#calls-that-wait-for-the-user). At most one is
  outstanding per collection: a
  newer one replaces one still waiting, so the Host asks only for what the
  user looks at now, and one already running is answered first. Answer
  with the page, the collection giving at least that slice and no reset;
  the Host merges it into its window. Positions it asked for that did not
  come are not asked for again until the total or sections change or the
  user moves onto one. A failed `load_range` shows inline and leaves the
  placeholders.
- **Answers to anything else.** An answer to typing, a gesture, `called` or
  `operation_finished` gives the slice the Plugin chooses, usually from
  position 0. When it keeps the collection and its `total` and sections are
  unchanged, the items it gives replace those at their positions, and the
  ones it does not give stay shown until the Host has asked for them again,
  so nothing outdated stays on screen; when its `total` or sections changed,
  only what it gives is kept and the Host asks for the rest.
- **Selection.** The selection is kept by item ID, with the item as last
  shown, even while the window does not hold it: Return, double-click, the
  context menu and ⌘C act on it. Moving the selection onto a position the
  Host does not hold selects that position and asks for it; the item there
  is selected when it comes, and until then Return and ⌘C do nothing.
- **Size.** Keep each answer to about 200 items: answer size, not search
  time, is what costs latency. The Host asks for about five screens at a
  time.

## Toggles and marks

An item action with `toggle: "<mark>"` (a mark is an ID of at most 32
characters) toggles that mark on an item. It delivers `item_action` like any
event action, and the item's snapshot carries the `marks` it had when the
user chose, so the Plugin knows which way it went. The context menu shows
the action checked for an item whose `marks` include its mark, and
VoiceOver reads it as checked. The Plugin owns the data: it answers with the
item's new marks, and refuses as it likes (a toast, no change). An item may
carry only marks its collection's toggle actions name; two toggle actions of
one collection toggle different marks, and a toggle performs nothing.

A List also shows each offered toggle as a leading checkbox. Clicking it
delivers the same item action, independently of the row's current selection
or default action. Its checked value changes only when the Plugin answers
with updated marks. A row that does not offer the toggle has no checkbox.

A Grid has no checkboxes: a cell whose item carries any mark shows a small
filled star in its corner, and the context menu still shows each toggle.

## Outcomes of page and item actions

A page action or item action the Host performs may set `notify: true`. Once
the Host has performed it, its outcome reaches the Plugin as
`operation_finished`, as a requested operation's does
([Requested Host Operations](host-operations.md#operation_finished)):
`operation` is the action's `id`, and for an item action `item` is the item
as shown when the user acted, the same snapshot `item_action` carries.

```json
{"type": "operation_finished", "operation": "copy", "perform": "clipboard.write",
 "outcome": "succeeded", "item": {"id": "1F408", "text": "🐈"}}
```

It runs in the Plugin's operation slot like the action itself, so ⌘C
pressed twice copies twice and is heard twice, in order. With
`closes_view`, when the view closes on success, the outcome is delivered
after the view closed, with `view_closed: true`, to a viewless invocation
([after the view closed](host-operations.md#after-the-view-closed)). An item action that delivers an event, a toggle
included, takes no `notify`: the Plugin hears it anyway.

**Empty, loading and failure.** A collection without items shows its
`empty_text` (default "No items"). While an event runs the view shows its
busy state; typing never waits for it. A failed event shows inline and keeps
the page.

## Keys and pointer

| Input | In the search field | In the collection |
| --- | --- | --- |
| Typing, Option/Command-arrows, Delete, ⌘A, ⌘Z | Edits the text | Typing returns to the search field, with a keyboard layout; with an input method selected it is ignored |
| Any key during an input-method composition | The input method | |
| Up, Down | Moves the selection one row | Moves the selection one row |
| Left, Right | Searching a grid, moves the selection one item; searching a list, the caret | Moves the selection one item |
| Page Up/Down, Home/End | Text | By a screenful, to the first/last item of `total` |
| Return | Default item action | Default item action |
| Click / double-click / right click | | Select / default action / context menu |
| ⌘-click, Shift-click, Shift-arrows, ⌘A | | In a multiple collection: add or remove / range / range / all ([Multiple selection](#multiple-selection)) |
| ⌘C | Copies the field's selection | The item's Copy item action, when there is exactly one |
| Tab, Shift-Tab | Next / previous field or the collection | Next / previous field |
| Escape | Closes the view | Closes the view |

Every field, `multiline_text_field` and `toggle_field` included, and the
collection are focus stops, in page order. In a `multiline_text_field`,
Return starts a new line and sends nothing; Tab and Shift-Tab move to the
next and previous stop, Escape closes the view, and Up and Down move the caret.
Space in a `toggle_field` switches it.

Return in a `text_field` without `collection` sends `submitted`. Return in a
search field while the answer to the latest typing is still to come sends
that typing at once, waits for its answer, and then performs the default item
action on the selection it produced; if that answer fails, nothing is
performed. Arrow selection crosses section boundaries with the column
clamped. In a field searching a grid the caret moves with Option- and
Command-arrows or the pointer, since Left and Right move around the grid (a
change to current while it is open, 2026-10-08). VoiceOver reads each item by its title, its item actions as custom
actions, and the insertion target line as text.

## Events

Page events name their `page`. The Host dispatches one only while that page,
and the component it came from, are still on screen with the same kind and
not reset since; otherwise it is dropped without a run.

| Event | Members | Gesture | The user's doing |
| --- | --- | --- | --- |
| `field_changed` | `page`, `field`, `values` | No | Yes |
| `submitted` | `page`, `field`, `values`, `selection` | Yes | Yes |
| `action_chosen` | `page`, `action`, `values`, `selection` | Yes | Yes |
| `item_action` | `page`, `collection`, `action`, `item` `{id, section?, text?, marks?}`, `items` (multiple collections), `values` | Yes | Yes |
| `load_range` | `page`, `collection`, `start`, `count` | No | No |
| `selection_changed` | `page`, `collection`, `items`, `values` ([Selection changes](#selection-changes)) | No | Yes |
| `called` | none | Yes | Yes |
| `operation_finished` | A requested operation's members, and `item` for an item action | No | No |

`values` holds every input of the page and `selection` the collection's
selected item ID (or null), or a multiple collection's list of selected IDs,
as they were when the user acted. `item` is the
item as shown then, with its resolved text where it differs from its ID,
delivered even if the item has since left the collection. `called` names
no page and is never dropped for a page change; see below. Events
from a form/detail view, `setting_changed`, `settings_swapped` and
`section_delivered` are unchanged. A gesture's answer may request an
operation; an answer to `field_changed`, `load_range`, `selection_changed`
or `operation_finished` may not. An answer to an event that is the user's doing
may make the [calls that wait for the
user](host-services.md#calls-that-wait-for-the-user); an answer to the others
may not.

## Calling the Plugin again

While a Plugin's View Session is open, an explicit call of any of
its scripted Actions (a Menu Item's Primary or Alternate Action, of the same
Command or another, with any overrides) goes into that session
(`repeated_calls_into_session`). The queued call receives a `called` event
and the session's last good state.

```js
if (event?.type === "called") {
  // input is the called Action's; state the session's last good state.
  const next = Object.assign({}, state, { scope: input.scope });
  return ui.showPage(list(next, next.scope !== state.scope ? ["scope", "results"] : undefined), { state: next });
}
```

- **Accepted at once.** The panel comes to the front where it is, keeping
  its pin and what the user is doing in it. The call is queued as it was
  made: its complete Action, in order behind the events already waiting,
  never merged with another call. As a gesture it waits while the Plugin
  has an operation outstanding ([Busy](host-operations.md#busy)).
- **Run in turn.** It runs the called Action's Command with that Action's
  input as it is then: the Plugin Settings when it runs, with the Menu
  Item's overrides, after the availability check an Action's start gets; a
  refusal shows in the view. `event` is `{"type": "called"}`, which carries
  nothing, and `state` the session's last good state, the state of the
  last answer that had a page or view, an earlier call's included. Its four
  seconds start when its script does, not while it waits.
- **Read under its own Action.** Its answer is read as an answer to the
  called Action: an `operation` it requests is authorized for that Action's
  Command. Nothing showed where text would go when the user called, so an
  insertion it makes or requests is refused with `target_not_shown`, as for
  the Action's start.
- **Only a page or view commits it.** An answer with a page or view makes
  the called Action the session's handler: later events run its Command
  with its input, page and standard actions use its authority, and only
  its own requests' `operation_finished` results reach it. Commands never
  combine their authority through the session. An answer with no page or
  view (`null`, a toast, an operation), a failure, a refusal, a timeout or a
  crash keeps the previous handler, page or view, and state; a failure shows
  inline, and the next call runs from that same state. `close: true` closes
  the view. An answer that breaks the interface ends the View Session.
- **What waited still counts.** Page events made before the call keep their
  provenance: one whose page and component are still on screen, unchanged
  and not reset, runs after the call, under the handler then; any other is
  dropped. Calls, `setting_changed`, `settings_swapped` and results are not
  page-bound. A call's answer with the same page ID keeps the page's
  immediate state, as any answer does; to start afresh on every call, reset
  the page.
- **A form/detail view.** A Plugin may answer a call with a
  form/detail `view`, which counts as a page change: the field changes,
  submissions, action choices and section deliveries waiting from the old
  view are dropped, as when a new form/detail view is presented. A Host-Fetched Section
  the new view shows with the same ID and `fetch` is kept when the call's
  Command is the one that showed it, overrides aside, and a response waiting
  for it is delivered again rather than fetched again; a call of another
  Command sends the new view's sections afresh under that Command.
- **Ending cancels.** Closing the view, the Plugin closing it, updating,
  disabling or removing the Plugin, or an
  answer that breaks the interface cancels every call waiting or running.
  The Host tells the user of each ("Cancelled: the view was closed") and
  replays none; the next call starts the Action as usual. A call whose
  script had started may already have used Host Services, which are not
  undone.

A call while no session is open starts the Action as usual. A Host Command,
which runs no script, keeps its own path whatever the Plugin declares.

## Insertion

[Requested Host Operations](host-operations.md#insertion) apply to pages:
`shows_insertion_target` is a page
member, `item_action` is a gesture whose answer may request
`selection.replace`, and a `selection.replace` item action or page action
checks its target as a requested one does. The target shown when the user
pressed Return, double-clicked or chose from the menu must be the App in
front when the Host inserts.

Since no button carries an item action, the Host shows the target in the
target line: one non-interactive line of Host text at the
foot of the page, drawn only when the page sets `shows_insertion_target` or
its collection has a `selection.replace` item action. It has no buttons, is
not a Tab stop, and VoiceOver reads it as text. The context menu's insert
item also names the App. A page that cannot insert shows nothing below its
collection.

## The SDK

[`spinnet.js`](../sdk/spinnet.js) adds `.action(input, { id, title,
closesView, notify })` to the nine operations a page action may perform,
`spinnet.ui.components` with `row`, `textField`, `choiceField`, `text`,
`actions`, `button`, `list` and `grid` (with `total` and `start`),
`section` (with `items`, or `count` for a header), `item` (with `marks`) and
`itemAction` (with `toggle` and `notify`), and since #81 `column`, `icon`,
`image` and `progress`, a `style` option on `text`, `row`, `column`,
`icon`, `image` and `progress` (camel-case members such as `fontSize` and
`cornerRadius`), and `icon` on `item`, `ui.page(options)` and
`ui.showPage(page, { state, toast, operation })`. Camel-case options become
snake-case members. The builders ask the Host for nothing; the Host checks
the answer.

## The helper protocol and the test kit

The helper installs these builders with the current SDK for every compatible
Plugin. Host-owned insertion-target identity never reaches the helper.

In the Plugin test kit, `run.answer()` reads a page as the Host does, its
page rules included, and `PluginTestPage` drives a View Session by recorded
gestures: typing, choosing, selecting, arrow keys, Return, double-click, the
context menu, ⌘C, buttons and scrolling. For a collection with a total it
keeps the screen around the selection, or where the test scrolled
(`scroll(to:)`), and asks for what it lacks with `load_range` as the Host
does; it performs page and item actions with the outcomes the test records
(`operationOutcomes`), closes an unpinned view (`isPinned`) on a successful
`closes_view`, and delivers `operation_finished` in the session or, after
the view closed, to a viewless run (`afterClose`). It applies
each answer through the same page memory the Host uses, so a test sees what
the Host keeps, and records what the Host performs for page and item actions.
`click(_:)` also presses a `progress` component's cancel by its ID or
title, only while the Host would draw it. `images(addedHosts:)` tells,
by component ID, what each `image` would show without the network: a
package resource read and decoded within the Host's bounds, or for an HTTPS
source `.loading` when the handler's Command could fetch it and `.failed` with
the reason the Host would show when it could not.
`call(_:input:)` calls an Action of the Plugin into the open session, by
default the handler's own, as `called`, with the handler following the rules above.
For a multiple collection, `commandClick(_:)`, `shiftClick(_:)`,
`extendSelection(_:)` and `selectAll()` change the selection as the Host
does, `selectedItems` lists it in collection order, and Return,
`doubleClick(_:)`, `choose(itemAction:on:)` and `copySelection()` act on the
whole selection; `menu(of:)` on an item of a selection of several items
lists the selection's menu, a single item action read "title (unavailable)".
The kit handles these gestures through the same page memory as the Host, so
`doubleClick(_:)` is the Host's click then second click.
For a collection with `selection_events`, each gesture that moves the
selection (`select(_:)`, `press(_:)`, the gestures above and the selection a
double-click or context menu makes) stands for a settled selection and
delivers `selection_changed` when the selection is somewhere the Plugin has
not heard of; `hold(_:steps:)` holds an arrow key for `steps` moves and
delivers one after release. An answer that moves the selection sends nothing,
and an answer to `selection_changed` that requests an operation throws the
protocol violation and closes the session, as the Host does.

## Styles, images and progress

Component Styles, `column`, `icon`, `image`, `progress` and an item's `icon`
compose displays such as a
track (artwork beside its title, artist and position), metric cards
(icon, large value, bar) or a package task (stages and a cancel);
[`fixtures/pages/`](../fixtures/pages/index.json) holds the three.

```js
c.row({ id: "now", content: [
  c.image({ id: "artwork", label: "Artwork of " + album, width: 96, height: 96, fit: "fill",
            source: { url: artworkURL }, style: { cornerRadius: 6 } }),
  c.column({ id: "info", content: [
    c.text({ id: "title", text: title, style: { fontSize: 17, fontWeight: "semibold" } }),
    c.text({ id: "artist", text: artist, style: { color: "secondary" } }),
    c.progress({ id: "position", title: "Position", value: position / duration, style: { color: "#1DB954" } })
  ] })
] })
```

### Layout

A `column` lays up to 8 components top to bottom, as a `row` lays up to 4
side by side. A row may hold columns and a column rows, never one of its own
kind directly and never a collection; rows and columns nest at most 3 deep
(a row in a column in a row). Every component inside counts toward the
page's 40.

### Component Styles

A `style` belongs to the component that carries it: nothing inherits it, and
the fields, choice fields, buttons, Collections, header, target line and
focus rings keep the Host's look. Each kind takes these members:

| Member | Kinds | Values |
| --- | --- | --- |
| `color` | `text`, `icon`, `progress` | A colour |
| `background` | `text`, `row`, `column`, `image` | A colour |
| `font_size` | `text` | 9 to 40 points, in step with the Host's body text should it ever scale (macOS does not scale it today) |
| `font_weight` | `text` | `regular`, `medium`, `semibold`, `bold` |
| `monospaced_digits` | `text` | `true` keeps changing numbers from shifting |
| `padding` | `text`, `row`, `column` | 0 to 24 points inside the background |
| `corner_radius` | `text`, `row`, `column`, `image` | 0 to 16 points |

A **colour** is `"#RRGGBB"` or `"#RRGGBBAA"` in sRGB, which the Plugin
chooses and the Host draws as given in both appearances; a named colour,
`primary`, `secondary`, `tertiary`, `accent`, `blue`, `indigo`, `purple`,
`pink`, `red`, `orange`, `yellow`, `green`, `teal` or `gray`, which follows
light and dark appearance and Increase Contrast; or `{"light": colour,
"dark": colour}` for one of each. Contrast against the background a custom
colour sits on is the Plugin's to keep.

### Icons

The `icon` component's `source`, a list or grid item's `icon` and an item
action's `icon` accept the same shapes:

| Source | What the Host draws |
| --- | --- |
| `{"symbol": "cpu"}` | A system symbol by its SF Symbols name |
| `{"app": "org.mozilla.firefox"}` | The App's icon in full colour |
| `{"app": "org.mozilla.firefox", "symbol": "macwindow"}` | The App's icon, with a system symbol as a fallback |

An App bundle identifier has at least two nonempty parts separated by dots.
Each part uses ASCII letters, digits or hyphens. The whole identifier is at
most 255 characters. An invalid identifier or fallback refuses the page.
If macOS cannot find the App, the Host draws the fallback symbol when given
and available, or leaves the icon blank. The App lookup is display-only and
requires no Capability. The script receives no lookup result, App path or
icon pixels.

An `icon` component draws at `size` points (10 to 64, default 16, in step
with the body text). The style's `color` tints a system symbol (default
`secondary`). VoiceOver reads `label` when present. Otherwise the component
is decorative. A Collection draws the icon at its own size as the row's
leading icon or the grid cell's content. An item can carry either `symbol`
or `icon`. A context menu draws an item action's icon at 16 points, a system
symbol in the menu's own colour, and nothing where macOS has no such symbol.
These sources are for View Pages. The manifest's
[Plugin Icon and Command Icon](manifest.md#plugin-icon) follow their own rules.

### Images

An `image` shows a picture the Host loads from its **Image Source** into a
frame of `width` × `height` points (16 to 424 each), which it keeps while
the picture loads and if it fails, so the page does not move; `fit` is
`fit` (the whole picture, the default) or `fill` (cropped to the frame), and
`label` is what VoiceOver reads. A page has at most 8 images.

| Source | Loaded from | Authority |
| --- | --- | --- |
| `{"resource": "artwork/cover.png"}` | A `.png`, `.jpg` or `.jpeg` file inside the package, by relative path without `.` or `..` parts; links are followed only while they stay inside the package | None needed |
| `{"url": "https://..."}` | An `https` address without user, password, port or fragment | The session's handler's own `contact_https`: the Capability declared for its Command, and a host it declares or the user added, redirects included |

An Image Source gives no access of its own: an HTTPS picture is fetched only
as the handler's own `http.request` could reach it, read again for every
picture, as a GET with no header of the Plugin's, no Credential Use and no
cookie, and its bytes never reach the script. A picture loaded under one
Command's authority is not shown for a handler of another Command without
loading it again. An HTTPS picture needs exactly the authority of the
handler Command's `contact_https`, and nothing else.

The Host decodes only PNG and JPEG, of at most 1 MiB (1,048,576 bytes), at
most 4,194,304 pixels and at most 4,096 pixels on a side, scaled down as it
decodes to twice the frame's points, so the full-size bitmap is never held.
It loads at most 4 pictures at once for every Plugin together, the others
waiting their turn, gives each network load 15 seconds, redirects included,
as a Host-Fetched Section's, and holds at most 16 MiB of decoded pictures
for every open View Session together, those the open pages show included.
To make room it lets go of the pictures no page shows, the least recently
shown first; a picture that still does not fit fails, with Try Again.
Ending a load, because the page no longer shows the picture or the session
ended, stops its transfer at once and frees its turn.

While a picture loads its frame shows a placeholder. A failed one (refused,
too large, not an image, unreachable) shows why and a **Try Again** button,
and the page stays; an answer that names the same source does not retry it,
another source loads afresh. An answer that names a picture already shown
loads nothing. Closing the view, or updating,
disabling or removing the Plugin ends the session, which cancels its loads,
drops what arrives later and lets its pictures go.

Decoded bitmap memory, rather than compressed transfer size, consumes the
cache budget. Size frames to what the page draws: several large pictures
can exhaust the page or cache limits even when their downloads are small.

### Progress

A `progress` shows how a task the Plugin describes is going, as the Plugin
answers it; the Host runs nothing.

- `value`, from 0 to 1, is a fraction the Plugin knows, such as a track's
  position or a disk's capacity used; without it the bar is indeterminate.
  The Host never derives a value, from the stages or anything else, so a
  task whose steps report no fraction, such as a package install, shows no
  percentage.
- `stages` (2 to 8 of `{id, title}`) name the steps and `stage` the one under
  way: those before it are done, those after it to come. The Host draws them
  across the width as a row of steps; without a `value` they take the place
  of the indeterminate bar.
- `state` is `running` (the default), `cancelling`, `succeeded`, `failed` or
  `cancelled`. A failed or cancelled task stops at its stage.
- `status` is a line of up to 256 characters, such as what the step is doing.
- `cancel`, `{id, title?}` (title default "Cancel"), is a View Action the
  Host draws only while the state is `running`: it sends `action_chosen`
  with its `id`, which is unique among the page's buttons, so the Plugin can
  attempt to cancel. While the state is `cancelling` the Host shows it
  disabled as "Cancelling…". Cancelling never means anything is undone.

The bar and the stage under way use the system's own progress indicators
and their animation; a Plugin defines no animation. A bar with a `value`
and a `color` is drawn by the Host in that colour, since the system's bar
takes no colour; an indeterminate bar is always the system's. VoiceOver reads the
title, the stage under way ("Pour, stage 2 of 4"), the status, and the
value as a percentage only when the Plugin gave one, else "In progress".

### Immediate state

Icons, images and progress keep no Immediate State; they are drawn from each
answer. A picture whose source and frame are unchanged is not loaded again,
and an indeterminate bar keeps running across answers to the same page, so a
refresh of a track or metric does not flash.

### Not included

Style objects reused by name and inheritance, images in items, images the
script produces, Canvas, video and custom continuous animation.

## Resizable pages

Whether the user may resize a page's
panel is the page's choice, not Pin's: Pin only keeps the panel above other
Apps and remembers where it was.

```js
ui.page({ id: "search", title: "Emoji", resizable: { minHeight: 240 }, content: [
  c.textField({ id: "query", title: "Search", value: query, collection: "results" }),
  c.grid({ id: "results", columns: "auto", minCellSize: 44, total, start, items })
] })
```

- A page with `resizable` (`true`, or `{min_width, min_height}`) lets the
  user resize its panel, pinned or not, down to its minimum width (440 to
  1,200 points, 440 by default) and height (120 to 900 points, 160 by
  default), and never smaller than the page needs: everything outside its
  scrolling region and one row of its collection (40 points of a page
  without one). Once the user has resized it, the page fills the panel: its
  collection, or the whole page when it has none, takes the width and height
  left and scrolls; answers no longer change the panel's size. A page whose
  minimum width is more than 440 points opens at no less than its minimum
  width and height and fills the panel from the start, as if resized.
- A page without it, and every form/detail view, keeps the Host's default
  layout whether pinned or not: 440 points wide, as tall as its content. A
  panel the user resized for an earlier page returns to that when such a
  page replaces it.
- A `grid` with `columns: "auto"` takes as many cells of at least
  `min_cell_size` points (32 to 128, 48 by default) as its width holds, 2
  to 24 columns; at the default width a 48-point minimum gives 8. The Host
  chooses again as the panel is resized, without running the script: moving
  by rows, a screenful and `load_range` follow the columns there are, and
  the Plugin still gives the items and batches. A grid with a number of
  columns keeps it at any width, its cells filling the width from the left.
- Nothing tells the Plugin the panel's size. Use [passive viewport fit](adaptive-layout.md) to vary bounded passive
  card density by available size; no resize script runs.
- The Host remembers a pinned panel's size only for a page that declares
  `resizable`; any other page opens at its content's size where the pinned
  panel last was.

These bounds follow from the panel and its components: 440 points is the
width every component is laid out for, 24 columns fill a wide display at the
smallest cell, and a screen never holds more than a collection's window of
600 items, so the rows the Host counts are at most 600 divided by the
columns. Resizing re-lays out the held cells without reloading their data;
current latency requires measurement on the current build.

[Adaptive cards and passive viewport fit](adaptive-layout.md) are separate
from a Collection Grid and add no resize event.

## Unavailable page features

Pages do not offer URL fields, totals over 2,000 items,
Host-side sorting/filtering, settings controls or Host-Fetched Sections, focus
requests, dirty-draft vetoes, page
stacks or local dialogs. A Plugin may use a form/detail `view` for a step
requiring its fields, settings controls or fetched sections. A rejected answer
does not roll back Host Services its script already used.

## Budgets

A page counts against the 256 KiB view description, `state` against
64 KiB, each event and each call against the four-second deadline from when
its script starts, and typing against the
150 ms (warm) and 300 ms (cold) p95 targets, as in current. A Host holds
at most 40 components per page, 2,000 items per collection (given in one
answer, or as its `total`), 600 items in a collection's window, and 4 pages
in page memory. A `load_range` asks for at most 600 positions, and
a `multiline_text_field` holds at most 16 KiB (16,384 bytes) of UTF-8 text:
the Host refuses a longer `value` and takes no typing past it, so its text
always fits `state` and an event. Since #81 a
column holds at most 8 components, rows and columns nest at most 3 deep, a
page has at most 8 images, and the Host decodes a picture of at most 1 MiB,
4,194,304 pixels and 4,096 pixels on a side, loads at most 4 at once and
holds at most 16 MiB decoded, shown pictures included. Since #80 a
resizable page's minimum is 440 to 1,200 points wide and 120 to 900 points
tall, and an adaptive grid has 2 to 24 columns of at least 32 to 128 points.

## Host-run sources (#82)

A current page may append `sources` and a text component may append `bind`.
See [sources](sources.md) for visibility, authority, retention, formatting,
change-gated `source_delivered` events and bounds. Sources do not alter a page's
Immediate State and offer no background schedule. HTTPS is once-only in this addition.

For adaptive cards and viewport profiles, use the
[Current page schema](../schemas/pages.schema.json) and
[stable adaptive schema](../schemas/adaptive-layout.schema.json).
