---
version: alpha
name: Spinnet
description: >-
  Host windows (Settings, the Library, Host panels and sheets), the Menu and
  what stands inside a Plugin View, in macOS Liquid Glass.
# Format: Google Labs' DESIGN.md (https://github.com/google-labs-code/design.md).
# HostStyle.swift implements these tokens and the design canvas draws
# them; a difference between the three is a bug in one. A colour is the
# canvas's Light drawing, its Dark one in the comment; code uses the macOS
# colour named there or HostStyle's Light/Dark pair. Dimensions are points.
colors:
  primary: "#0A6CF0"                 # the accent: controlAccentColor, drawn as Blue; #3C8CFF
  label: "#1D1D1F"                   # labelColor; #F5F5F7
  secondaryLabel: "#6E6E73"          # secondaryLabelColor; #A1A1A6
  tertiaryLabel: "#76767B"           # tertiaryLabelColor: glyphs, placeholders and disabled text only
  separator: "rgba(0, 0, 0, 0.08)"   # white at 8%
  fill: "rgba(0, 0, 0, 0.05)"        # white at 5%
  groupCard: "rgba(0, 0, 0, 0.035)"  # HostStyle.Settings.cardFill; white at 5%
  windowBackground: "#FFFFFF"        # windowBackgroundColor; #1E1E20
  refused: "#C01F2F"                 # #FF6B76
  refusedText: "#9B1C28"             # #FF8A93
  status:                            # dots and stage glyphs; their words stay Label
    done: "#34C759"                  # systemGreen
    needsAttention: "#FF9500"        # systemOrange
    failed: "#FF3B30"                # systemRed
    ongoing: "{colors.primary}"
typography:                          # SF Pro, the system font, scaled by Text Size
  micro: { fontSize: 10px, fontWeight: 600 }
  caption: { fontSize: 11px, fontWeight: 500 }
  bodySm: { fontSize: 12px, fontWeight: 400 }
  body: { fontSize: 13px, fontWeight: 500 }
  bodyStrong: { fontSize: 13px, fontWeight: 600 }
  cta: { fontSize: 14px, fontWeight: 600 }
  pageTitle: { fontSize: 16px, fontWeight: 600 }
  titleSm: { fontSize: 20px, fontWeight: 600 }
# rounded: xs for sidebar selection and thumbnails; x2l for the stage, Host
# panels and sheets; x3l for the Settings window; the rest as Components says.
rounded: { xs: 8px, sm: 10px, md: 12px, lg: 14px, xl: 16px, x2l: 22px, x3l: 24px }
spacing:
  s1: 4px
  s2: 8px
  s2_5: 10px
  s3: 12px
  s4: 16px
  s5: 20px
  s6: 24px
  s8: 32px
  control: { xs: 20px, sm: 28px, md: 36px, lg: 44px }   # the only control heights
  window:                            # the Settings window
    sidebar: 220px
    header: 52px                     # form pages only
    column: 560px                    # form pages
    sideColumn: 392px                # stage pages
    stageInset: 10px
motion:
  disclosure: { duration: 240ms, timingFunction: "cubic-bezier(0.22, 1, 0.36, 1)" }
  reduceMotion: { duration: 120ms }  # the cross-fade that replaces every spring
---

# Spinnet design

## Overview

