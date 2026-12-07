# How CareLog is put together

The goal: nothing about a particular condition is written into the code. Keto, seizures, carnitine,
sick mode and med names are all **data** that can be edited in the app or shipped as a template. The same
app can track anything else (for example a different condition) by changing data, not code.

## Building blocks (all user-editable)

| Concept | What it is | Examples |
|---|---|---|
| **Profile** | The person being cared for. Root of everything; sharing a profile shares all of it. | name, photo, important info |
| **Metric** | Anything you log. Has a type, unit, group, target band, alert lines, daily goal, chart style, color, icon, optional formula, optional reminder interval. | ketones, fluids, wet diapers, SpO₂, free carnitine |
| **Entry** | One logged value of a metric, with time, note and who logged it. Entries logged together share a panel id. | 3.4 mmol/L at 7:10 |
| **Item** | Something with doses and refills. Color tag, category, prescriber, pharmacy. Called "Meds", "Supplies", etc. per profile. | seizure med A |
| **Regimen** | A dose period for an item (amount, unit, times). Changing a dose ends one regimen and starts another, so history is kept. | 4 mL → 5 mL twice daily |
| **Fill** | A refill. With the regimen it gives run-out and "refill by" dates. | 300 mL on Nov 12 |
| **Task** | Appointment, check or call; one-off or repeating; optional reminder; optional linked metric. | keto clinic, "check ketones" |
| **Mode** | A temporary state with its own quick-log buttons, per-metric reminder intervals, check-ins and plan notes. | sick mode |
| **Mode session** | One period a mode was on. Entries logged during it are linked to it. | Dec 3–7 illness |
| **Settings** | Shared words and defaults (what items/modes are called, home cards, quiet hours, refill lead time, default tabs). | |
| **Tabs** | Per-phone list of pages for the tab bar. A page is a kind (home, metric group, single metric, items, tasks, calendar, modes, activity, settings) plus an optional parameter. | "Feeds" tab = metric group "Intake" |
| **Template** | JSON that adds metrics, modes, tasks and settings. Bundled in `Resources/Templates`, importable from a file, exportable from any profile. | `keto-epilepsy.json` |

## Features built on those blocks

- **Care plan setup**: `SetupQuestion`s in templates; answers write into metric ranges, reminder intervals
  and mode plans. Nothing is pre-filled.
- **Dose check-off** (optional, per item): `DoseLog` records given/skipped per scheduled time.
- **Last edited by**: every record has `editedBy`/`editedAt`, stamped on save only when its own fields change.
- **Attachments**: files on the phone only (`AttachmentStore`), keyed by the record's id; never synced.
- **Widgets**: separate extension sharing the database through the App Group; quick-log buttons run
  `LogMetricIntent`; the app merges widget writes via persistent history and syncs them.
- **Siri / Shortcuts**: `LogMetricIntent` + `CareLogShortcuts` ("Log wet diapers in CareLog").
- **Apple Health import**: a metric can be linked to a Health type; each phone opts in; samples are
  de-duplicated by Health sample id (`LogEntry.sourceID`).
- **Growth**: a tab page showing a metric group (default "Growth") over the whole history with age.

## Layers

```
Sources/
  App/           entry point, app delegate (push + share acceptance), per-device session, root/tab views
  Model/         Core Data model (CareLog.xcdatamodeld) + managed object classes
  Persistence/   Core Data + CloudKit stack, sharing, all writes (DataService), templates,
                 backups/exports, calendar sync (EventKit), notifications
  Logic/         pure Swift with no UI: value types, formulas, recurrence, refill math,
                 settings, tab pages, PDF reports, XLSX writer
  Shared/        code used by both the app and the widgets (intents, chart, colors)
  Views/         SwiftUI screens, grouped by area
Widgets/         the widget extension
Resources/       app icon, accent color, templates (JSON)
Tests/           unit tests for logic and data rules
```

## Sync and sharing

`NSPersistentCloudKitContainer` with two stores: **private** (profiles you created) and **shared** (profiles
shared with you). Fetches read both. Every new object is created in the same store as its profile
(`DataService.make`), which is what lets CloudKit share the whole profile in one share. Changes arrive by
silent push; the app refreshes notifications and the calendar when they do.

There is no app server. Data lives on each phone and in the owner's iCloud; sharing gives invited people's
iCloud accounts access to the owner's shared zone through Apple's servers.

## Privacy and security

- **End-to-end encrypted fields.** Every personal field in the model (all text, numbers, dates, photos and
  settings) is marked *Allows Cloud Encryption*. CloudKit stores these in encrypted fields whose keys live in
  the users' iCloud Keychains, so they can't be read on Apple's servers; invited participants receive the
  keys through the share. Only ids, flags and sort orders are stored plainly.
- **Generic share metadata.** The share record (which isn't end-to-end encrypted) carries only the title
  "Care profile": no name or photo.
- **Nothing collected.** No analytics, ads, accounts or app server. The developer can't see anyone's data.
- **App lock.** Optional Face ID / Touch ID / passcode per phone; contents are hidden in the app switcher.
- **Identifying info is optional.** Name, birthday, photo and important info can all be left blank.
- **Exports leave the protected zone.** PDFs, spreadsheets and backups are ordinary files once shared.
- **Rule for new fields:** mark new personal fields *Allows Cloud Encryption* before deploying the schema to
  Production. Encryption can't be added to a field after it's in Production.
- **Recovery caveat:** if someone resets their iCloud end-to-end encrypted data (e.g. after losing every
  device and their passcode), encrypted fields can't be recovered. Exports are the safety net.

## Adding things later

- **A new kind of value**: add a case to `ValueKind` and handle it in `LogEntrySheet`.
- **A new page for the tab bar**: add a case to `TabPage.Kind` and one line in `PageView`.
- **A new report**: add a builder in `ReportBuilder` that returns a `Report`; the PDF renderer lays it out.
- **A new field on something**: add it to the Core Data model *and* `Model/Entities.swift`, optional or with
  a default (CloudKit requires it), then re-run "Create iCloud schema" on a Development build and deploy.
  Never rename or delete fields once the schema is in Production; add new ones instead.
- **A new starter setup**: drop a JSON file into `Resources/Templates`.
