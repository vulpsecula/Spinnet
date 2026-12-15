---
version: alpha
name: Spinnet Host
description: >-
  Host windows (Settings, the Library, Host panels and sheets) and the Menu,
  in macOS Liquid Glass.
# Format: Google Labs' DESIGN.md (https://github.com/google-labs-code/design.md).
# HostStyle.swift implements these tokens and the Host design canvas draws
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
  pageTitle: { fontSize: 16px, fontWeight: 600, letterSpacing: -0.2px }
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

# Spinnet Host design

## Overview

How Host windows look (Settings, the Library, Host panels and sheets) and how
the Menu looks. The tokens above are the values; the sections below say where
they go. Draw boards and write AppKit views from this file; when a design
needs a rule it lacks, add the rule here first. Where this file is silent, the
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
- progress that is running.

**Status colours report state** as a dot (in a status pill or beside a word)
or as a stage glyph (a check, a warning sign); the words stay Label or
Secondary. Destructive titles (Clear History…, Remove…) use `refusedText`.

**Icons bring their own colour.** An App icon or a full-colour Plugin Icon is
shown as it is.

**The stage carries the colour.** Behind the Menu on the stage pages, and in
the Appearance tiles, sits the flowing wallpaper: many-coloured ribbons and
silky wisps in the manner of an Apple desktop picture, undimmed, so the Menu's
glass has light to bend. Everything else is neutral: form pages sit on
`windowBackground`, cards on `groupCard`.

## Typography

Hierarchy comes from weight, size and order together. `pageTitle` is the
largest text in a page's content area; only the app name on About and General
is larger, in `titleSm`. Values and states are 13 pt or smaller: a state goes
in a status pill, a number beside its label, in tabular digits.

Text is Label or Secondary. A secondary line under a row title carries data (a
count, a time, a size); Settings controls get a title and the control only.

## Layout

