# SpotGo Parking Admin (Flutter)

Multiplatform mobile app for **Parking Admin** operators of SpotGo. It lets an
administrator provisioned by SuperAdmin monitor live occupancy, review and
resolve operational alerts, manage parking zones and register guest parking
sessions with exit and physical payment.

This branch delivers about **50% of the Parking Admin module**.

## Implemented screens

| # | Screen | Main behaviour | User stories |
|---|--------|----------------|--------------|
| – | Sign in | Provisioned Parking Admin accounts only, validation, errors, no public sign up | US09 |
| 15 | Administrator dashboard | Occupancy, availability, open alerts, guest sessions, reservations, balances, zone and sensor status, recent alerts | US07 |
| 16 | Live occupancy map | Spots grouped by zone, filters (All / Available / Issues, zone, search), spot detail with separate occupancy, reservation and sensor states, periodic refresh | US05, US07 |
| 17 | Operational alerts | List with filters (All / Critical / Sensor / Payment / Resolved) | US06 |
| 33 | Alert detail | Classification, action taken, monitoring or resolution, history | US06 |
| 18 | Occupancy reports | Period selector (Today / 7 days / 30 days), average and peak occupancy, hourly bar chart, overstays, completed guest sessions, no-shows, incidents and per zone performance with sensor availability; exports the period to PDF | US08 |
| 19 | Parking zones | Facility summary and zones with hours, rates and free spots | US02 |
| 20 | Create / edit parking zone | Validated form, operating hours, rate, billing fraction, status, spot types, spot assignment with conflict detection | US02 |
| 21 | Guest parking sessions | Active / Completed / Issues | US03 |
| 22 | New guest session | Plate, vehicle, available spot only, expected duration | US03 |
| 23 | Guest session details | Exit registration, amount by billing fraction, cash or external POS confirmation, closing | US03 |

Also included: bottom navigation (Dashboard, Occupancy, Alerts, More), account
sheet with sign out and an audit history of administrative changes.

## Business rules applied

- Parking Admin accounts are enabled by SuperAdmin; the app has no registration.
- Occupancy (sensor), reservation and sensor health are independent states.
  A spot with an unreliable sensor is shown as Unavailable and blocks guest
  sessions.
- A guest session needs an Available spot in an active zone, a valid plate and
  creates no Driver account, vehicle, reservation or digital payment.
- Closing a guest session requires the exit first and then the confirmation of
  a physical payment (cash or external POS). Card data is never requested.
- Amounts are charged by the zone billing fraction; overstay is flagged after
  a 5-minute tolerance.
- An alert is resolved only with a classification, the action taken and the
  action marked as completed; its history is kept.
- A high occupancy alert is raised when occupancy exceeds 95% of the
  operational spots.
- A spot can belong to only one zone; conflicting assignments are rejected.
  Each zone stores its allowed spot types and authorized Driver profiles
  (sample categories until the Profiles service is integrated).
- Occupancy percentages use physical sensor readings only; reservations and
  guest sessions block availability but are not counted as presence.

## Architecture

```
lib/
  app/        App root, dependency scope, navigation helper
  core/       Theme, shared widgets, formatters
  data/       Models, repository contracts, mock implementations
  domain/     Pure business rules
  features/   auth, shell, dashboard, occupancy, alerts, zones, guests,
              reports
  state/      AuthController and AdminController (ChangeNotifier)
test/         Unit tests for rules and widget tests for the main flows
```

State is handled with `ChangeNotifier` controllers exposed through
`InheritedWidget` scopes, so no extra packages are required.

## Data sources and Android setup

Parking Admin connects to the SpotGo REST API. The backend handles access
tokens, tenant permissions and PostgreSQL. The normal app starts with REST
repositories. The in-memory repositories are available to widget tests.

Debug and release builds use `https://spotgo-backend.onrender.com` by default.
For Spring Boot running locally on port 8080, an Android emulator can use
`--dart-define=SPOTGO_API_BASE_URL=http://10.0.2.2:8080`. If the local database
contains demo accounts, use the Parking Admin credentials from the backend seeder.

