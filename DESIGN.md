---
# Spinnet Host design tokens. HostStyle.swift implements them and the Host
# design canvas draws them; a difference between the three is a bug in one.
# Values follow the Liquid Glass Design Spec
# (https://github.com/Duoasa/Liquid-Glass-Design-Spec) where it has one.
# Hex values are how drawings render the named macOS colours in Light / Dark.
color:
  accent: controlAccentColor        # drawn as Blue: #0A6CF0 / #3C8CFF
  label: labelColor                 # #1D1D1F / #F5F5F7
  secondaryLabel: secondaryLabelColor  # #6E6E73 / #A1A1A6
  tertiaryLabel: tertiaryLabelColor # glyphs, placeholders and disabled text only
  separator: label at 8%            # hairlines, card edges
  fill: label at 5%                 # segment tracks, search fields, chips at rest
  groupCard: label at 3.5% / white at 5%   # HostStyle.Settings.cardFill
  windowBackground: windowBackgroundColor  # #FFFFFF / #1E1E20
  status:                           # dots; text stays Label
    done: systemGreen
    needsAttention: systemOrange
    failed: systemRed               # destructive titles use refusedText #9B1C28 / #FF8A93
    ongoing: accent
type:                               # SF Pro; numbers use monospaced digits
  micro: 10 semibold
  caption: 11 medium
  bodySm: 12 regular
  body: 13 medium / semibold
  cta: 14 semibold
  pageTitle: 16 semibold, tracking -0.2
  titleSm: 20 semibold              # the About page's app name only
radius: { xs: 8, sm: 10, md: 12, lg: 14, xl: 16, x2l: 22, x3l: 24 }  # x2l: stage, panels, sheets; x3l: Settings window
controlHeight: [20, 28, 36, 44]
space: [4, 8, 10, 12, 16, 20, 24, 32]
settingsWindow: { sidebar: 220, header: 52, column: 560, sideColumn: 392, stageInset: 10 }
motion:
  disclosure: cubic-bezier(0.22, 1, 0.36, 1) 0.24s
  stage: 38–52 s drift, alternate; still under Reduce Motion
---

# Spinnet Host design

How Host windows look: Settings, the Library, Host panels and sheets. The Menu
has its own materials, geometry and motion (last section). Draw new boards and
write new AppKit views from this file; when a design needs something it does
not cover, add the rule here first. Where this file is silent, the Liquid
Glass Design Spec decides.

## Colour

Spinnet has **one accent**, the macOS accent colour, and Spinnet has no accent
setting of its own. The accent marks exactly these things:

- the current selection: the sidebar row, a selected chip, a switch that is on,
  a chosen card's ring;
- the one primary action of a view, as a filled button;
- links, the sidebar's page icons, soft badges, and Plugin Icons drawn as
  single-colour symbols;
- progress that is running.

**Status colours report state** as a dot (in a status pill or beside a word)
or as a stage glyph (a check, a warning sign); the words stay Label or
Secondary. Destructive titles (Clear History…, Remove…) use the refused text
colour.

**Icons bring their own colour.** An App icon or a full-colour Plugin Icon is
shown as it is.

**The stage carries the colour.** Behind the Menu on the Menu and Appearance
pages, and in the Appearance tiles, sits the flowing wallpaper: many-coloured
ribbons and silky wisps in the manner of an Apple desktop picture, undimmed, so
the Menu's glass has light to bend. It drifts slowly and holds still under
Reduce Motion. Everything else is neutral: form pages sit on the window
background, cards on the group-card fill.

## Type and hierarchy

Hierarchy comes from weight, size and order together, on the type scale above.
The 16 pt page title is the largest text in a page's content area; the one
exception is the About page's 20 pt app name. Values and states are 13 pt or
smaller: a state goes in a status pill, a number beside its label.

Text is Label or Secondary. A secondary line under a row title carries data (a
count, a time, a size), never an explanation of what the control does; Settings
controls get a title and the control only.

## Layout

- **Settings window**: native sidebar 220 wide, so the longest page name
  (Privacy & Permissions) fits on one line at 13 pt (the spec's 180 is too
  narrow for it). A 52 pt header holds the page title, the only text at 16 pt;
  a page's view switch sits in the header as a segmented control, never as a
  second title.
- **Form pages** centre a 560 column, 20 below the header. Each group is a
  **section label** (13 semibold, a count in Secondary beside it, the section's
  actions at the right of the same line) above a **group card**; groups sit 20
  apart.
- **Stage pages** (Menu, Appearance): the stage sits 10 in from the detail
  edges with radius 22 and holds the preview only. Its controls live in a 392
  column on the window, 20 from the right edge and 16 from the stage: the
  Library or Marketplace on the Menu page, the appearance controls on
  Appearance. On the Menu page, a Library | Marketplace segmented control
  (book and storefront glyphs) spans the column's width in the header,
  centred in its 52 pt. The Library's "Discover More Plugins" is an
  underlined text link, not a row. A Marketplace row opens its Plugin's
  details in the same column, with a back and forward capsule at its top.
