# LONGFORM — Native iPhone + Apple Watch (v0.1.0)

A SwiftUI development build of the existing LONGFORM web tracker. Original
neon purple/blue theme, 4-day upper/lower training plan, 8-week progression,
lengthened-position guidance and myo-reps. No third-party package dependencies,
no credentials or real workout records embedded.

**This is an unsigned source project, not an installable IPA.** It was created
on Linux without Xcode or Apple SDKs. The native code and Apple Watch connectivity
must be compiled and tested on a Mac and real paired devices before relying on
it in the gym. Target deployment versions: iOS 17+, watchOS 10+. Use an Xcode
version that supports the installed iOS/watchOS versions, on a compatible Mac.

## What is built into the source

- iPhone: dashboard, all four training days, 8-week programme, session logging
  (kg, sets, reps, RIR, technique feedback, optional isolation partials),
  myo activation and cluster entry, rest timer, previous session loads, completed
  history and load chart, source video thumbnails, coaching links and form cues.
- Watch: start/resume a workout independently, navigate exercises, select exercise
  options, see the lengthened-position cue, adjust exact kg/reps/RIR or use quick
  plus/minus controls, log sets, record myo mini-sets and start 20s rests,
  full written form reference, finish workout, and queue workout changes.
- Offline-first storage on each device. The same session IDs and data shape as the
  website. Local changes are written before attempting transfer.
- Paired-device sync using Watch Connectivity: immediate messages when reachable,
  plus queued transfer of each change when activated. Event IDs deduplicate
  deliveries; independent fields merge; simultaneous edits to the same field
  use event timestamps and IDs. **Do not deliberately edit the same set on both
  devices simultaneously**; the latest same-field edit wins. If you install a
  new watch or transfer fails, tap Sync all in Settings/on watch.
- Rest completion: visible countdown with foreground haptic; optional local
  notification permission for background alerts. Delivery/routing depends on
  the device's notification settings and must be confirmed on a real watch.
  Countdown deadlines persist locally, not across devices.
- Not implemented in v0.1: HealthKit/heart-rate/calorie tracking or Fitness-ring
  workout recording; web-cloud native sync; watch video playback; App Store or
  TestFlight signing/publishing; complications; history edit/delete UI.

## Migrating from the website (no data deletion)

1. Open your existing LONGFORM web tracker (its private address is intentionally not embedded in this public source).
2. Finish or save any current draft to the website. A device-only unsaved draft
   isn't included in its History export.
3. Go to History → Export. Keep the original longform-workouts.json in Files.
4. In the installed iPhone app, open Settings → Import website history and select
   the JSON file. The app validates the exercise structure, status and dates
   before writing; incompatible files are rejected without changing storage.
5. Check completed workout counts, dates, load and reps against the web tracker.
   Keep the original export and existing website. The native app skips imported
   sessions when the same ID is already present with an equal/newer timestamp;
   a newer imported snapshot updates that session. Never use a stale export to
   overwrite the original website.
6. Install the watch app and use Settings → Sync all if needed. If multiple drafts
   exist (including sessions independently started offline), the newest draft is
   presented first, then other drafts after finishing it.

The site is still the original private site. Native iPhone↔Watch sync is separate;
the native app will not send workout data to the site's protected API. Export
native history with Settings → Export workout backup. There is no web-side
import in this version. Both devices keep their own local ledger; uninstalling
both without an export can lose native-only workouts.

## Open / install on a Mac

1. Unzip the archive. Launch Xcode and open **Longform.xcodeproj**.
2. If needed, download the iOS and watchOS platforms in Xcode, and select a
   simulator pair. Choose the **Longform** scheme and build. Run the
   **Longform Watch** scheme on its paired watch/simulator separately.
3. In the project Signing & Capabilities tab for both targets, set your Apple
   account's Team and Automatically manage signing. The placeholder bundle IDs
   are com.jagmorty.longform and com.jagmorty.longform.watchkitapp. If unavailable,
   select a unique prefix on both targets and change the matching
   WKCompanionAppBundleIdentifier in Watch/Info.plist. Do not add secrets to
   source or share signing certificates.
4. For local testing connect/pair your own iPhone and Apple Watch with Xcode and
   enable Developer Mode only on devices you intend to test. Build and run the
   iPhone scheme, then confirm the watch companion is installed; optionally run
   the watch scheme directly. Xcode may prompt for device registration.
5. For simpler installation through TestFlight, enroll in the Apple Developer
   Program, make the App Store Connect record, archive the signed iPhone app
   with its embedded watch app, run Apple's validation, upload and enable
   TestFlight. The Apple account owner must handle signing/enrolment/approval.

Apple documentation:
- https://developer.apple.com/help/account/membership/programs-overview/
- https://developer.apple.com/documentation/xcode/enabling-developer-mode-on-a-device/
- https://developer.apple.com/documentation/technotes/tn3157-updating-your-watchos-project-for-swiftui-and-widgetkit/
- https://developer.apple.com/documentation/watchconnectivity/transferring-data-with-watch-connectivity/

