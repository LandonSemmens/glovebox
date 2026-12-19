---
name: Glovebox
description: A mileage log that runs on its own, in the "Mile Marker" look.
colors:
  night: "#101214"
  asphalt: "#17191C"
  map-land: "#1C2124"
  card: "#24282D"
  raised: "#2F343A"
  line: "#33383E"
  business-green: "#0F6B47"
  green-ink: "#3FD08A"
  personal-yellow: "#F2C230"
  paper: "#F3F5F1"
  fog: "#C9CED2"
  mute: "#9BA3A9"
  dim: "#7E868C"
  coral: "#FF8A7A"
typography:
  hero-figure:
    fontFamily: "Overpass Black"
    fontSize: "56pt"
    fontWeight: 900
    lineHeight: 1
  display:
    fontFamily: "Overpass Black"
    fontSize: "34pt"
    fontWeight: 900
  title:
    fontFamily: "Overpass ExtraBold"
    fontSize: "17pt"
    fontWeight: 800
  figure:
    fontFamily: "Overpass Mono Bold"
    fontSize: "14pt"
    fontWeight: 700
  body:
    fontFamily: "Public Sans"
    fontSize: "17pt"
    fontWeight: 400
  label:
    fontFamily: "Overpass ExtraBold"
    fontSize: "12pt"
    fontWeight: 800
    letterSpacing: "1.6pt"
rounded:
  control: "14pt"
  card: "20pt"
spacing:
  row: "12pt"
  gutter: "16pt"
components:
  button-primary:
    backgroundColor: "{colors.paper}"
    textColor: "{colors.asphalt}"
    typography: "{typography.body}"
    rounded: "{rounded.control}"
    height: "50pt"
  button-secondary:
    backgroundColor: "{colors.raised}"
    textColor: "{colors.paper}"
    rounded: "{rounded.control}"
    height: "50pt"
  card:
    backgroundColor: "{colors.card}"
    rounded: "{rounded.card}"
  tag-business:
    backgroundColor: "{colors.business-green}"
    textColor: "{colors.paper}"
  tag-personal:
    backgroundColor: "{colors.personal-yellow}"
    textColor: "{colors.asphalt}"
  tag-to-sort:
    backgroundColor: "{colors.raised}"
    textColor: "{colors.fog}"
---

# Design System: Glovebox

Source of truth: the approved design board "A · Mile Marker" (revised). This file records how it was built in code (`Shared/GBPalette.swift`, `Shared/GBType.swift`, `Glovebox/Design`). Change the code and this file together.

## Overview

**Creative North Star: "Mile Marker"**

