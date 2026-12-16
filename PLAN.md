# Glovebox: build plan

Personal iPhone mileage tracker modeled on MileIQ. One user (Landon), sideloaded with SideStore, built from a Windows PC with no Mac. No accounts, no pricing, no ads; all data stays on the phone.

Research behind this plan: `reports/MileIQ features and complaints.md` and `research_notes/MileIQ features and complaints/`.
Design directions: https://claude.ai/artifact/K3vKqNQWLu5b545Di6PRVV (A Mile Marker, B Glovebox, C Odo).

**Chosen (2026-12-15): name "Glovebox", look A revised (the board titled Mile Marker).** Dark asphalt (#17191C) with card grey (#24282D), green (#0F6B47) = business, lane yellow (#F2C230) = personal, white (#F3F5F1). Overpass / Overpass Mono / Public Sans. No road-sign styling (Landon found the signs tacky). Every drive card and the live drive card show a real Apple Maps route (MapKit snapshot for cards, live MapKit view while driving), never a drawn line.

## What we copy from MileIQ

- Automatic drive detection in the background, no start/stop needed.
- Swipe right for Business, left for Personal; full purpose list (Business, Between Offices, Customer Visit, Meeting, Errand/Supplies, Meal/Entertain, Temporary Site, Airport/Travel, Personal, Commute, Medical, Charity, Moving) plus custom purposes.
- Drive card: date, start/end place and time, route map, miles, value, vehicle, notes, parking, tolls.
- Tabs: To sort (unclassified), All drives (filter chips All/Business/Personal/Unclassified), Summaries (month/year), Settings.
- Add a drive by hand. Trash that keeps deleted drives 30 days.
- Work hours, frequent drives (with automatic suggestions), named locations, vehicles with odometer, IRS rates, metric toggle, appearance setting.
- Month and year-to-date reports.

## Improvements over MileIQ (ranked)

1. **Catches the whole drive.** Backfill the first stretch from the last parking spot (MileIQ waits about half a mile), log short drives, and show a "tracking is off" warning when iOS permission changes or the app was swiped away. This fixes the most common complaint: tracking that stops silently.
2. **Reports saved where you choose.** PDF and CSV export into any folder in the Files app (iCloud Drive or On My iPhone). Pick the folder once; each month's report can save there on the 1st. Custom date ranges. Rates are applied by date (2026: 72.5¢ Jan–Jun, 76¢ from Jul 1).
3. **Dynamic Island and Lock Screen live drive, with an off switch.** Shows miles and value while driving; press-and-hold gives End drive and Mark business. A setting turns it off while tracking keeps running.
4. **Widgets, which MileIQ doesn't have.** Home Screen (small and medium), Lock Screen, and a Control Center button to start or end a drive. On iOS 26 these widgets and the live drive also show on the CarPlay screen.
5. **Starts when you get in your car.** A Shortcuts automation ("When CarPlay connects" or "When Bluetooth connects to my car") runs the app's Start drive action, so a drive starts right away and rides in other people's cars don't get logged.
6. **Real editing.** Split a drive at a stop, join drives, undo the last swipe, mark a round trip, and drag a wrong start or end point on the map.
7. **Clients and calendar.** Attach a client from Contacts to a drive. If a drive ends near a calendar appointment's address, mark it Business with that client's name; per-client mileage in reports.
8. **Expenses with receipts.** Parking, tolls and gas with a receipt photo on the drive; odometer photo at the start of the year.
9. **Backup and sideload care.** Back up to and restore from a file in Files (iCloud sync isn't available when sideloaded). A reminder before SideStore's 7-day signature runs out.
10. **Sorting suggestions you confirm.** Work hours, frequent routes, named places and calendar matches pre-fill the purpose, labeled with why ("Frequent route", "Calendar: Smith"). One tap confirms.

## Technical decisions

- **Stack:** Swift, SwiftUI, SwiftData, MapKit, Core Location, Core Motion, ActivityKit, WidgetKit, App Intents, PDFKit. Minimum iOS 26.
- **Project from text files:** XcodeGen `project.yml`, so the Xcode project is generated in CI and never edited by hand on a Mac.
- **Builds without a Mac:** a GitHub Actions workflow on the `macos-26` runner (Xcode 26.6) builds the app, ad-hoc signs the widget extension and then the app with their entitlements (`codesign -f -s - --entitlements …`), zips `Payload/` into an `.ipa`, and uploads it as a build artifact. Download it on the phone and open it in SideStore. A private repo gets about 190 free macOS minutes a month; a public repo is unlimited (drive data is never in the repo).
- **SideStore limits that shape the code:**
  - Free Apple ID: 3 active apps, 10 App IDs per 7 days, re-sign every 7 days. This app plus one extension uses 2 App IDs, so widgets, Control Center control and Live Activity all live in ONE extension.
  - SideStore appends the team ID to the bundle ID and to `group.…`, so the App Group ID is read at runtime, not hard-coded.
  - Not available: push notifications, iCloud/CloudKit, Siri entitlement, a full CarPlay app (needs an Apple-granted entitlement). Background location, Core Motion, local notifications and local Live Activities should work; Phase 0 proves it on the phone.
- **Drive detection:** significant-location-change monitoring plus a geofence around the last parking spot wake the app; a short GPS session plus Core Motion "automotive" confirms a drive; GPS stays on until stopped for a few minutes or walking is detected; the first stretch is filled from the last parking spot. Requires "Always" location with Precise on.
- **Live Activity:** started by the Start drive App Intent (Shortcuts automation on CarPlay/Bluetooth connect, widget button, Control Center) or when the app is open; a drive detected purely in the background can't start one without push, so it posts a local "drive detected" notification instead. Updated by the app as location comes in, ended when the drive ends. 8-hour active limit. Skipped entirely when the off switch is off (that also hides the Lock Screen live card; the Lock Screen widget covers it).
- **Testing:** no Simulator on Windows, so the app gets a debug screen and an exportable log; each phase ends with a real-drive test on the phone. Pure logic (distance math, drive splitting, rates by date, report rows) gets unit tests that run in CI.

## Phases

Each phase starts with a short GitHub search for maintained open-source code to reuse (Landon: "if there is anything on github that you can use. use it"). Only permissive licenses (MIT, Apache-2.0, BSD), license notice kept, credited in the README. Phase 2 in particular should look for existing iOS trip and visit detection code before writing its own.

Each phase runs in its own session on the cheapest model that can do it well (Landon's rule: don't waste usage). Opus only where the logic is hard to get right on a device we can't debug from Windows.

| Phase | Model | What gets built | Done when |
|---|---|---|---|
| 0. Pipeline | Sonnet | GitHub repo, XcodeGen project, CI workflow that outputs an `.ipa`; empty app with one widget sharing data through the App Group | It installs from SideStore and the widget shows a number the app wrote |
| 1. Drives by hand | Sonnet | SwiftData models (drive, vehicle, purpose, place, route, client, expense), Add a drive, All drives with filter chips, swipe to sort, trash, sample-data loader | Manual drives can be added, sorted and deleted on the phone |
| 2. Automatic tracking | Opus | Background detection, drive end, first-stretch backfill, short drives, tracking-health warning, debug log | A week of real driving is captured with miles within a few percent of the car's odometer |
| 3. Live drive | Sonnet | Live Activity and Dynamic Island, off switch, Start/End drive and Mark business App Intents, Shortcuts automation guide, "drive logged" notification | Island shows the live drive; turning it off hides it; CarPlay connect starts a drive |
| 4. Widgets | Sonnet | Home small and medium, Lock Screen, Control Center control | Widgets update after each drive and open the To sort list |
| 5. Reports and summaries | Sonnet | PDF and CSV, save to a chosen Files folder, remembered folder, monthly auto-save, custom ranges, Summaries tab with charts | A December report lands in the folder he picked |
| 6. Auto-sorting | Sonnet | Work hours, frequent drives and suggestions, named places, calendar match, clients | Repeat drives arrive pre-sorted with a reason |
| 7. Editing and expenses | Opus | Split, join, undo, round trip, map edit, parking/tolls/gas with receipts, vehicles and odometer | A multi-stop day can be fixed without leaving the app |
| 8. Polish | Sonnet | Onboarding that explains permissions, backup and restore, SideStore refresh reminder, accessibility pass, final icon | Ready for daily use |

**Phase 6 status (2026-12-16):** built: Settings > Work hours, places, calendar, clients (`Glovebox/Sorting/`; rules are pure logic in `GloveboxCore/Sorting.swift`, unit tested in CI). Each new drive in To sort gets a suggestion that leaves it Unsorted (so the To sort count, tab badge and widgets stay right) and shows a Confirm button labeled with why: "Work hours" (drive starts inside the set days and hours; optional Personal outside them), "Frequent route" (same start and end within 250 m, either direction, from drives he sorted himself; 2 repeats = suggest, 3 = sure; split history lowers it), "Place: Office" (named place with a radius and an optional default Business/Personal, purpose and client), "Calendar: Smith" (EventKit full-access read, event address geocoded, drive ends within 400 m from 90 min before the event to its end, or leaves from it up to an hour after; a client name in the title makes it a sure match). Highest confidence wins, ties go place > calendar > route > work hours; a strong rule that disagrees marks a conflict and blocks auto-sort. Setting "Sort the sure ones for me" (off by default) sorts drives at 0.8 confidence or more without a tap and writes "Auto: reason" on the row; rule-sorted drives are never used as history. Confirm: button on the row, left swipe, "Confirm all" in To sort, or in the drive. Named places: add by search (MapKit), from a recent drive's end, or "Name where this drive ended" in a drive; drive ends inside a place show its name. Clients: attach from Contacts (Apple's picker, no Contacts permission) or from the list; Settings > Clients shows miles this year. Reports: CSV and PDF get a "By client" block (drives, miles, value) when any drive has a client. Phone test pending (Landon's): set work hours, name Office/Home, turn on calendar and give the permission, attach a client from Contacts, drive a route a few times and sort it, watch the next one arrive with Confirm, make a December report with clients.

**Phase 5 status (2026-12-16):** built: Reports screen (Summaries tab toolbar, or Settings > Reports): pick This month / Last month / This year / Last year / custom dates, Business drives only or All drives, Make report gives a PDF preview (IRS-style log: date, from, to, business purpose, miles, rate, value, repeating header, totals, per-month subtotals, unsorted-drives note) plus a CSV (RFC 4180, BOM, formula-safe text), with Save to folder and Share PDF / Share CSV. Folder: Files folder picker, kept as a bookmark in UserDefaults (no entitlement, works on a free Apple ID), saved as `Glovebox mileage 2026-12.pdf/.csv` (same name replaces). Monthly auto-save: Toggle in Reports; after a month ends the app writes that month on the next open, and asks iOS for a background refresh early on the 1st (iOS may skip it); the newest saved month is remembered so a month is never written twice, up to 3 missed months are caught up; first turn-on writes last month. Summaries tab (Swift Charts): this month / this year totals, miles by week or month stacked business/personal/unsorted, business value bars, donut, miles by purpose. Rates now live in `GloveboxCore` (2022 to 2026 table, by drive date; before this only 2026 was right). Money in reports is whole cents, miles rounded to 0.1 per drive so printed columns add up. Rows, totals, CSV, rates, range math, auto-save schedule and summary buckets unit tested in CI. Phone test pending (Landon's): pick a folder in Files, make a December report, open the PDF and CSV from Files, share sheet, turn on auto-save and check "Save last month now"; whether iOS ever runs the 1st-of-month refresh on its own is unknown until a month passes.

**Phase 4 status (2026-12-16):** built: Home Screen widget (small: miles and business value this month plus a "to sort" pill; medium: adds last drive), Lock Screen widget (circular: drives to sort, rectangular: miles, value and to-sort count, inline), and Control Center controls Start drive and End drive (the Phase 3 App Intents; also placeable on the Lock Screen or Action button). The app writes a small JSON snapshot (month totals for the last 14 months, to-sort count, last drive) into the App Group after every drive is saved, named, edited, sorted, trashed, restored or deleted, and when the app opens, then calls `WidgetCenter.reloadAllTimelines()`; the widgets only read it. Tapping any widget opens `glovebox://tosort` (To sort tab). Snapshot math unit tested in CI. The Phase 0 counter widget is gone. Phone test pending: add each widget, finish or sort a drive and watch the numbers change, tap a widget, add and use the controls.

**Phase 3 status (2026-12-16):** built: Live Activity and Dynamic Island (`GloveboxWidgets/DriveLiveActivity.swift`, attributes in `Shared/`) showing miles, value and a timer with Mark business and End drive buttons; Settings off switch (removes the card, tracking keeps running); Start drive, End drive and Mark business App Intents (also App Shortcuts); in-app Shortcuts guide (Settings > Live drive > Start drives from your car); local "drive logged" and "drive detected" notifications (own switch); a marked drive is saved already sorted as Business. Update throttle and notification text unit tested. Phone test pending: island during a drive, off switch hides it, CarPlay/Bluetooth automation starts a drive.

**Phase 2 status (2026-12-16):** automatic tracking built (significant-change + parking geofence wake-ups, GPS + Core Motion confirm, stop/walking/GPS-loss ends, parking-spot backfill, drives down to 0.15 mi, tracking-health banner, force-quit and permission-change notices, debug log with export, Apple Maps route snapshots on drive cards). State machine and distance math unit tested in CI. Phone test pending: a week of real driving, miles within a few percent of the odometer.

**Phase 1 status (2026-12-15):** manual drives, sorting, trash and sample loader built; see GitHub release `latest`. Phone test pending. Overpass font not bundled yet (system rounded stands in).

**Phase 0 status (2026-12-15):** CI green, Glovebox.ipa attached to https://github.com/LandonSemmens/glovebox/releases/tag/latest. Build is ad-hoc signed with entitlements; NOT yet tested on the phone (install via SideStore, Add 1, widget shows same number and App Group OK).

## CarPlay

A full CarPlay app needs an entitlement Apple grants on request to a paid developer account; SideStore's free signing can't carry it. What does work without it (iOS 26+): the app's widgets on CarPlay's widget screen and the live-drive Live Activity on the CarPlay screen (view only, no buttons), plus starting a drive automatically when CarPlay connects through a Shortcuts automation.

## Open decisions

- Public or private GitHub repo.
- Exact iPhone model and iOS version, to confirm the Dynamic Island and CarPlay widget support.
