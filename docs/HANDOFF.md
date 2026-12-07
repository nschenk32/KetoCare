# Hand-off notes (for a new Claude conversation)

Paste or upload this project and say: "Continue building CareLog. Read docs/HANDOFF.md first."

## Status
- Full SwiftUI app written (iPhone + iPad; runs on Apple-silicon Macs as "Designed for iPad") plus a widget
  extension. **It has never been compiled.** Next step: connect the personal GitHub repo, push, run the
  CI workflow, fix compile errors until CI is green, then run the TestFlight workflow.
- Setup steps for Apple Developer / App Store Connect / GitHub secrets: docs/SETUP.md.
- Design overview: docs/ARCHITECTURE.md.

## Who it's for
Personal use by two parents (sharing via iCloud) to organize care for their son: keto diet for epilepsy,
seizures, cerebral palsy, meds and refills, overnight pulse ox, labs (e.g. carnitine), sick days.
Not for sale. May someday be shared free with other families.

## Decisions made (keep these)
- **Nothing condition-specific in code.** Metrics, units, charts, meds ("items"), modes (sick mode),
  labels, tasks and tabs are data. Starter setups are JSON templates in Resources/Templates. The app should
  be adaptable to other conditions (e.g. type 1 diabetes) by template, not code. Don't build a T1D app.
- **No medical advice.** The app never suggests ranges or doses. Care-plan setup asks for values from the
  care team; all optional, all blank by default.
- **Storage:** Core Data + NSPersistentCloudKitContainer, private + shared stores, CloudKit sharing of a
  whole profile. No app server, no accounts, no analytics. Not a spreadsheet backend.
- **Encryption:** every personal field is `allowsCloudEncryption`. Share metadata kept generic ("Care
  profile", no name/photo). New personal fields must also be encrypted before deploying the schema.
  Recommend users turn on Advanced Data Protection.
- **Identifying info optional:** name/nickname, birthday, photo, important info can all be blank.
- **Face ID lock** optional, per device; widgets show "Locked" when it's on.
- **Bottom tabs** customizable per device (TabPage kinds incl. growth, calendar, single metric/group).
- **Med color tags** shown as a colored dot (not colored text).
- **PDF reports:** meds list for ER/admission, metric history for the dietitian, sick-mode summary, growth.
- **Calendar:** two-way with iOS calendars; pushed events tagged with the task id URL to avoid duplicates
  across phones; pulled events skip our own.
- **Export:** one .xlsx with a tab per record type (own minimal XLSX writer), JSON backup (restores as a
  new profile), CSV.
- **Dose check-off:** optional (off by default; per item). **Last edited by** on every record.
- **Attachments:** local to the phone only, not synced, excluded from backups.
- **Widgets, Siri (App Intents), Apple Health import (read-only, per-phone opt-in), growth page:** done.
- **Skipped on purpose:** care-team contacts (extra PHI), Apple Watch (later), Mac Catalyst / Intel Macs,
  website (CloudKit JS can't read encrypted fields easily; not needed).

## Owner's setup
- Wants a **personal** GitHub (not the university one) and likely a personal Claude account.
- Has an Intel MacBook Air (can't run current Xcode; may run an older Xcode for Simulator testing).
  Wife has M2 and M4 MacBooks (Apple silicon). Builds/uploads happen on GitHub Actions macOS runners.
- Pays for the Apple Developer Program for TestFlight (Wi-Fi updates), CloudKit and push.

## Known risks to check first when compiling
- CloudKit environment entitlement handling for TestFlight builds (docs/SETUP.md step 6).
- Widget extension shares Sources/Model, Logic, Persistence, Shared; make sure nothing app-only leaks in.
- iOS 18-only APIs are behind `#available` (deployment target iOS 17).