How Host windows look (Settings, the Library, Host panels and sheets), how the
Menu looks and how a Plugin View's content looks. The tokens above are the
values, the same in all three; the sections below say where they go. Draw
boards and write AppKit views from this file; when a design needs a rule it
lacks, add the rule here first. Where this file is silent, the
[Liquid Glass Design Spec](https://github.com/Duoasa/Liquid-Glass-Design-Spec)
decides.

## Colors

Spinnet has **one accent**, `primary`: the macOS accent colour, with no accent
setting of Spinnet's own. It marks exactly these things:

- the current selection: the sidebar row, a switch that is on, a chosen card's
  ring;
- a view's one primary action, as a filled button;
- links, the sidebar's page icons, soft badges, and Plugin Icons drawn as
  single-colour symbols;
- the place a dragged Menu Item would fill;
- progress that is running.

**Status colours report state** as a dot (in a status pill or beside a word)
or as a stage glyph (a check, a warning sign); the words stay Label or
Secondary. Destructive titles (Clear History, Remove) use `refusedText`.
In pop-up and context menus, Remove and Delete use `refusedText` for the
trash icon and title on a clear background. The pointer or keyboard selection
adds a `refused` fill at 18% opacity, rising to 24% when pressed. Disabled
commands use the system disabled text colour on a clear background.

**Icons bring their own colour.** An App icon, a Finder icon, a website's icon
or a full-colour Plugin Icon is shown as it is. A website's icon is a tile of
an App icon's shape; a small or transparent one lies on white. A picture the
user chose for a Menu Item keeps its proportions and transparency; one that
fills its corners gets an App icon's rounding.

**A Menu Item's icon can take a colour** when it is in a single colour: a
system symbol, a Lucide icon or a Plugin's own symbol. The nine icon colours
are `HostStyle` tokens with a value for Light and one for Dark; without one the
icon takes the accent. A full-colour icon never takes a colour.

**One Plugin, one icon.** A Menu Item placed from the Library shows the icon
the Library shows, except where it opens a website, file, folder or App with an
icon of its own.

**The stage carries the colour.** Behind the Menu on the stage pages, and in
the Appearance tiles, sits the flowing wallpaper: Pearl, a pearly liquid in
the manner of Apple's Iridescence, its colour following its folds, so the Menu's
glass has light to bend. Its crests are in focus and its depths blurred; blurred
all over, it would seem to stand still. Dark has a picture of its own, a black
film with the same colours, never the light one under a veil. Everything else is neutral: form pages sit on
`windowBackground`, cards on `groupCard`.

## Typography

Hierarchy comes from weight, size and order together. `pageTitle` is the
largest text in a page's content area; only the app name on About, General and
the Welcome Guide's first step is larger, in `titleSm`. Values and states are 13 pt or smaller: a state goes
in a status pill, a number beside its label, in tabular digits.

Text is Label or Secondary. A secondary line under a row title carries data (a
count, a time, a size); Settings controls get a title and the control only.
What another choice switches off is left out, not greyed, and comes back with
that choice. A list of one is no choice: a Plugin with one Action has no
Actions to pick in the Configuration Sheet.

The system font spaces its letters for each size, so nothing sets letter
spacing. Every size is on the scale; 10 pt, `micro`, is macOS's smallest.
Text that wraps gets 2 more points between its lines, never ends in a lone
short word, and keeps a Chinese word, or a number and its measure word, on one
line. Chinese is set apart by a space from Latin letters and digits, not from
other Chinese. Inline code is a point smaller than the text around it.

`…` marks work in progress (Loading…) and nothing else: buttons, menu items,
prompts and placeholders end without it, where it reads as text cut short.

## Layout

**The grid.** Margins, gaps and paddings are spacing tokens, and sizes are
multiples of 4; 2 and 6 appear only where a selection, thumb or well sits
inside its own container. Inside a control, chip or status line, a glyph,
dot or spinner sits 4 from its own label; the leading icon of a row, banner
or menu item keeps that row's gap. A title and its subtitle stack 2 apart.
Icon and glyph sizes follow the type they sit beside. A Lucide icon is drawn
at 91% of its box; the box keeps its size and gaps. Its line scales with it but
is never thinner than 1.4 pt, or 1.75 pt for a check mark on its own.
Native AppKit menus and buttons keep the system's metrics, and the Menu's keys
are measured in ring radii and angles, so its gutters keep their own values.

The Settings window is the native sidebar beside the page. The sidebar is
`window.sidebar` wide so the longest page name, Privacy & Permissions, fits on
one line at 13 pt (the spec's 180 is too narrow for it).

- **Form pages** (General, Privacy & Permissions, About) put the page title in
  a `window.header` band and centre a `window.column` column 20 below it. Each
  group is a **section label** (13 semibold, title case, a count in Secondary beside
  it, the section's actions at the right of the same line) 4 above its group
  card; groups sit 20 apart, so a label always reads with its own card.
- **Privacy & Permissions** gives each group one large icon in a **group
  header** inside its card, in place of the section label, and its rows none.
  Only a Plugin keeps an icon of its own, 32 on a square of radius 8, centred
  under the group's so that both names start together. Rows put the status
  under the name as a status dot and a `bodySm` Secondary line. A permission
  that is missing names what
  needs it, and only such ones are counted, coloured and offer an
  accent-filled Enable; one nothing needs says Not needed, without a dot. Their
  buttons share one 128 wide column and say only the action; VoiceOver hears
  the full title. Below them the page answers
  two questions in order: what Spinnet collects (one switch; its choices show
  only while they do something) and what Plugins keep. What a Plugin can reach is not
  here: it is read where the Plugin is, in its details.
- **General** keeps its master switch centred above the groups: Spinnet's icon
  at 68 and its name in `titleSm`, then a 44 pt Inactive | Active control 264
  wide, radius 14, with thumbs of radius 10 inset 4 and labels in `cta`.
  Active tints its thumb with the accent at 14% and accent text; Inactive is
  the white thumb. Its Configuration group comes last: importing asks first in a
  sheet, since it relaunches Spinnet and can agree to access, and lists what is
  replaced, what this Mac keeps, the access that is new here and the
  credentials to enter again. Undo stays in the row until Spinnet quits.
- **Stage pages** (Menu, Appearance) have no header band. The stage fills the
  page's left side, `window.stageInset` in from every edge. The
  `window.sideColumn` column sits 20 from the right edge and 16 from the
  stage; its title sits at its top on the centre line of the stage controls,
  and its content starts 56 from the top. Stage controls float 8 in at the
  stage's top corners, with Undo | Redo at the top right on both pages.
  - **Menu**: Library and Marketplace are the column's pane titles; the page
    title stays for VoiceOver only. The Menu to edit sits at the stage's top
    left, a pop-up naming the default Menu or the App being edited that opens
    the App Override menu under it. Add empty Slot sits beside Undo | Redo.
  - **The Library**, top down: what was updated, until it is read or
    dismissed → an updates row while any Plugin has one (soft
    badge, count, Plugins, Update All) → search, the Plugin Tags pop-up (All
    Plugins, Updates, each tag in use), Check All for Updates, Library options
    → Plugin cards two to a row, On the Menu then Not on the Menu.
    Recent Updates shows the latest five records grouped by day. Each row
    uses the Library card's 28 pt Plugin Icon, even when highlighted. Show
    All expands the list in place to a maximum height of 300 pt. Show Fewer
    stays below the scrolling history. A failure anywhere in the history
    that still needs a retry marks Recent Updates.
  - **The Marketplace**, top down: the repository pop-up, Refresh,
    Repositories → search, the filter pop-up (All Plugins at first, Not
    Installed, Installed) → Published Plugins as a list, one a row, under a
    sort pop-up. Installing never blocks the list: what is chosen meanwhile
    waits for its turn. A Plugin just installed keeps its row, whose button
    becomes Show in Library: it leads to the Plugin's card, ringed for a
    moment, which is dragged onto the Menu from there.
  - **Searching** goes over both panes: the words stay when the pane changes,
    and a search without a match says where the Plugin is and leads there.
    Refreshing never empties a list; when it fails, a line over the list says
    why.
  - **Plugin details** are one page for both panes and take the place of the
    list under a Back button with the list's name; the list keeps its search,
    filter and scroll. Top down: the header with the one thing to do (Install,
    Update, Allow, or ⋯), one sentence on what the Plugin is for, Actions in the order
    a Menu Item made from the Preset has them, Access with the most serious
    first, Release Notes, Information. A long list of Actions
    folds behind Show All. What an uninstalled Plugin contains is read from its
    package; while that runs or when it fails, the Actions section says so.
  - **Appearance**: the page title is the column's title, and Reset sits
    beside Undo | Redo. The column holds Menu Theme as Visual Choice Tiles,
    then Menu, Menu Font and Settings Window as group cards. The Menu on the
    stage has the size it opens at on the display containing Settings.
    Only the display's usable area can limit the Alternate Ring. When the
    Menu extends beyond the stage, the hint invites dragging to see the
    rest. The Menu returns to the centre when it fits. In Alternate Ring mode,
    Appearance previews the selected Slot's Alternate Actions or the first
    Slot that has them. All configured arcs are within dragging reach.
    Moving between Slots keeps the Menu in place. A Slot without Alternate Actions
    shows no ring. If no Slot has Alternate Actions, the stage hint explains
    how to add them.
    Hub Size sits below Menu Size. It scales the Hub and the App icon from
    60% to 140%, with 100% as the default. At Medium the default Hub has a
    63 pt radius. Slot centres move by half the change in radius so that the
    Menu's outer edge stays in place. On release the slider snaps within
    four percentage points of Small, Default or Large. Typed values stay exact.
- **The Welcome Guide** is a sheet laid out as a stage page: stage left, column
  right, at the same insets. The stage and the footer stay while the column's
  content and what stands on the stage change with the step. The stage shows the
  step's result as it is chosen, on the user's own Menu where there is one, and
  what the user tries out happens there. Progress is a Slot ring with one Slot
  per step beside the title. The footer keeps Skip at the left, Back and the
  step's one filled button at the right; that button never waits for a practice.
  A step the user has completed goes on by itself a moment after its last check
  appears; one they went back to stays until they change it, and one that only
  shows or offers a choice waits for the button. Each step says in one short
  sentence what it is for, and a line adds a detail only when the user needs it
  to act. What the guide only shows plays on a drawn screen on the stage: it
  runs no Action, reads and changes nothing, and names no third-party App.
  Clicking a line in the column plays it again, and under Reduce Motion each
  line goes straight to its result. Nothing on the stage carries meaning the
  column does not say. Checking a recommended Plugin agrees to its access, with
  no sheet. The others are asked about once, in one sheet that lists what each
  asks for, and in one line those that ask for nothing.
- **Sidebar foot**: one glass card 10 in from the sidebar's edges, with two
  single lines that never truncate: the title, then the set triggers as glyphs
  or the reason something needs attention. A click opens the Open Menu panel,
  or turns Spinnet on when it is off. While Spinnet is off the card follows a
  Library card with something to do: the mark and dot in gray, the name Spinnet and
  a filled Turn On button, on one line. The whole card is still the button.
- **Host panels** (a Plugin View, Clipboard History, Homebrew Services, a Task
  window): a 44 pt title bar with Close at the left and Pin at the right as 28
  glass circles 8 in, concentric with the panel's corner, and the title in
  `cta` centred with an optional 12 pt subtitle under it. Below it the content
  keeps two lanes and no box of its own:
  - **surfaces** (a List card, a picture, a progress card) sit 8 in from the
    sides and the foot with radius 14, so a 440 panel leaves 424 for its
    widest picture;
  - **text and controls** (fields, buttons, section labels, a Grid's tiles)
    sit 16 in. Inside a surface its content sits 8 in again, so a List row's
    title lines up with the text outside; the row's selection sits 2 in with
    radius 12.

  A surface never holds another surface. A toast is an inverse chip near the
  View's foot. The panel is glass over whatever is behind its window.
- **Clipboard History** shows its App filter on view: a row of App chips under
  the search, All Apps first, scrolling sideways with a fade at the right
  edge; an empty history has no such row. An image row is 160 high around a
  216 × 144 picture, fitted whole and never cropped. The foot counts the
  entries, or the selected ones. A selected or hovered row shows Pin Item
  at the right. A pinned row keeps its filled pin visible. Within the
  current filters, pinned items come first and each group follows the
  chosen sort. A row pin is independent of the title bar's window pin.
  The open list follows what is copied and what expires. Collecting is
  the normal state and goes unsaid. When it is off
  that is said once, with Turn On: in a banner over the entries still kept, or
  in the middle when there are none.
- **A copied image** opens at its actual size, or as large as three quarters
  of the screen's width and height hold, in a window that is all image but for
  the title bar and one 44 pt control row: previous and next, zoom, the two
  sizes, then where it came from, Copy and Paste. Actual size is one image
  pixel per point, or per screen pixel for a Retina image. A smaller image is
  never enlarged on opening; one over three times longer than wide fills its
  short side and scrolls. The image follows the window's size until the user
  zooms, and a window the user has sized keeps that size for the next images.
  It behaves as in Preview and Quick Look: pinch or ⌘-scroll zooms at the
  pointer, a double-click zooms in and back, a drag moves the image when it is
  larger than the window and the window otherwise, arrows go through the
  images, and it follows the list's selection.
- **Action feedback** never opens a window or takes focus. After half a
  second a chip shows at the bottom centre of the screen the Command acted
  on, 48 above the visible frame and over every app: spinner, Menu Item title,
  Cancel. A Plugin toast outside a visible View uses the same chip. A quick
  success shows nothing; after a spinner, a check for 1.5 s. A failure says
  what failed and why in Host words for 3 s, or 6 s with a button: the way to
  what must be put right (the page in Settings, System Settings, the App to
  open), and Retry only when running it again can help. An empty Slot offers
  Add Menu Item, which opens Settings with that Slot selected.
- **Undo before asking.** What can be put back happens at once, and a toast
  at the bottom centre of the screen says what happened and offers Undo for 8 s;
  a new one ends the one before. That place holds for every page, the stage
  pages included. A question comes first only when nothing can put it back, or when there is a real choice, such as keeping a Plugin's data;
  a Plugin that keeps nothing is removed without one. Clearing the whole
  Clipboard History is the one exception: a sheet asks first, and the toast
  still offers Undo. Deleting chosen entries asks nothing.
- **Notices stand where they are settled**, never in an alert: a Menu Item
  whose access is missing carries a warning mark on its icon, with the way to
  allow it first in its menu, and placing one says so once in a toast with that
  button.
- **The Plugin sheet** holds a Plugin's settings and what it keeps; a Plugin
  with neither has none. Every change applies at once, so its only button is
  Done; ⌘Z takes a change back. A field that cannot be used says why under
  itself and the last good value stays in use. A choice's own fields sit under
  it and show only while it is chosen.
- **Access is read, never set.** Installing, an update that asks for more and
  Allow show the same rows: the most serious first, each with what the Plugin
  uses it for in the author's words, and a High Risk mark on those that can
  change the user's content without asking each time. The confirming button
  agrees to all of them. An update lists only what is new, and a sheet about
  several Plugins starts with the one that asks for the most serious access. No
  row has a switch, so none is needed to understand what a Plugin has; removing
  it takes all of that back.
- **Menus with a second level** never go deeper than two. The second level
  opens beside its row, which stays marked, by hover, click or →, and closes
  with ←. A row that needs the user carries its button in place. A row with
  nothing behind it says so (None yet) and does not open.
- **Menu items** that do something start with their icon; an item that chooses
  (a filter, an order, a repository), a toggle and a line of status have none.
  Within one separated group either every item has an icon or none has. An
  action keeps its icon and its name wherever it appears, and what removes
  something comes last, after a separator, with the trash. The Host's icons are
  Lucide's, a Plugin's are system symbols, and an item that stands for a
  Plugin shows that Plugin's icon. A menu opened on a thing lists what can be
  done with it, never its name or its settings: the thing is selected behind it.
- **Choosing an icon** uses a panel under the icon that stays open while icons
  and colours are tried, each shown at once. Its pages are SF Symbols, Lucide
  and Images; it opens on the chosen icon's page, else on SF Symbols. Both icon
  sets open on Common, some 130 icons that also stay in their own groups; the
  group of a chosen icon that Common lacks opens instead. A search covers all
  groups until one is picked, and leaves the group as it was. Changing pages moves nothing around the page. The name of the icon,
  colour or picture under the pointer or the keyboard cursor shows at once in a
  small inverse chip above it, never as a tool tip that waits. A search counts its matches in both icon sets on their segments, and a
  page without any offers the other's. Reset Icon and Color is its last row.
- **Choosing an App** uses the App list, a panel under its pop-up with the
  search focused: running Apps first, then every App by name; ↑ ↓ and Return
  choose. Choose in Finder is its last row, for an App the list does not have.
- **Fields** say where typing goes with the caret. Only in a sheet or a Plugin
  View with several fields does the one in use also have a ring, 3 pt of the
  accent at 45% drawn in the field's own shape; a search field, and an only
  field, have none.
- **Sheets** (Host Confirmation, the Configuration Sheet): 20 in, a
  `pageTitle` title, then two buttons 8 apart with Cancel on the left. The confirming button is filled: the accent, or
  `refused` when the action cannot be undone or clears the whole Clipboard
  History. Return presses an accent button and never a `refused` one; Esc
  always cancels. A sheet is as
  tall as what it holds; what does not fit scrolls between the title and the
  buttons, which stay in place.
- **Scrolling content** fades at the top and the foot while more lies beyond
  that edge; what the keyboard or a link brings into view stops clear of the
  fade. Without it: text being edited or selected, images, stage glass, and
  lists whose own rows meet the edge (Clipboard History, a Plugin View's List
  or Grid).

## Elevation & Depth

Four layers, top down: controls in glass, reading content on matte cards,
the stage's light, the window base. **Glass** is for the sidebar, buttons, the Menu, floating panels such as Open
Menu, and the stage's chips, and is regular glass. Stage controls are lighter: a
thin white veil with a hairline edge, so the wallpaper keeps its own colour
behind them. Glass never sits
on glass, except a glass button such as the sidebar foot card; a card inside a
glass panel is solid white.
On a white panel glass has nothing to bend, so in Light a glass button or
pop-up has a 0.5 pt hairline, black at 12%, and a short shadow outside it.

**A floating panel in a borderless window** (the App list, the toast) is
round all the way out: its content is clipped to the corner radius, because
glass darkens the square corners of its window, and `HostWindowShadow` casts
its shadow, because the system's draws a black line around it. Check such a
panel on a real screen, Light and Dark, over a light part of the stage: a
capture from beyond the screens shows neither fault.
`BorderlessWindowGuardTests` lists every borderless window.

**Cards** hold reading content in one layer, never a border inside a border.

Only rounded rectangles, capsules and circles carry glass. Reduce
Transparency turns glass opaque; Increase Contrast adds a 0.5 pt stroke at 30%
Label.

## Shapes

Corners are concentric: an inner radius is the outer radius less the inset
(panel 22, 8 in → card 14, 6 in → well 8; stage 22, 8 in → stage control 14;
List card 14, 2 in → selection 12). The rule binds every shape 8 or less from
its container's edge; further in, a shape keeps its own radius. A circle 8 in
from a 22 corner is 28 across.

## Motion

Springs start from the value on screen, so a motion can be interrupted and
redirected. HostMotion has four: `raise`, 0.30 s at damping 0.80, for a key
rising under the pointer; `settle`, 0.22 s at 1.0, for a press or a running
Action settling; `openClose`, 0.34 s at 1.0, for the Menu or a panel
appearing and leaving by the same path; `layout`, 0.36 s at 1.0, for a layout
change inside a window. A glass control grows to 1.01 on hover (0.14 s) and
shrinks to 0.985 on press (0.09 s), a round one to 1.04 and 0.96; under Reduce
Motion it changes tint only.

Every control the Host draws answers the pointer through `answerPointer(_:)`,
which lays a tint over the control's fill: one step on hover, a deeper one from
pointer down, back again as the pointer drags away. Rows, segments, the halves
of a joined control and buttons without a surface change tint and keep their
size; a text link changes the colour of its text alone. Of a joined control
only the half under the pointer answers. A disabled control does not answer.
The system focus ring shows in the control's shape once the keyboard moves the
focus there, never after a click. Controls AppKit draws keep AppKit's looks.

A collapsible group opens on `disclosure`.
Turning Spinnet on from the sidebar foot is the one showy motion, about 1.3 s:
the accent floods the card from the button, the mark swells in white without
turning, two rings leave the card, and Open Menu opens from the mark in a burst
of small dots, its status dot pulsing once and its glyphs popping in one by one. Under Reduce Motion the card just changes. The stage's
wallpaper flows onward through a seamless 24 s loop, never swaying in place. Under Reduce Motion every spring
becomes the `reduceMotion` cross-fade and the wallpaper holds still.

## Voice & Content Strategy

Use `GLOSSARY.md` terms. Button titles use title case ("Check Now"); row
titles keep the strings `Localizable.xcstrings` already has. A value with a
unit keeps both ("128 entries", "23 days left").

## Components

| Component | Size | Shape and colour |
| --- | --- | --- |
| Group card | rows of 44 | radius 12, `groupCard`, a 0.5 pt `separator` edge, hairlines inset 10 |
| Row | min 44, padding 8 × 16 | optional 22 soft badge or 22–32 icon, 13 pt title, optional 12 pt data line, trailing control (a status pill may precede it) |
| Button | 28 high, 12 side padding | radius 10, glass; the primary one is an accent fill with white text; adjacent buttons share one glass container, 8 apart |
| Icon button | 28 circle | glass, Label glyph |
| Pop-up | 28 high | radius 10, glass, up-down chevron |
| Checkbox | 16 | radius 4; accent with a white check when on, Label at 10% (16% in Dark) when off |
| Pop-up menu | items 24 high | radius 12 panel, 4 padding, items of radius 8; a check column, a 16 icon where the item does something, the title, a Secondary count at the right; separators inset 8; the chosen item names the pop-up |
| Two-line menu row | 40 high | radius 8, 24 icon, 13 pt title over an 11 pt Secondary line that may start with a status dot; at the right a time, or a 24 high button |
| App list row | 32 high | radius 8, 20 App icon (a 16 glyph in its place for Choose in Finder and for removing), 13 pt name, a Secondary note at the right; the highlighted row is accent with white text |
| Access row | min 44 | a caret, a 22 soft badge, 13 pt title over a `bodySm` Secondary line with what the Plugin uses it for; High Risk at the right of the title, a 12 pt warning glyph and a `bodySm` Secondary word; the whole row opens on what it allows and reaches, labels in a 104 wide column |
| Pane title | `pageTitle`, 20 apart | a tab list of plain titles: the chosen pane in Label, the others in Secondary |
| Stage control | 28 high | white veil at 28% (Dark 10%) with a 0.5 pt white edge at 55% (Dark 18%), radius 14 (an icon button is a 28 circle), no blur or shadow; text takes the spec's light-glass shadow, white at 45%, 2 radius, 0.5 down |
| Two-button capsule | 28 high | capsule of two 36-wide buttons with a 0.5 pt divider: Undo and Redo on the stage, as a stage control; a button dims when it has nothing to do |
| Switch | 52 × 24 | accent when on, `fill` when off |
| Segmented control | 28 high | `fill` track radius 12, white thumb radius 10, 2 inset, segments 2 apart; 12 pt titles, at least 6 clear on each side, semibold Label when chosen, medium Secondary otherwise |
| Slider with stops | 20 high, its scale 18 more | 4 high `fill` track, accent up to the 20 white thumb and never crossed by marks; under it a 2 pt Tertiary dot at each stop when they are not all named, then 11 pt Secondary names, the chosen one semibold accent; names stay within the track's ends. The thumb takes the hover tint with the pointer anywhere on the slider, the pressed one until it is let go, and keeps its size. A scale of unnamed stops fades in only while the pointer is on the slider, in room it always keeps. The thumb follows the pointer and settles on the nearest stop when let go; a click or an arrow key glides it there. The value with its unit stands at the right of the title |
| Icon cell | 40 high, eight in a row, 2 apart | radius 10, a 16 pt icon in the chosen colour, else Label; chosen: accent at 14% inside a 1.5 pt accent edge; the keyboard cursor is a 3 pt focus ring inside the cell |
| Colour swatch | 22 circle in a 32 target | the icon colour; the default is a 15% hairline circle with a Secondary slash; chosen: a 1.5 pt Label ring, 2 clear of the circle |
| Picture tile | 40 picture, four in a row, 8 apart | the picture over a 12 pt Secondary name, chosen like an icon cell; Choose is a `fill` square of radius 10 with a 16 plus |
| Name chip | text, 4 × 8 padding | radius 8, the toast's inverse colours but opaque, 12 pt medium; 4 above what it names, inside the panel |
| Visual Choice Tile | 52 picture | picture radius 6 inside 4 padding; chosen: 1.5 pt Label-at-72% frame of radius 10; 11 pt title below |
| Status pill | 28 high | radius 10, Label at 4.5%, 6 pt glowing status dot, 11 pt medium Label |
| Soft badge | 22 circle | accent at 14%, 11–12 pt accent glyph |
| Group header | 68 high, padding 12 × 16 | a 44 square of radius 12, accent at 14%, 24 accent glyph; 12 from it a `cta` title over a `bodySm` Secondary count; a hairline under it |
| Collapsible group | header 44 | badge or icon, 13 semibold title, Secondary count, chevron turning 180° |
| Footer strip | 36 high | under a hairline; secondary entries as underlined 11 pt text, never buttons |
| App chip | 28 high, capsule | `fill`, 18 App icon of radius 5, 12 pt title; chosen: accent at 14% with accent semibold text |
| Action feedback chip | 32 high, radius 12; 52 high, radius 14 with a reason line | the toast's inverse chip, text 12 in: status glyph or spinner, 13 pt title, optional 12 pt reason under it, one 24-high action of radius 8, 4 from the edge (6 on the two-line chip) |
| Search field | 28 high, capsule | `fill`, 14 pt magnifying glass in Secondary |
| Plugin card | 192 × 96 | radius 12 on `groupCard`, 28 pt icon, name, Slot locator with Slot and version, and Update, Allow or a Needs setup pill at the top right when there is something to do; a Preset set up as it was placed on the Menu needs none. A double-click opens its Plugin details |
| Marketplace row | min 60, 2 apart | radius 12, 12 in; 28 pt icon (initials until it has loaded), 13 semibold name over what the Plugin does, a `bodySm` Secondary line of up to two, and one button or state at the right: Install, Installing…, Waiting, Show in Library for one just installed, or Installed, which opens a menu with Show in Library and Remove. Under the pointer, `fill`. A click off its button opens its Plugin details |
| Sidebar foot card | 200 × 52 | glass, radius 14; 28 badge with Spinnet's mark and an 8 pt status dot; 13 semibold title over an 11 pt line; off: the title alone and a 28 high filled button at the right, 12 in |
| Spinnet's mark | 16–18 | the Status Item's drawing, `Resources/IconDesign/StatusItem.svg`, in one colour: the Menu page's sidebar icon and the sidebar foot card's badge. A drawing of the Menu itself (theme tiles, Slot locators) keeps the Menu's proportions |

## The Menu

The Menu is a translucent glass plate: the Hub on top as a cap, then a selected
key raised, then the other keys. The Hub is glass tinted with the Current App
icon's own background, its subject on top, and neutral glass where the icon has
no background to take; nothing else on the Menu takes an App's colour. The
accent tints single-colour glyphs only; full-colour icons show in full. Key
corners are 10 outside and 6 inside, 16 on the selected key, with a 3 pt gutter
between keys and around the Hub. Increase Contrast strokes keys and the Hub
with 1 pt at 40% Label.

A Menu Item's name takes up to two lines and breaks between words; only a name
that needs a third is cut short, with `…`. A Menu with so many Slots that a
second line would lie on the next Slot keeps every name to one line. The
Settings preview breaks names as the Menu does, and a selected Slot's icon and
name make room for Edit, so that all three lie on the Slot.

A name on the Alternate Ring follows the same rule within its own key, measured
where each line lies; icon and name move together when that lets it fit.

A Menu Item without an Alias, and an Alternate Action, that opens a file, folder,
website or App the user chose goes by the name of what it opens: as Finder shows
it, or the website's title, its domain until that is known. The Alias field shows
that name while it is empty.

## Plugin UI

A Plugin View's content uses the tokens, components and lanes above. This
section holds only what a Plugin adds; `PluginAPI/` says what it can ask for.

- **Controls are the Host's.** Fields, pop-ups, buttons, checkboxes, Lists,
  Grids and Host Activities look the same in every Plugin. A Plugin styles only
  its own text, symbols, pictures, bars, rows and columns.
- **The ten named colours** are for a Plugin's content: its text, symbols, bars
  and field accents. They never mark a Host control or report a state: a task
  that is done or failed uses the status colours, a cancelled one Tertiary.
- **A field's title** stands 4 above it, in 12 semibold Label. Its status is one
  line inside the field, which takes the accent's tint; the words say what the
  colour says.
- **A List's section header** is 11 semibold Secondary, written as the Plugin
  wrote it, like the header in a pop-up menu.
- **Focus in a List or Grid** shows as the selection, never as a ring around the
  whole. A chosen Grid cell has a 2 pt accent edge inside it.
- **A toggle** is a checkbox in a View and a switch in a sheet.
