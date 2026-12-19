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

<!-- impeccable:design-map -->
Name: Glovebox
Colors: primary: business-green #0F6B47; secondary: personal-yellow #F2C230; neutral: night #101214; primary: green-ink #3FD08A; neutral: asphalt #17191C; neutral: map-land #1C2124 (+8 more in the sidecar)
Fonts: Overpass Black (hero-figure, display); Overpass ExtraBold (title, label); Overpass Mono Bold (figure); Public Sans (body)
Type sizes: hero-figure 56pt, display 34pt, title 17pt, figure 14pt, body 17pt, label 12pt
Spacing: row 12pt, gutter 16pt
Radius: control 14pt, card 20pt
North Star: "Mile Marker"
Rules:
- The Two Meanings Rule. Green means Business and yellow means Personal, everywhere: tags, bars, widgets, notifications.
- The Never Color Alone Rule. Every kind also shows a briefcase, house or word.
- The No Eyebrow Rule. A label names a section; it never sits above a title as an eyebrow.
Don't:
- Don't use road-sign shapes, gradients, glows, glass or side stripes.
- Don't put a label above a heading as an eyebrow.
- Don't use emoji or exclamation marks in copy.
- Don't add shadows to cards inside the app.
- Don't change the Dynamic Island layout without the owner's say-so.
Do:
- Do put every number in Overpass Mono.
- Do keep Business green (#0F6B47 fills, #3FD08A ink) and Personal yellow (#F2C230) in every surface, widgets included.
- Do give every animation a Reduce Motion end state.
- Do say why when the app decides something ("Frequent route", "Named place: Office").
Components (14): SwipeToSort, DriveCard, Buttons, KindTag, DayHeader, Sorted for you, Maps, Motion (`GBMotion`), Primary Button, Secondary Button, Business Tag, Personal Tag, Drive Card, Sort Day Menu
Map: Shared/GBPalette.swift
Map: Shared/GBType.swift
Map: Glovebox/Design
Map: Shared/Fonts
Full: .impeccable/design-full.md (read a section when you need its detail)
