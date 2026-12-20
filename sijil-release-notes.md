# Sijil Android 1.1.0+2

## Run and test
The branch `sijil-cloud-android` builds ARM64 Android APKs for the manager and worker against the existing Sijil Supabase project. Neither the database nor historical financial entries should be reset.
- The applications keep the session in Android Keystore-backed encrypted local storage; explicit sign-out removes it. A revoked/changed password requires sign-in again.
- The five WAV files in `packages/design_system/android/res/raw` are copied byte-for-byte from the existing Taha repository. Taha remains unchanged.
- Historical leave amounts are retained in the ledger, but new leave actions are not exposed in either application.
- The worker's total balance includes earlier opening balances regardless of the currently selected reporting period.

## Supabase deployment
Deploy the existing function `sijil` with the version in `supabase/functions/sijil` using the authenticated project dashboard or Supabase CLI. In particular `view.mjs` adds `availableMonths`, the worker's own profile metadata, and their scoped audit events. No schema or data reset is required. Test a worker read and ensure it returns only that worker with `profile` and `activity`; a manager read includes `availableMonths`. The mobile app falls back to per-month queries and balance/ledger change detection if the function has not been upgraded yet.

## Notifications
Supabase updates trigger a refresh when the application is running. Android notifications use the original sound and vibration. The periodic background job is subject to Android power policies (nominal 15-minute minimum, not a guaranteed delivery interval). Immediate delivery when the app is stopped needs an explicitly configured push service such as FCM and server-side push delivery. Android 13+ requires notification permission.

## Permanent signing and future app updates
Do not put the signing key or password into Git. Use a dedicated permanent PKCS12 release key with alias `sijil`. Store the password on the first line of the repository Actions secret `SIJIL_ANDROID_SIGNING`, followed by the base64 encoded PKCS12 file. Maintain a secure offline backup. A GitHub Actions build uses that key, then publishes the two role-specific APKs only after successful tests. If the secret is missing, the build is debug-signed and is an Actions artifact only, never a public release.

The release tag format is `v1.1.0-build2`; increment both Flutter app versions for future releases. The in-app updater verifies the release asset checksum, package, installed signing certificate, and newer Android version code before requesting Android's installation confirmation. The first transition from a debug-signed installation to the permanent release certificate may require uninstalling the old APK once. The application data remains in Supabase; local session storage is removed on uninstall.

The visual test navigates through both role interfaces, checks layout at widths 320–800 and large text, and checks rendered widgets in memory without publishing screenshots of financial or worker information. The older PNG files are historical design references, not current test baselines.

## 1.1.1+3

- Rotating Supabase Auth refresh tokens replace locally stored passwords; the upgrade
  migrates the encrypted legacy session once. Sign-out and administrative revocation
  invalidate renewal. Sessions expire after 30 days without renewal.
- Worker-only Supabase Realtime background monitoring uses a visible Android data-sync
  service, with a 12-second version-check fallback while active and the platform's
  periodic job after service interruption. The quiet ongoing notification identifies
  the background work and offers a stop action. Android power policies, the Android 15
  six-hour background limit, and user force-stop can interrupt delivery. This release
  uses no Firebase or other push provider.
- The worker home uses the server's full balance as of today, independent of the
  report period. Previous leave ledger amounts remain intact and are labelled as
  historical daily entries. Attendance validation names the affected worker.
- Verify virtual and physical phone tests separately. Permanent signing still
  requires the existing repository signing secret and secure backup.

## 1.1.2+4
- Replaces global pointer-down sound with accepted-control feedback; Android
  decor-view sound is disabled in the app only. Back/Home system gestures,
  scrolling, disabled buttons and blank surfaces no longer invoke touch.wav.
- Dispatches encrypted vault and notification-observation work off Android's
  main thread; deduplicates foreground-service starts and foreground polling.
- Fixes overlapping period refresh requests and guards async navigation errors.
- Installer displays progress, prevents duplicate requests, resumes after
  the installation-permission screen and verifies package/version/certificate/digest.
- Eight matching 3D engineer portraits with stable code-based palettes, and
  original footing, column cage and suspended slab rebar illustrations.
- Android app IDs and release signing are unchanged; upgrade in place.

## 1.2.0+5
- Project-scoped group chat and private recipient inbox, server-enforced membership, durable history, unread counts, sender identity and opaque realtime invalidation. Worker payments and attendance generate personal detailed notices; requests and chat notify their appropriate recipients.
- Download progress uses real bytes, validates exact release build, size, SHA-256, package and signing certificate. Android installer reports installation outcome; installed build is displayed from PackageManager rather than a cached label.
- Existing release signing, package names, ledger and audio assets unchanged.
