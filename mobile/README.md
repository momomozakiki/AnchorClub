# AnchorClub phone app

Flutter app for AnchorClub members: Earth Card and balance, Top up, Receive and Send QR codes, scanning, history, News, offers, member companies, and admin tools for points. News posts and promo codes are written on the website, and companies are checked there.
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
The tests use a fake server (`test/fake_api.dart`, `test/fake_club_api.dart`, `test/fake_companies_api.dart`), so they need no network.
This app is not built on GitHub Actions; build it on your own computer.

## Look and pictures
- Colours are in `lib/src/theme.dart` and come from [docs/brand/colours.md](../docs/brand/colours.md). The design is in `docs/design/app-redesign/`.
- Each Earth Card design is one file in `lib/src/cards/` and one line in `card_designs.dart`. The database keeps its own list of allowed designs.
- The app icon is made from the pictures in `assets/icon/`. How to make it again is written in `pubspec.yaml`.

## Build the APK
From the `mobile` folder, in Windows PowerShell:
```
powershell -NoProfile -ExecutionPolicy Bypass -File scripts\build_apk.ps1
```
- The APK to install is `dist\anchorclub-android.apk`. A copy with the version in its name and a `.sha256` checksum for each are next to it.
- Before building changed code, raise `version` in `pubspec.yaml` and add a `CHANGELOG.md` entry. The script stops if that version was already built.
- Without our own key the APK is signed with the debug key, for testing only. `scripts\make_key.ps1` makes the key, once ([why](../docs/first-member-app.md)).
- **For Google Play:** add `-Bundle` to the same command. It makes `dist\anchorclub-android.aab`, and only with our own key ([steps](../docs/google-play/2-step-by-step.md)).
- **Store pictures:** `flutter test tool/store_pictures_test.dart` makes them again from the real screens with made-up members.
- **iPhone:** [docs/iphone.md](../docs/iphone.md). It needs a Mac.
- This project uses the Flutter version in `.fvmrc` (installed with FVM) and its own Java, Android SDK and caches in `%USERPROFILE%\develop\anchorclub-android`. Other projects are not changed.
- The address and publishable key come from `.env.production` in the repository root.