The Settings window is the native sidebar beside the page. The sidebar is
`window.sidebar` wide so the longest page name, Privacy & Permissions, fits on
one line at 13 pt (the spec's 180 is too narrow for it).

- **Form pages** (General, Privacy & Permissions, About) put the page title in
  a `window.header` band and centre a `window.column` column 20 below it. Each
  group is a **section label** (13 semibold, a count in Secondary beside it,
  the section's actions at the right of the same line) above a group card;
  groups sit 20 apart.
- **General** keeps its master switch centred above the groups: Spinnet's icon
  at 68 and its name in `titleSm`, then a 44 pt Inactive | Active control 264
  wide, radius 14, with thumbs of radius 10 inset 4 and labels in `cta`.
  Active tints its thumb with the accent at 14% and accent text; Inactive is
  the white thumb.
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
  - **The Library**, top down: an updates row while any Plugin has one (soft
    badge, count, Plugins, Update All) → search, the Plugin Tags pop-up (All
    Plugins, Updates, each tag in use), Check All for Updates, Library options
    → Plugin cards two to a row, On the Menu then Not on the Menu.
  - **The Marketplace**, top down: the repository pop-up, Refresh,
    Repositories → search, the filter pop-up (Not Installed, Installed, All)
    → Published Plugins as Plugin cards under a sort pop-up. A Plugin's
    details replace them under a Back | Forward capsule.
  - **Appearance**: the page title is the column's title, and Reset… sits
    beside Undo | Redo. The column holds Menu Theme as Visual Choice Tiles,
    then Menu, Menu Font and Settings Window as group cards.
- **Sidebar foot**: one glass card 10 in from the sidebar's edges, with two
  single lines that never truncate: the title, then the set triggers as glyphs
  or the reason something needs attention. A click opens the Open Menu panel,
  or turns Spinnet on when it is off.
- **Host panels** (a Plugin View, Clipboard History, a Task window): a 44 pt
  title bar with Close at the left and Pin at the right as 28 glass circles 14
  in, the title in `cta` centred, an optional 12 pt subtitle under it. Content
  sits 14 in, so a 440 Plugin View leaves 412 for its widest picture. A toast
  is an inverse chip near the foot.
- **Sheets** (Host Confirmation, the Configuration Sheet): 20 in, a
  `pageTitle` title, then two buttons 8 apart with Cancel on the left. The
  confirming button is filled: the accent, or `refused` when the action cannot
  be undone.

## Elevation & Depth

**Glass** is for the sidebar, buttons, the Menu, floating panels such as Open
Menu, and the stage's chips and controls. Stage controls are clear glass, so
the wallpaper shows through them; the rest is regular glass. Glass never sits
on glass, except a glass button such as the sidebar foot card; a card inside a
glass panel is solid white.

**Cards** hold reading content in one layer, never a border inside a border.

Reduce Transparency turns glass opaque; Increase Contrast adds a 0.5 pt stroke
at 30% Label.

## Shapes

Corners are concentric: an inner radius is the outer radius less the inset
(panel 22, 8 in → card 14, 6 in → well 8; stage 22, 8 in → stage control 14).

## Motion

Springs start from the value on screen, so a motion can be interrupted and
redirected. HostMotion has four: `raise`, 0.30 s at damping 0.80, for a key
rising under the pointer; `settle`, 0.22 s at 1.0, for a press or a running
Action settling; `openClose`, 0.34 s at 1.0, for the Menu or a panel
appearing and leaving by the same path; `layout`, 0.36 s at 1.0, for a layout
change inside a window. A collapsible group opens on `disclosure`. The stage's
wallpaper drifts back and forth over 38–52 s. Under Reduce Motion every spring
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
| Pop-up menu | items 24 high | radius 12 panel, 5 padding; a check column, the title, a Secondary count at the right; separators inset 8; the chosen item names the pop-up |
| Pane title | `pageTitle`, 18 apart | a tab list of plain titles: the chosen pane in Label, the others in Secondary |
| Stage control | 28 high | clear glass, radius 14 (an icon button is a 28 circle); text takes the spec's light-glass shadow, white at 45%, 2 radius, 0.5 down |
| Two-button capsule | 28 high | glass capsule of two 34-wide buttons with a 0.5 pt divider: Back and Forward in Plugin details, Undo and Redo on the stage; a button dims when it has nothing to do |
| Switch | 52 × 24 | accent when on, `fill` when off |
| Segmented control | 28 high | `fill` track radius 12, white thumb radius 10, 2 inset |
| Visual Choice Tile | 52 picture | picture radius 7 inside 3 padding; chosen: 1.5 pt Label-at-72% frame of radius 10; 11 pt title below |
| Status pill | 28 high | radius 10, Label at 4.5%, 6 pt glowing status dot, 11 pt medium Label |
| Soft badge | 22 circle | accent at 14%, 11–12 pt accent glyph |
| Collapsible group | header 44 | badge or icon, 13 semibold title, Secondary count, chevron turning 180° |
| Footer strip | 34 high | under a hairline; secondary entries as underlined 11.5 pt text, never buttons |
| Search field | 28 high, capsule | `fill`, 14 pt magnifying glass in Secondary |
| Plugin card | 192 × 96 | radius 12 on `groupCard`, 28 pt icon, name, Slot locator with Slot and version; in the Marketplace, initials (the icon once installed), the name, the version and identifier, and one state at the top right. A click off its button opens its details; while they are open, the card has a 2 pt accent ring |
| Sidebar foot card | 200 × 52 | glass, radius 14; 28 badge with Spinnet's mark and an 8 pt status dot; 13 semibold title over an 11 pt line |
| Spinnet's mark | 16–18 | the Status Item's drawing, `Resources/IconDesign/StatusItem.svg`, in one colour: the Menu page's sidebar icon and the sidebar foot card's badge. A drawing of the Menu itself (theme tiles, Slot locators) keeps the Menu's proportions |

## The Menu

The Menu is a translucent glass plate: the Hub on top as a cap with no colour
of its own, then a selected key raised, then the other keys. The accent tints
single-colour glyphs only; full-colour logos rest at 75%. Key corners are 10
outside and 6 inside, 16 on the selected key, with a 3 pt gutter between keys
and around the Hub. Increase Contrast strokes keys and the Hub with 1 pt at
40% Label.
