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

## Build the APK
From the `mobile` folder, in Windows PowerShell:
```
powershell -NoProfile -ExecutionPolicy Bypass -File scripts\build_apk.ps1
```
- The APK to install is `dist\anchorclub-android.apk`. A copy with the version in its name and a `.sha256` checksum for each are next to it.
- Before building changed code, raise `version` in `pubspec.yaml` and add a `CHANGELOG.md` entry. The script stops if that version was already built.
- The APK is signed with the debug key, so it is for testing only.
- This project uses the Flutter version in `.fvmrc` (installed with FVM) and its own Java, Android SDK and caches in `%USERPROFILE%\develop\anchorclub-android`. Other projects are not changed.
- The address and publishable key come from `.env.production` in the repository root.
