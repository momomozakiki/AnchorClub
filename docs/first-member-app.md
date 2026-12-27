# The first member version of the phone app (stage 11)

Built on 26 December 2026 on `claude/stage-11-first-member-app`: database step 026, the page "Get the phone app", the update notice in the app,
the club's own signing key, a backup that was put back, and a new privacy notice. The APK itself is made only when the owner asks.

## What members see
- **Website, `#app`:** the newest version, how to install it, and what is new. The link in the footer shows only while there is an app to get.
- **App, Home and Me:** "There is a newer app" with a button to that page. It always says to install over the old app, because removing
  the app also removes the chats.
- **App at the start:** when staff say that a version is too old, a page asks for the update first. "Go on this time" always works.
- **Turn it off:** Settings > Features > Phone app page.

## The version for members, on the PC
In Windows PowerShell. The tools are those of the earlier builds (`mobile/README.md`).

1. The newest code, in a folder of its own: `git clone https://github.com/momomozakiki/AnchorClub.git anchorclub-members`, then `cd anchorclub-members\mobile`.
2. **Once, ever:** `powershell -NoProfile -ExecutionPolicy Bypass -File scripts\make_key.ps1`. It makes `%USERPROFILE%\develop\anchorclub-key` with two files:
   the key and its password.
3. Copy that whole folder to **two safe places** away from the PC, such as two USB sticks in different houses. Not to GitHub, a chat or an email.
   Without it no phone can take an update any more, and whoever has it can make an app that passes for ours.
4. `powershell -NoProfile -ExecutionPolicy Bypass -File scripts\build_apk.ps1`. It must show `CN=AnchorClub`. A yellow line "signed with the Android debug key"
   means that it didn't find the key: don't give that file to members.
   The fingerprint of our key (not secret; `apksigner verify --print-certs` shows it) must be the same for every version, or phones refuse the update:
   `fe82f055dbd8b45fef24e05d5f051f87250f7070e24fb42c6f12f4bb4ad82b30`
5. The app is `dist\anchorclub-android.apk`. The script prints its SHA-256 for the website.

## What staff do for each new version
1. Build it (steps 1, 4 and 5 above) and upload the APK, for example as a release on GitHub. That costs nothing.
2. Website > Settings > Phone app: version, number (after the plus sign), link, SHA-256 (the build prints it), what is new. Save.
3. Only after a serious mistake in an old version: raise "Oldest number that is still fine".

## The owner's list
| What | How | Costs |
|---|---|---|
| Make the signing key, once, before the first member gets the app | PowerShell in `mobile`: `.\scripts\make_key.ps1`. Then copy the folder it names to a second safe place | nothing |
| Paid database plan | Supabase > Billing > Pro. It brings a backup every day and stops the pause after a quiet week | US$25 a month |
| Leaked-password check | After that: Supabase > Authentication > Passwords > "Prevent use of leaked passwords" | in the plan |
| About 5 people who try it first, then a normal phone in Singapore | Install, log in, then install the next version over it: still logged in, chats still there | nothing |

A phone with a test app that was signed with the debug key must remove it once before the first real version. No member has one.

## A backup of your own
The free plan has no backup. `supabase/backup/save.sh` saves everything into one file and only reads. It needs the database password, so the owner
runs it: Supabase > Connect shows the address. The file holds members' details, so keep it as safe as the signing key.
`supabase/backup/put_back.sh` puts it into a new, empty project, all or nothing, and checks that the points add up.

**Proof:** `supabase/tests/run_backup_tests.sh` fills a project, saves it, removes it and puts it into a new one. Everybody logs in with the same
password, all 52 tables have the same rows, every balance is the sum of its movements, and points move on. Passed on 26 December 2026.

## Decisions
| Decision | Why |
|---|---|
| "Too old" can always be passed | One wrong number typed on the website would lock everybody out of their points and chats |
| The app opens the website's page, not the file | The page says how to install and not to remove the old app, and it works for a store link later |
| The website's address is in the database | After a move the app follows without a new version |
| The number can't go down | A phone with 14 never installs 13 |
| Whoever may turn features on or off may change this | A new permission for one page would only make the Permissions page longer |
| No "Template" line in the privacy notice any more | The notice now says what the website, the app and chat really do. A test checks that it names them |

## Tests
`supabase/tests/run_phone_app_tests.sh` (33), `run_backup_tests.sh` (12), `tests/phoneApp.test.ts`, `mobile/test/app_version_test.dart`.

**The app itself, 26 December 2026.** Made on GitHub's computers, because Android's tools can't be reached from where this was written:
- `windows-scripts.yml`: both PowerShell scripts, on Windows with a throwaway key. The app is signed `CN=AnchorClub`, and a second key is refused.
- `test-apk.yml`: the test APK of 0.19.0. It opens, logged out, on made-up phones with Android 10 and 15.
- `try-app.yml` (`supabase/tests/run_phone_try.sh`): the same code against a throwaway project, used like a member would. **Android 15: 25 of 25**: log in,
  chat rules, write and get an answer, closed right after Send, written without a connection, a voice message, a call during a recording, a photo,
  Receive, the camera page. With Flutter's older way of drawing, because the newer one crashes the made-up phone's own graphics.
  The app as it is passed on Android 10 up to the photo.

**On the owner's own phone, 27 December 2026:** 0.19.1 installed after the test app was removed, and login worked.

**Not tested:** a real camera and microphone, points between two phones, and an install over an older version with chats in it.

## The way back
`supabase/undo/026_phone_app.sql`. The app then says nothing about new versions, and the website page says that there is no app.