- **General**: the master switch keeps its centred place above the groups:
  Spinnet's icon at 68, its name at 20 semibold (the About header's sizes),
  then a 44 pt Inactive | Active control 264 wide, radius 14 with thumbs of
  radius 10 inset 4, labels at 14 semibold. Active tints its thumb in the
  accent at 14% with accent text; Inactive is the white thumb.
- **Sidebar foot**: one glass card 10 in from the sidebar's edges, two single
  lines that never truncate: the title, then the set triggers as glyphs or the
  reason something needs attention. A click opens the Open Menu panel, or turns
  Spinnet on when it is off.
- **Host panels** (a Plugin View, Clipboard History, a Task window): radius
  22 and a 44 title bar: Close at the left and Pin at the right as 28 glass
  circles 14 in, the title 14 semibold centred, an optional 12 pt subtitle
  under it. Content sits 14 in from the edges, so a 440 Plugin View leaves
  412 for its widest picture. A toast is an inverse chip near the foot.
- **Sheets** (Host Confirmation, the Configuration Sheet): radius 22, 20 in,
  a 16 semibold title, then two buttons side by side 8 apart with Cancel on
  the left. The confirming button is filled: the accent, or refused red when
  the action cannot be undone.
- **Corners are concentric**: an inner radius is the outer radius less the
  inset (panel 22, 8 in → card 14, 6 in → well 8).

## Surfaces

Glass is for the sidebar, buttons, the Menu, the stage's chips and palettes,
and floating panels such as Open Menu. Reading content sits in single-layer
cards: one 0.5 pt hairline edge, rows separated by hairlines inset 10, never a
border inside a border. Glass never sits on glass, except a glass button such
as the sidebar foot card; a card inside a glass panel is solid white. Reduce Transparency turns glass opaque; Increase Contrast adds
a 0.5 pt stroke at 30% Label.

## Components

| Component | Size | Shape and colour |
| --- | --- | --- |
| Group card | rows of 44 | radius 12, group-card fill, 0.5 pt separator edge, hairlines inset 10 |
| Row | min 44, padding 8 × 16 | optional 22 soft badge or 22–32 icon, 13 pt title, optional 12 pt data line, trailing control (a status pill may precede it) |
| Button | 28 high, 12 side padding | radius 10, glass; the primary one is an accent fill with white text; adjacent buttons share one glass container, 8 apart |
| Icon button | 28 circle | glass, Label glyph |
| Pop-up | 28 high | radius 10, glass, up-down chevron |
| Switch | 52 × 24 | accent when on, fill when off |
| Segmented control | 28 high | fill track radius 12, white thumb radius 10, 2 inset |
| Visual Choice Tile | 52 picture | picture radius 7 inside 3 padding; chosen: 1.5 pt Label-at-72% frame of radius 10; 11 pt title below |
| Status pill | 28 high | radius 10, label at 4.5%, 6 pt glowing status dot, 11 pt medium Label |
| Soft badge | 22 circle | accent at 14%, 11–12 pt accent glyph |
| Collapsible group | header 44 | badge or icon, 13 semibold title, Secondary count, chevron turning 180° (disclosure motion) |
| Footer strip | 34 high | under a hairline; secondary entries as underlined 11.5 pt text, never buttons |
| Chip (filter) | 28 high, capsule | fill at rest; selected is accent at 12% with accent text |
| Search field | 28 high, capsule | fill, 14 pt magnifying glass in Secondary |
| Plugin card | 192 × 96 | group card, radius 12, 28 pt icon, name, Slot locator with Slot and version |
| Sidebar foot card | 200 × 52 | glass, radius 14; 28 badge with Spinnet's mark and an 8 pt status dot; 13 semibold title over an 11 pt line |
| Spinnet's mark | 16–18 | the Status Item's own drawing, `Resources/IconDesign/StatusItem.svg`, in one colour; used for the Menu page in the sidebar and the sidebar foot card. A drawing of the Menu itself (theme tiles, Slot locators) follows the Menu's proportions instead |
| Row that opens details | a row | trailing 12 pt chevron in Tertiary after the row's control; a click off the control opens the details |
| Back and forward capsule | 28 high | glass capsule of two 34-wide chevron buttons with a 0.5 pt divider; forward dims when there is nowhere to go |

## Copy

Use `GLOSSARY.md` terms. Button titles use title case ("Check Now"); row
titles keep the strings `Localizable.xcstrings` already has. A value with a
unit keeps both ("128 entries", "23 days left").

## The Menu

The Menu is a translucent glass plate: the Hub on top as a cap with no colour
of its own, then a selected key raised, then the other keys. The accent tints
single-colour glyphs only; full-colour logos rest at 75%. Key corners are 10
outside and 6 inside, 16 on the selected key, with a 3 pt gutter between keys
and around the Hub. Motion uses springs that start from the value on screen:
raise 0.30 s with damping 0.80, settle 0.22 s with damping 1.0, open and close
0.34 s with damping 1.0. Reduce Motion replaces them with a 120 ms cross-fade.
Increase Contrast strokes keys and the Hub with 1 pt at 40% Label.
