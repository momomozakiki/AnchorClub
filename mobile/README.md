# AnchorClub phone app

Flutter app for AnchorClub members: balance, Receive and Send QR codes, scanning, history and admin tools for points.
How transfers and their security work: [docs/points-transfers.md](../docs/points-transfers.md).

## Run
```
flutter pub get
flutter run --dart-define=SUPABASE_URL=https://YOUR-PROJECT.supabase.co --dart-define=SUPABASE_KEY=YOUR_PUBLISHABLE_KEY
```
The key is the public (anon or publishable) key, the same one the website uses. Never put the service role key in the app.

## Test
```
flutter analyze
flutter test
```
The tests use a fake server (`test/fake_api.dart`), so they need no network.
This app is not built on GitHub Actions; build it on your own computer.
