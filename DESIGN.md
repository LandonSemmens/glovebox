# Glovebox design: "Mile Marker"

Source of truth: the approved design board "A · Mile Marker" (revised). This file records how it was built in code. Change the code and this file together.

## Mode
Operate: people finish a task (sort drives, check a number). Precision and restraint over spectacle. Motion explains a change; it never decorates a page load.

## Color (`Shared/GBPalette.swift`, `GB.*`)
| Token | Hex | Use |
|---|---|---|
| night | #101214 | behind sheets, map chips |
| asphalt | #17191C | screen background |
| mapLand | #1C2124 | empty map ground |
| card | #24282D | cards and list rows |
| raised | #2F343A | secondary buttons, tracks |
| line | #33383E | dividers, empty bars |
| green | #0F6B47 | Business fills (bars, tags, buttons) |
| greenInk | #3FD08A | money, live dot, tint |
| yellow | #F2C230 | Personal, warnings, To sort chip |
| paper | #F3F5F1 | primary text, route line, primary button |
| fog | #C9CED2 | secondary text |
| mute | #9BA3A9 | labels |
| dim | #7E868C | ticks, disabled |
| coral | #FF8A7A | destructive icons |

Business is always green, Personal always yellow, To sort always grey, and every kind also has an icon or word (never color alone). Dark only.

## Type (`Shared/GBType.swift`, fonts in `Shared/Fonts`, SIL OFL)
- **Overpass Black/ExtraBold** (`GBType.display`): headings and the big mileage figures.
- **Overpass Mono** (`GBType.figure`): miles, dollars, times, so columns line up.
- **Public Sans** (`GBType.text`): everything people read.
- Labels: Overpass ExtraBold, uppercase, tracking 1.6 (`Text.gbLabel`). Used for section labels only, never as an eyebrow above a title.
All sizes scale with Dynamic Type (`relativeTo`).

## Shape and space (`GBMetric`)
Gutter 16, card radius 20, control radius 14, row spacing 12. Cards are flat fills, no borders, no side stripes, no shadows inside the app (one soft shadow on the onboarding demo card).

## Maps
Muted dark Apple map, flat, no points of interest. Route: paper 4–4.5 pt over a near-black casing. Start = green ring, end = yellow dot, stops = numbered grey circles. Card maps are cached snapshots; detail and live maps are real `Map` views.

## Motion (`GBMotion`)
- tap: spring 0.26 / 0.82 (presses, small toggles)
- move: spring 0.42 / 0.88 (cards leaving, filters, selection pill)
- arrive: spring 0.6 / 0.86 (things appearing: live card, charts)
- draw: ease-out curve 0.9 s (route lines drawing in, once per launch)
- Numbers change with `.numericText`. Haptics on swipe threshold, sort, select.
- Reduce Motion: every animation becomes a 0.2 s fade or shows the end state.

## Components (`Glovebox/Design`)
SwipeToSort (right = Business, left = Personal, threshold ~32% of width, haptic when armed), DriveCard, KindTag, SplitBar (lane bar with mile ticks), PulseDot, StopsTimeline, SectionLabel, button styles (Primary paper, Secondary raised, Icon, PressableCard).

## Screens
To sort (home) · Drives · Drive detail + full map · Summaries · Settings (with per-purpose values) · Onboarding (7 animated steps) · Widgets (month S/M/L, to sort, week, year, last drive, two Lock Screen) · Live Activity and Dynamic Island.
