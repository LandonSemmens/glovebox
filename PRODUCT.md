# Product

<!-- impeccable:product-schema 1 -->

## Platform

ios

## Users

Anyone who has to log miles for taxes or reimbursement: field sales reps, self-employed people, gig and delivery drivers (confirmed by the owner, 2026-12-17). One person, one phone, no team features. The first user is the owner, a life insurance sales agent who drives to clients.

## Product Purpose

Glovebox is a mileage log that runs on its own. It notices drives, records the route, and works out what the miles are worth at the IRS rate for each drive's date. The person sorts each drive as Business or Personal with a swipe and exports a report at tax time. Success: no drive is missed, sorting a day takes under a minute, and the year's report is ready to file without fixing anything.

## Positioning

Everything happens on the phone: no account, no server, no subscription, no ads. Suggestions say why they were made ("Frequent route", "Named place: Office") and the drives the rules sort on their own stay listed until the person agrees. Reports, backups and per-purpose dollar values are built in rather than sold as upgrades.

## Operating Context

- **End of the day:** open To sort, swipe through the day's drives, done. An evening reminder (default 6 PM) fires only when drives are waiting.
- **Without opening the app:** Home Screen and Lock Screen widgets (some with Business and Personal buttons), Business and Personal buttons on the "Drive logged" notification, the Live Activity and Dynamic Island while driving, and Siri ("Glovebox miles this month", "What was my last drive in Glovebox?").
- **In the car:** Shortcuts automations start and end drives when the phone connects to the car.
- **Tax time:** the tax-time check at the top of Reports, then a PDF and CSV saved to a Files folder the person picks.
- **Install:** sideloaded with SideStore, or run inside LiveContainer. In LiveContainer, choose Replace (not Install as new) to keep data; widgets, the Live Activity and Siri only work with a direct SideStore install. Builds come from GitHub Actions; the owner keeps the IPA in the FUN folder of iCloud Drive.

## Capabilities and Constraints

- iPhone only, iOS 26, SwiftUI, SwiftData, WidgetKit, ActivityKit, App Intents, MapKit, Swift Charts. Built with XcodeGen on a GitHub Actions macOS runner; the owner works on Windows and uses a Mac only for a final pass.
- Bundle id `com.glovebox.app` and App Group `group.com.glovebox.app` must not change, and the SwiftData schema must stay compatible, or installed data is lost.
- A backup zip is saved the first time each new build opens.
- Terminology: a drive is **Business**, **Personal**, or **To sort** (never "unclassified"). A drive's **value** is miles times the IRS rate for its date. **Purposes** belong to Business or Personal.
- Rates: IRS 2026 business 72.5¢ (76¢ from July 1), medical and moving 20.5¢ (23.5¢ from July 1), charity 14¢.
- Personal use for now; it may be sold later. Until the owner says otherwise: no pricing, paywall, upgrade prompts, sign-up, cloud sync or team accounts.
- Open-source code may be reused only under permissive licenses, with credit (e-mission, BSD-3, is credited in About).

## Brand Commitments

- Name: **Glovebox**. Own name and art; nothing borrowed from MileIQ.
- Look: the approved "A · Mile Marker" board (dark asphalt, green Business, yellow Personal). Road-sign styling was rejected by the owner.
- Voice: plain, short and specific. Say what happens and why ("Choose Always so no drive is missed"). No hype, no exclamation marks, no emoji.
- The Dynamic Island stays as it is (owner's call, 2026-12-18).

## Evidence on Hand

- Sample drives for demos and screenshots: `Glovebox/Data/SampleDrives.swift` (made-up trips around Mobile, Alabama, marked as samples and removable in Settings).
- Simulator screenshots from CI (`screenshots` artifact on the `redesign` branch).
- No testimonials, reviews, user counts, press or pricing exist. Do not invent any.

## Product Principles

1. **A day sorts in under a minute.** Every new drive arrives ready to swipe, with a suggestion when the rules have one.
2. **Glanceable first.** The numbers people check most (miles, value, drives waiting) are readable without opening the app.
3. **Nothing leaves the phone, and nothing is lost.** No account or server; a backup before every update.
4. **Honest numbers.** Values use the rate in force on each drive's date, and the app says a deduction is not money saved.
5. **The person decides.** Automatic sorting explains itself and is easy to send back.

## Accessibility & Inclusion

Dynamic Type on every text style, Reduce Motion turns movement into short fades or end states, VoiceOver actions for swipe gestures, and Business, Personal and To sort always carry an icon or word as well as a color.
