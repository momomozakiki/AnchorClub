# The iPhone app (stage 23)

**Prepared on 26 December 2026, not built.** An iPhone app can only be built on a Mac, and only with a paid Apple account it reaches members. So the code
below was read and checked as far as it goes without a Mac, and has never run on an iPhone.

## What is ready in the code
| What | Where |
|---|---|
| The same app: nearly all of its code is shared with Android and tested | `mobile/lib` |
| Chats stay out of iCloud and computer backups, and can be written while the screen is locked | `ios/Runner/AppDelegate.swift`, `lib/src/chat/phone_folder.dart` |
| The key that opens the chats stays on the phone, also not in a backup | `lib/src/chat/chat_box.dart` |
| Alerts through Apple: "New message", one for each chat, never the words | `supabase/functions/chat-alert`, `AppDelegate.swift` |
| Without the club's Firebase file the app runs without alerts | `lib/src/chat/phone_alerts.dart` |
| The words iPhones show before camera, photos, microphone and Face ID | `ios/Runner/Info.plist` |
| Apple's list of what the app collects and uses | `ios/Runner/PrivacyInfo.xcprivacy` |
| Delete my account, report, block, chat rules: Apple asks for all four | [close-account.md](close-account.md), [chat-care.md](chat-care.md) |
| Voice messages in a form that both kinds of phone play | [chat-voice.md](chat-voice.md) |

## What only you can do
| What | Costs |
|---|---|
| **Apple Developer account,** in the name of who owns the club's system | US$99 a year |
| **A Mac, or a paid service that builds on one** | a Mac, or the service's price |
| **An iPhone to test on** | - |

Until then iPhone members use the website: Safari > Share > Add to Home Screen. The website's page `#app` says so. Chat needs the app.

## The steps, when you have them
1. Mac: install Xcode and Flutter 3.50.4 (`mobile/.fvmrc` names it). In `mobile`: `flutter pub get`, then open `ios/Runner.xcworkspace`.
2. Runner > Signing & Capabilities: choose your team. The app's id is `club.anchorclub.anchorclubMobile`. It can't change after the first upload.
3. Alerts: **+ Capability > Push Notifications**. Firebase: add an iPhone app with that id, download `GoogleService-Info.plist`, add it to Runner
   (it is in `.gitignore`), and upload Apple's push key to Firebase > Cloud Messaging.
4. Supabase: publish the function `chat-alert` again, if it was published before 26 December 2026.
5. `flutter build ipa --release` with the same two settings as the Android build (`mobile/README.md`). Upload it with Xcode, test it with TestFlight.
6. App Store Connect asks about encryption. The facts: the app locks chats on the phone and files on their way with standard methods (ChaCha20, AES).
7. The store page: words from [google-play/5-store-page.md](google-play/5-store-page.md). Apple wants its own picture sizes; `mobile/tool/store_pictures_test.dart`
   makes them after its size is changed. The login for the reviewer is the same as for [Google](google-play/4-forms.md#sign-in-details-for-the-reviewer).

## What to test on a real iPhone
- [ ] Log in, points, both QR directions with an Android phone, Face ID for the points PIN and the chat lock.
- [ ] Chat with an Android phone: words, photo from the picker and the camera, document, voice in both directions, played from the middle.
- [ ] Lock the screen while messages arrive. Unlock: all there, once.
- [ ] A phone call during a recording: what was said is kept.
- [ ] An alert while the app is closed. A tap opens the right chat.
- [ ] Settings > your name > iCloud > Backups: the app's backup stays small after 50 photos in chat.
- [ ] Install the next version over it: still logged in, chats still there.

**The stage is done** when these pass. Tests of stages 13 and 16 on an iPhone belong to it too.
