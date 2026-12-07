# Setup: from this folder to the app on both iPhones

No Mac is needed. GitHub's cloud Macs build the app and upload it to TestFlight. You and your wife then
install it from the TestFlight app, and updates arrive over Wi‑Fi.

Total time: about an afternoon, mostly waiting on Apple. Steps 1–3 happen once.

---

## 1. Apple Developer Program ($99/year)

1. Go to <https://developer.apple.com/programs/enroll/> and enroll as an **Individual** with your Apple ID.
2. Approval can take a day or two.
3. Find your **Team ID**: developer.apple.com → Account → Membership details. It's 10 letters/numbers.

## 2. Register the app's IDs (developer.apple.com → Certificates, IDs & Profiles)

Pick a bundle ID you'll keep forever, e.g. `com.yourlastname.carelog`.

1. **Identifiers → + → iCloud Containers** → identifier `iCloud.com.yourlastname.carelog`.
2. **Identifiers → + → App Groups** → identifier `group.com.yourlastname.carelog` (lets the widgets read the data).
3. **Identifiers → + → App IDs → App** → bundle ID `com.yourlastname.carelog`. Under Capabilities tick:
   - **iCloud** → *Include CloudKit support* → Configure → select the container from step 1
   - **Push Notifications** (CloudKit uses these to sync instantly)
   - **App Groups** → Configure → select the group from step 2
   - **HealthKit** (only reads, and only for metrics you link to Health)
4. **Identifiers → + → App IDs → App** → bundle ID `com.yourlastname.carelog.widgets`, capability
   **App Groups** with the same group.

## 3. App Store Connect

1. <https://appstoreconnect.apple.com> → Apps → **+ New App**. Platform iOS, any name (it must be unique
   on the App Store, e.g. "CareLog Smith Family"; the app is never published), the bundle ID from step 2,
   SKU anything.
2. **Users and Access → Integrations → App Store Connect API → Team Keys → +**. Name it "GitHub", role
   **Admin** (needed so the build can create signing certificates). Download the `.p8` file. **You can only
   download it once.** Note the **Key ID** and the **Issuer ID** shown above the list.
3. **Users and Access → +**: invite your wife's Apple ID with any role (e.g. *Customer Support*). Internal
   TestFlight testers must be on your team.

## 4. GitHub

1. Create a personal account and a **private** repository (e.g. `carelog`).
2. Upload this folder (GitHub's web "Add file → Upload files" works, or ask Claude to push it for you once the
   repo exists).
3. Repository → **Settings → Secrets and variables → Actions**:
   - **Secrets**
     - `APP_TEAM_ID`: your Team ID
     - `ASC_KEY_ID`: Key ID from step 3.2
     - `ASC_ISSUER_ID`: Issuer ID from step 3.2
     - `ASC_KEY_P8`: open the `.p8` file in a text editor and paste the whole thing, including the BEGIN/END lines
   - **Variables**
     - `APP_BUNDLE_ID`: `com.yourlastname.carelog`
     - `CLOUDKIT_ENVIRONMENT`: `Development` (changed in step 6)
     - `APP_DISPLAY_NAME` (optional): the name under the icon

## 5. First build

1. **Actions → CI → Run workflow.** This compiles and runs the tests. The first run may show compile errors.
   Copy the errors to Claude, which will fix them.
2. **Actions → TestFlight → Run workflow.** About 15–25 minutes later the build appears in App Store Connect
   → your app → TestFlight (after "Processing", up to an hour).
3. TestFlight → **Internal Testing → +** create a group, add yourself and your wife, and add the build.
4. On each iPhone install **TestFlight** from the App Store, accept the invite, install the app.

### iPad and Mac

- **iPad**: nothing extra. Install TestFlight on the iPad and accept the same invite.
- **Mac (Apple-chip Macs only, e.g. M1–M4)**: the iPad version runs on the Mac as-is.
  1. App Store Connect → your app → **TestFlight** → your internal group → **Settings** tab →
     *Test iPhone and iPad apps on Macs with Apple silicon* → **Enable**.
  2. On the Mac, install **TestFlight** from the Mac App Store and accept the invite.

  It's the same app in a resizable window, signed in to the same Apple ID, and it syncs like a phone.
  Apple Health import isn't available on the Mac.

## 6. Turn on syncing (one time)

CloudKit needs its database structure ("schema") created once, then promoted to production.

1. Open the app on your phone, create the profile, then go to **Settings → About → Advanced → Create iCloud
   schema**. Wait for "Schema created".
2. Go to <https://icloud.developer.apple.com> → CloudKit Console → your container → **Schema** →
   **Deploy Schema Changes…** → Deploy to Production.
3. In GitHub, change the variable `CLOUDKIT_ENVIRONMENT` to `Production` and run the **TestFlight** workflow
   again. Install that build from TestFlight.

> Personal fields are end-to-end encrypted in iCloud (see docs/ARCHITECTURE.md). Keep an occasional export
> as a backup: if an iCloud account's encrypted data is ever reset, encrypted fields can't be recovered.

> Data entered before step 3 lives in the Development environment and won't carry over. Do this step
> before entering real history, or export a backup first and restore it afterwards.

## 7. Share with your wife

Your phone: **Settings → Sharing → Share [name]…** → send the invite by Messages. On her phone (app installed
from TestFlight), she taps the link and the profile appears. You both see changes within seconds.

After creating the profile, the app offers **Care plan setup**: questions for the ranges, check
frequencies and sick-day rules your care team gave you. Every answer is optional and can be changed later
in Settings → Care plan setup.

Each phone then sets its own:
- **Settings → This phone → Your name** (shown on what you log)
- **Lock with Face ID**, **Tabs**, **Appearance**
- **Widgets**: long-press the Home Screen → + → CareLog
- **Apple Health import** per metric (edit a metric → Apple Health), only on the phone that has the readings
- **Calendar** (both can add to the same shared calendar safely)
- Notifications permission

## Keeping it running

- The TestFlight workflow runs on the 1st of every month so a fresh build is always available (TestFlight
  builds expire after 90 days). TestFlight updates automatically if auto-updates are on.
- Renew the Apple Developer membership yearly.
- **Back up**: Settings → Your data → *Export everything as a spreadsheet* or *Full backup*. Save to Files /
  iCloud Drive / Google Drive.

## If something fails

| Symptom | Likely cause |
|---|---|
| Archive step: "No profiles for …" / signing errors | API key isn't **Admin**, or bundle ID/App ID mismatch, or Team ID wrong |
| Upload: "No suitable application records" | App record not created in App Store Connect (step 3.1), or bundle ID differs |
| App: Sharing button says iCloud isn't set up | `APP_BUNDLE_ID` variable missing, so the container id wasn't filled in |
| Nothing syncs between phones on the Production build | Schema not deployed to Production (step 6.2) |
| TestFlight on Mac says "can only be tested on an iOS device" | Turn on the Apple-silicon Mac setting on the tester group (iPad and Mac section above) |
| Upload rejected mentioning the CloudKit environment entitlement | Set `CLOUDKIT_ENVIRONMENT` to `Production`; create the schema by asking Claude for the alternative (`cktool`) route |
