# Divine Passport

Divine Passport is a Flutter devotional app for iOS, Android, and web. It connects to the existing Supabase project for
authentication, scripture delivery, saved scriptures, reflections, profile settings, and donations.

## Run locally

Install Flutter dependencies, then run with your Supabase public configuration:

```shell
flutter pub get
flutter run \
  --dart-define=SUPABASE_URL=https://YOUR-REF.supabase.co \
  --dart-define=SUPABASE_PUBLISHABLE_KEY=sb_publishable_xxx \
  --dart-define=WEB_APP_URL=https://your-site.vercel.app
```

`WEB_APP_URL` is optional. The Home screen reads the YouTube livestream URL, title, and visibility from the
`live_stream_settings` row in Supabase, which is managed by the web admin dashboard. Apply `sql/setup_project.sql`
from the web project before enabling this feature. When the admin enables the stream, the Home screen checks for
updates every 30 seconds; members can open the stream in YouTube from Home.
Never include a Supabase service-role key or function secret in the client app.

See [SETUP.md](SETUP.md) for authentication deep links, payment behavior, and mobile platform notes. Run `flutter test`
and `flutter analyze` before submitting changes.
# Divine_Passport-Final
