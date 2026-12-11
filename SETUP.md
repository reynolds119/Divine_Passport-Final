# Divine Passport — Flutter app

A Flutter (Dart) port of the **member-facing** Divine Passport web app. It talks to the **same Supabase project**
(Auth, Postgres, Storage, Edge Functions). Its Home screen reads the church live stream settings configured from the web
admin dashboard.

## What was converted

| Web (Vite PWA) | Flutter |
|---|---|
| `index.html` splash | `lib/screens/landing_screen.dart` |
| `login.html`, `js/auth.js` | `login_screen.dart`, `core/auth_service.dart` |
| `register.html` (+ email/SMS code step) | `register_screen.dart` |
| `reset-password.html` | `reset_password_screen.dart` |
| `home.html`, `js/scripture.js` | `home_screen.dart` (claim, save, feedback, chime, 5-min refresh on resume) |
| `saved.html`, `js/saved.js` | `saved_screen.dart` |
| `give.html`, `js/give.js` | `give_screen.dart` (Paystack + international bank transfer) |
| `profile.html`, `js/profile.js` | `profile_screen.dart` |
| `js/auth-helpers.js` (+ its tests) | `core/auth_helpers.dart`, `test/auth_helpers_test.dart` |
| `js/sound.js` chime | `core/chime.dart` (same 4-note chime, rendered to WAV in memory) |
| `css/style.css` tokens, light/dark | `theme.dart` (native blue-and-white theme with gold accents) |
| `requireAuth()` redirects | `core/session.dart` + `_Root` in `main.dart` |

**Not converted**

* **Admin portal** (`/admin`) stays a web app. Admin accounts see a screen with a button that opens it.
* **Push alerts**: Web Push (VAPID + service worker) has no mobile equivalent. The button is present but explains it isn't set up; see "Push notifications" below.
* Supabase Edge Functions, SQL, email templates, setup scripts: unchanged and still used.

## 1. Install dependencies

Android and iOS Flutter runners are included. Install the Dart packages and run the existing tests:

```bash
cd divine_passport
flutter pub get
flutter test
```

## 2. Run it

```bash
flutter run \
  --dart-define=SUPABASE_URL=https://YOUR-REF.supabase.co \
  --dart-define=SUPABASE_PUBLISHABLE_KEY=sb_publishable_xxx \
  --dart-define=WEB_APP_URL=https://your-site.vercel.app
```

Use the same two public values as `VITE_SUPABASE_URL` / `VITE_SUPABASE_PUBLISHABLE_KEY` in `.env.local`.
Never put the service-role key or any `.env.functions` secret in the app.
`WEB_APP_URL` is optional. The livestream title, YouTube URL, and visibility are read from `live_stream_settings`,
which the admin manages on the web dashboard. Run the updated web project's `sql/setup_project.sql` in Supabase first.
When the admin enables a valid YouTube stream, the Home screen detects it within 30 seconds and opens it in YouTube
when the member taps **Watch on YouTube**.
Stream visibility is controlled by the admin's visibility toggle.

## Account deletion

Members can permanently delete their account from **My Profile → Delete account** after confirming their current
password. The app calls the `delete-account` Supabase Edge Function, which removes the authenticated user and cascades
their account-owned database data. Deploy that function to the same Supabase project used by the app from the web
project directory:

```shell
npm run setup:functions -- --functions=delete-account --project-ref=<app-supabase-project-ref>
```

The function uses Supabase's server-side `SUPABASE_SERVICE_ROLE_KEY`; never add that key to the Flutter app.

The church mark in `assets/images/app_icon.png` is used for Android, iOS, and web icons. After changing it, regenerate
the platform icons with `dart run flutter_launcher_icons`.

## 3. Email links (confirm sign-up, reset password)

1. Supabase Dashboard → Authentication → URL Configuration → **Redirect URLs** → add  
   `io.divinepassport://login-callback/`  
   (`npm run setup:email` keeps existing redirect URLs, so adding this by hand is safe.)
2. The existing email templates use `{{ .ConfirmationURL }}`, so they work unchanged: after Supabase verifies the
   token it redirects to the deep link and the app signs the member in.
The Android intent filter and iOS URL scheme are already configured in the platform projects. The Android app also
declares internet access and HTTPS URL visibility for external checkout and livestream links. The 6-digit code on the
sign-up screen works even if the link never opens the app.

## 4. Giving

The Flutter Give screen currently provides manual MTN Mobile Money and Ecobank account details. Paystack checkout,
bank-transfer APIs, and automatic payment confirmation are not used in the Flutter app; members should keep their
receipts and have transfers confirmed manually. The separate web app's giving flow is unchanged.

## 5. Push notifications (not done)

Add Firebase Cloud Messaging (and APNs for iOS), then:

1. `flutter pub add firebase_core firebase_messaging` and run `flutterfire configure`.
2. Add a table, e.g. `device_tokens(user_id uuid, token text unique, platform text)` with RLS like `push_subscriptions`.
3. Implement `PushService.enable` in `lib/core/push_service.dart` (permission → token → upsert).
4. Extend `supabase/functions/send-scriptures` to also send to those tokens via FCM HTTP v1.

## Notes

* iOS builds require macOS and Xcode. Android builds require the Android SDK.
* Push notifications are not yet backed by a mobile push provider; the Profile action reports setup errors rather than
  pretending notifications are enabled.