The app reads like the dashboard of a well-kept work truck at night: dark asphalt ground, one bright line for the road you drove, and numbers set in a mono face so they line up like an odometer. It is an Operate surface. People open it to finish a task (sort today's drives, check a number), so precision and restraint beat spectacle. Motion explains a change, such as a card leaving or a route drawing in, and never decorates a page load.

Rejected on purpose: road-sign styling (the owner called it tacky), gradients, glows, glass panels, and anything that looks like a template.

**Key Characteristics:**
- Dark only, on asphalt, with flat card fills.
- Business is green, Personal is yellow, To sort is grey, always with an icon or word too.
- Miles, dollars and times in Overpass Mono; headings in Overpass Black; reading text in Public Sans.
- Real Apple Maps routes on cards and in detail, never drawn stand-ins.

## Colors

A near-black ground with two meaning colors and a ladder of greys for text.

### Primary
- **Business Green** (#0F6B47): Business fills: bars, tags, the selected Business pill.
- **Green Ink** (#3FD08A): money, the live dot, links and the app tint; also the widget Business button.

### Secondary
- **Personal Yellow** (#F2C230): Personal fills, warnings, the To sort chip and the "Sort day" menu.

### Neutral
- **Night** (#101214): behind sheets and map chips.
- **Asphalt** (#17191C): every screen background.
- **Map Land** (#1C2124): empty map ground.
- **Card** (#24282D): cards and list rows.
- **Raised** (#2F343A): secondary buttons, tracks, To sort tags.
- **Line** (#33383E): dividers and empty bars.
- **Paper** (#F3F5F1): primary text, the route line, the primary button.
- **Fog** (#C9CED2): secondary text.
- **Mute** (#9BA3A9): labels.
- **Dim** (#7E868C): chart ticks, disabled.
- **Coral** (#FF8A7A): destructive icons only.

**The Two Meanings Rule.** Green means Business and yellow means Personal, everywhere: tags, bars, widgets, notifications. Neither color is used for decoration.

**The Never Color Alone Rule.** Every kind also shows a briefcase, house or word.

## Typography

**Display Font:** Overpass (Black, ExtraBold), for headings and the big mileage figures.
**Body Font:** Public Sans, for everything people read.
**Label-Mono Font:** Overpass Mono (Bold, Medium), for miles, dollars and times, so columns line up.

All three are bundled (SIL OFL, `Shared/Fonts`) and every size scales with Dynamic Type (`relativeTo`).

### Hierarchy
- **Hero figure** (Overpass Black, 52–56pt): the month's miles on To sort and the year on Summaries. One per screen.
- **Display** (Overpass Black, 34pt large title, 30pt onboarding titles): screen titles.
- **Title** (Overpass ExtraBold, 16–17pt): inline navigation titles and card headings.
- **Figure** (Overpass Mono, 10–24pt, mostly 12–14pt): every number.
- **Body** (Public Sans, iOS text-style sizes: 17pt body, 15pt subheadline, 12pt caption): reading text and controls.
- **Label** (Overpass ExtraBold, 10–12pt, uppercase, 1.6pt tracking, `Text.gbLabel`): section and field labels only.

**The No Eyebrow Rule.** A label names a section; it never sits above a title as an eyebrow.

## Layout

Single column on iPhone. Screen gutter 16pt, 12pt between rows and cards. Lists are lazy stacks of cards; day groups have pinned headers in Drives. Bottom content clears the floating tab bar, which shrinks on scroll.

## Elevation & Depth

Flat with tonal layering: night under asphalt under card under raised. No shadows inside the app, except one soft shadow under the onboarding demo card.

## Shapes

Cards 20pt corners; buttons and controls 14pt; tags and chips are capsules. No borders on cards, no side stripes. A selected card gets a 2pt Green Ink outline.

## Components

- **SwipeToSort:** drag right for Business, left for Personal; arms at about 32% of the width with a haptic, then the card flies off.
- **DriveCard:** map snapshot on top, then day, miles, value and the start/end timeline; an optional suggestion strip with Confirm sits inside the same card.
- **Buttons:** Primary is paper with asphalt text, 50pt tall; Secondary is raised with paper text; Icon is a 44pt square. All press to 97% scale with the tap spring.
- **KindTag:** capsule with icon and word, green / yellow / raised.
- **DayHeader:** "TODAY · 3", the day's miles and value, and a yellow "Sort day" menu when drives are waiting.
- **Sorted for you:** a card listing drives the rules sorted, each with why and a "Not right" button, cleared by "Looks right".
- **SplitBar, PulseDot, StopsTimeline, SectionLabel** as on the board.
- **Maps:** muted dark Apple map without points of interest. Route is a 4–4.5pt paper line over a near-black casing; start is a green ring, end a yellow dot, stops are numbered grey circles. Card maps are cached snapshots; detail and live maps are real `Map` views framed to the whole route.

### Motion (`GBMotion`)
- tap: spring 0.26 / 0.82 (presses, small toggles)
- move: spring 0.42 / 0.88 (cards leaving, filters, the selection pill)
- arrive: spring 0.6 / 0.86 (things appearing: live card, charts)
- draw: ease-out 0.9s (route lines drawing in, once)
- Numbers change with `.numericText`; haptics on swipe threshold, sort and select.
- With Reduce Motion, every animation becomes a 0.2s fade or shows its end state.

## Do's and Don'ts

### Do:
- **Do** put every number in Overpass Mono.
- **Do** keep Business green (#0F6B47 fills, #3FD08A ink) and Personal yellow (#F2C230) in every surface, widgets included.
- **Do** give every animation a Reduce Motion end state.
- **Do** say why when the app decides something ("Frequent route", "Named place: Office").

### Don't:
- **Don't** use road-sign shapes, gradients, glows, glass or side stripes.
- **Don't** put a label above a heading as an eyebrow.
- **Don't** use emoji or exclamation marks in copy.
- **Don't** add shadows to cards inside the app.
- **Don't** change the Dynamic Island layout without the owner's say-so.