To choose a different backend in Android Studio, put
`--dart-define=SPOTGO_API_BASE_URL=https://your-backend.onrender.com` in the
Flutter run configuration's additional run arguments. For Firebase App
Distribution, register the existing Android package
`com.yachiqo.spotgo_flutter` and upload
`build/app/outputs/flutter-apk/app-release.apk`. The build uses the local
debug key for internal distribution.

~~~bash
flutter pub get
flutter analyze
flutter test
flutter run
flutter build apk --release
~~~

## Google sign-in configuration

The app ships with Google account sign-in compiled in; one value switches it
on. The **same** OAuth client ID must be used on both sides:

| Side | Configuration |
| --- | --- |
| Flutter | `--dart-define=GOOGLE_CLIENT_ID=<web OAuth client ID>` |
| Backend | `GOOGLE_CLIENT_ID=<same web OAuth client ID>` |

When the build has no `GOOGLE_CLIENT_ID`, the `Continue with Google` button is
not rendered and only password sign-in is offered, so no code change is needed
to enable it later.

One-time Google Cloud setup:

1. Create an OAuth client of type **Web application** and copy its client ID.
2. Register the Android application (`com.yachiqo.spotgo_flutter`) with its
   SHA-1, including the SHA-1 of your debug keystore:
   `keytool -list -v -keystore ~/.android/debug.keystore -alias androiddebugkey -storepass android -keypass android`.
3. Put the web client ID in the backend `GOOGLE_CLIENT_ID` and in the Flutter
   run configuration.

### First run of Google sign-in

`POST /authentication/google` creates only a DRIVER account for an unknown
email, and answers `409` when the email already belongs to a SpotGo account
that has no Google identity yet. A provisioned Parking Admin is created with a
password, so the app links the Google identity itself: after every successful
password sign-in it calls `POST /authentication/google/link` silently with the
Google session already present on the device (no chooser, no prompt,
idempotent). The usual sequence is therefore:

1. `Continue with Google` → rejected with *"An account already uses this
   email..."*.
2. Sign in with email and password once → the Google identity is linked in the
   background.
3. `Continue with Google` → accepted from then on.

Run with it:

~~~bash
flutter run --dart-define=GOOGLE_CLIENT_ID=1234567890-abc.apps.googleusercontent.com \
  --dart-define=SPOTGO_API_BASE_URL=http://10.0.2.2:8080
~~~

## Password recovery (Resend)

`Forgot password?` on the sign-in screen opens a two step dialog that talks to
the backend only; the Resend API key never reaches the app (it would be
readable inside the APK).

1. **Send code** → `POST /authentication/password-reset/request` with the
   account email. The backend answers `204` for known *and* unknown addresses,
   so the dialog always shows the same neutral message and never reveals
   whether an account exists. The code is delivered by email, expires in
   15 minutes and allows 5 attempts.
2. **Update password** → `POST /authentication/password-reset/confirm` with
   `{email, code, newPassword}`. On success every open session of the account
   is revoked and the dialog closes with a confirmation snackbar.

Backend configuration (env vars, or `application-*.properties`):

| Variable | Purpose |
| --- | --- |
| `RESEND_API_KEY` | Resend API key used to send the recovery email |
| `APP_PASSWORD_RESET_FROM_EMAIL` | Verified sender address (`From:` header) |
| `RESEND_API_URL` | Optional; defaults to `https://api.resend.com/emails` |

Without `RESEND_API_KEY` the request endpoint answers `503` with *"Email
service is unavailable. Check the Resend configuration."*, which the dialog
shows as an error. The new password is validated locally with the same policy
as the backend (`lib/domain/password_policy.dart`, mirror of
`PasswordPolicy.java`): at least 8 characters with an uppercase letter, a
lowercase letter, a number and a symbol.

Keep database credentials and the JWT signing key in the backend environment.
For a local database Spring reads `application.properties`. A deployed Spring
service with the `production` profile reads `application-production.properties`
and the environment variables of that deployment.

## Resuming operations

The authenticated shell retains its last operational snapshot in memory and
shows the last update time when a refresh fails. Periodic refresh resumes as
soon as the app returns to the foreground. The report supports period and
zone filters. A fresh launch requires sign-in, and the live occupancy view
uses REST polling.