## Testing

Run the Foundation-only Swift model tests on a Mac:
```sh
./Tests/run-model-tests.sh
```
They cover all 29 form/variant instances, 32 day/week combinations, week-8
deload, workout JSON round-trip, out-of-order changes, duplicate delivery and
merging different set fields. These Swift tests are included but were not run
on Linux (no Swift compiler).

Run the platform-independent project/data validation:
```sh
python3 Tests/check_package.py
```
This was run here. Check native compile at first opening with Xcode:
```sh
xcodebuild -list -project Longform.xcodeproj
xcodebuild -project Longform.xcodeproj -scheme Longform -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO build
xcodebuild -project Longform.xcodeproj -scheme 'Longform Watch' -destination 'generic/platform=watchOS Simulator' CODE_SIGNING_ALLOWED=NO build
```
Simulator testing does not verify background Watch Connectivity transfers.

Real-device acceptance tests before relying on it:
- Import a copy of site export; compare prior logged data and ensure reimport
  doesn't duplicate IDs. Test malformed files; confirm initial history stays.
- Start iPhone workout; open watch, check week/day and variants. Log a watch
  set, confirm kg/reps/RIR and completion on iPhone.
- Log two 20s myo clusters; test foreground haptic and background notification.
- Disconnect watch/phone, log separate entries, close/reopen, reconnect; confirm
  both changes arrive without duplicate sets. Verify manual Sync all.
- Start a separate workout on watch, reopen on phone after reconnection.
- Verify each embedded plan form cue and YouTube thumbnail/link (third-party
  videos require internet and may vary by availability; cues work offline).
- Verify week 8 uses reduced set counts without myo clusters.
- Finish partially completed session with confirmation and verify it in history.
- Export backup, reinstall on a non-production test device, import and compare.
- Test large text, VoiceOver, 40mm and larger watch screens, notifications and
  signing/archiving on installed OS versions.

## Structure

- Shared/Models.swift: Codable programme/workout/event types and deterministic replay
- Shared/Store.swift: atomic event ledger, import/export model, WatchConnectivity and timers
- Shared/Theme.swift: shared neon colors, timer and coaching cues
- iPhone/LongformPhone.swift: native iOS tab navigation and training/history screens
- Watch/LongformWatch.swift: wrist-first quick logging controls
- Resources/programme.json: exact programme and existing form-demo catalog from web tracker
- Longform.xcodeproj: native embedded watch target, two shared Xcode schemes
- generate_project.py: reproducible offline project generator (not needed to open project)

Video content belongs to its original publishers. Native UI links to YouTube and
loads thumbnails; no workout/account details are included in the video URLs.

## GitHub Actions build

This project includes the **Build LONGFORM iPhone + Apple Watch**
workflow in `.github/workflows/build-native.yml`.

1. Put the entire contents of this project folder into a **GitHub repository** (the `.github` directory must be at the repository root).
2. The first push and future relevant native source changes on main trigger a build. To start one manually, open **Actions → Build LONGFORM iPhone + Apple Watch → Run workflow**.
   GitHub-hosted macOS compute uses your account's included usage and may incur
   charges beyond the allowance; the build uses a 25-minute timeout and starts on relevant native source changes or explicit manual requests. No signing credentials are necessary for
   this unsigned build.
3. The workflow checks both Apple SDKs, validates the source, runs Foundation
   model tests and Watch-bundle verification tests, and archives the **iPhone
   device target with the real watchOS companion**.
4. The packaging verifier inspects the embedded Watch bundle, actual Mach-O
   device architecture and platform for each binary (rejects simulator builds),
   matching bundle IDs, versions, executable permissions, and copy of the
   exercise programme. It re-checks the packaged IPA after extraction.
5. Only on success does it upload the artifact
   `Longform-iPhone-and-Watch-UNSIGNED-<run-number>`, containing the IPA,
   verified build manifest and SHA-256. Build logs are retained on failure.

The IPA from this workflow is **unsigned**. It is not ready to install. Both
app targets need valid Apple signing and provisioning; a third-party resigning
tool may drop or fail to install the Watch companion. A proper signed Apple
Developer/TestFlight or development-device build remains the next step. Do not
place passwords, Apple certificate private keys or provisioning profiles into
source control. No real workout history is included or uploaded.

The build verifier unit tests use synthetic Mach-O fixtures to verify rejection
of missing, wrong-platform, mismatched and corrupted packages. They are not
substitutes for a real Xcode compilation or installation test. The real build
checks run on the macOS CI runner.

See GitHub's [hosted runner reference](https://docs.github.com/en/actions/reference/runners/github-hosted-runners)
and Apple's [development-device distribution guide](https://developer.apple.com/documentation/xcode/distributing-apps-to-your-development-devices).
