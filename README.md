# CareLog

A private iPhone, iPad and Mac app for families to track and share care: readings with charts, meds with dose
history and refill reminders, appointments, a sick mode with fast logging, overnight pulse ox, labs, and
PDF summaries for ER visits and care teams. Two people stay in sync in real time through iCloud.

Everything the app tracks is configurable data: metrics, units, targets, charts, meds, modes, labels and
the bottom tabs. Nothing about a specific condition is built into the code. It ships with a
**keto diet & seizure care** starter template and a simple general template.

- **Setup (no Mac needed):** [docs/SETUP.md](docs/SETUP.md)
- **How it works / extending it:** [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md)

## Features

- Home: photo, sick-mode banner, summary cards you choose, next 7 days (tasks, refills, calendar events), recent activity with who logged it
- Customizable tab bar per phone: any metric, group, item category, task category, calendar, modes, activity
- Metrics of any type (number, count, daily amount, yes/no, choice, duration, text) with target bands, alert lines, daily goals, formulas (e.g. ratios), colors and icons
- Log several values at once (lab panels, overnight summaries); calculated values fill in automatically
- Meds/items with color dots, current dose and times, full dose-change history, refill tracking and "refill by" reminders
- Modes (e.g. sick mode): quick-log buttons, more frequent check-ins, per-metric reminders, plan notes, daily summary
- Notifications you can answer from the lock screen (log a value, mark done), with quiet hours
- PDF reports: meds list for ER/admission, metric history with charts for the dietitian, mode session summaries
- Calendar: add tasks to any iPhone calendar (incl. Google) without duplicates across phones; show events from chosen calendars and copy them in
- Export everything as one spreadsheet (.xlsx), a restorable backup (JSON) or CSV
- Light / dark / automatic appearance, optional Face ID lock
- Guided care-plan setup (your care team's ranges and rules; nothing pre-filled)
- Optional dose check-off, "last edited by" on everything, attachments kept on the phone only
- Home Screen widgets with one-tap logging, Siri ("Log feeds in CareLog"), Apple Health import, growth page
- Personal fields end-to-end encrypted in iCloud

## Building locally (if you ever have a Mac)

```
brew install xcodegen
xcodegen generate
open CareLog.xcodeproj
```

Set your team and bundle ID in `Config/Local.xcconfig` (see `Config/App.xcconfig`).

---
Not a medical device. It records what you enter and does not give medical advice.
