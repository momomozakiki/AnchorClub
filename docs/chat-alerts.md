# Alerts for chat (stage 16)

**What it is:** a phone shows **"New message"** while the app is closed. Never the words, never who wrote.
**Built and tested on 26 December 2026 up to Google's door. Live on the server since that day.** Database step 025, the function `chat-alert`, app 0.12.0. Android only: iPhone comes with [stage 23](roadmap.md#stage-23-iphone-app).
**It waits for one thing that only you can do:** a Firebase project. Until then nothing of it shows, and chat works without it.

## What you do

About 15 minutes, on a computer. It is free ("Spark" plan, no card).

1. Open **console.firebase.google.com** with the club's Google account. **Create a project.** Google Analytics: **off**.
2. **Add app > Android.** Package name: `club.anchorclub.anchorclub_mobile`. Skip the other steps there.
3. Download **google-services.json**. On your PC, put it in `mobile\android\app\`. It isn't secret, but it stays out of the repository. The next APK then has alerts; the build says so.
4. **Project settings > Service accounts > Generate new private key.** A second file downloads. **This one is secret, like a password:** don't send it to anybody, also not in a chat.
5. In Supabase (`anchorclub-sg`): **Edge Functions > Secrets > Add.** Name `FCM_SERVICE_ACCOUNT`, value: everything in that file. Then delete the file.
6. On the website: **Chat > Settings > Alerts on phones > Check.** It must say that the key works.
7. Try it: two phones, turn alerts on in one, close its app, write from the other.

## How it goes

```
A message is saved ──► the database notes which phones should hear of it, and knocks
                                            │
Google shows "New message" ◄── Google ◄── the function chat-alert asks which phones, and tells Google
```

| Google gets | Google doesn't get |
|---|---|
| "New message", the app's number at Google, the group's random id (for the tap) | Words, names, phone numbers, the group's name, who wrote |

**Who is told:** everybody in the group, on both their phones, who turned alerts on.
**Who isn't:** the sender; who blocked the sender; who left, logged out or may not use chat; whose app is open and has the message already.
**How often:** not again within a minute while "New message" from that group is still unread.

## Logic and flow check

| Found | Done |
|---|---|
| Google changed its way of numbering phones; the older one is on its way out | The new one is used from the start ("Firebase installation ID") |
| Two people use one phone: the second would get the first one's alerts | A number belongs to who uses the app now. At log out Google forgets it |
| The function has to be open, because the database knocks without a login | A stranger who knocks changes nothing: only what is due goes out, once. Tested with 40 knocks |
| Steps 023 and 024 give every function called `chat_...` to members when they run again | The sender's functions have other names. Tested |
| Google is slow or away | The message is saved first and never waits. Alerts are tried again for a minute, then with the next message, and dropped after an hour |
| A tap could close a half filled top-up or payment | The chat opens on top of it. Back goes to where the member was |
| "New message" still shows after the member opened the app | It is cleared when the app opens |

## Decisions, with the reason

| Decided | Why |
|---|---|
| Each member turns alerts on. The app offers it once, when they have a group | Android asks only once or twice. A "no" at the first start would be for ever |
| The app asks Google for a number only after that | Nobody who doesn't want alerts is known there |
| Google's file is optional in the build | You can build an APK today |
| Blocking counts here too | A blocked person shouldn't make the phone ring |
| No list of failed alerts, only the last trouble | Enough to see why nothing rings, and nothing about members |

## Tests

| What | Where | Result on 26 December 2026 |
|---|---|---|
| Database, Supabase's own tool that calls out, the function itself, and a made-up Google that checks the signature: who is told, what is sent, busy, refused, away, a stranger, 200 phones at once, running it again, the way back | `supabase/tests/run_chat_alert_tests.sh` | 51 of 51. From "sent" to Google well under a second |
| The app: offer, switch, phone says no, taps, lock, two members | `mobile/test/chat_screens_test.dart` | 10 of 10 |

**Not tested:** the real Google, a real phone, and the Android build itself (no APK was asked for, and Android's tools can't be reached from where this was built).
**The proof is still open:** a closed app shows "New message" in under a minute. Step 7 above is that test.

## Putting it live

Part of the one go-live: [go-live-stages.md](go-live-stages.md). By itself, after 024:

1. SQL Editor > paste `supabase/migrations/025_chat_alerts.sql` > **Run**. Six lines must say `OK`. "Not set up yet" is right at this point.
2. Edge Functions > **Deploy a new function** > name `chat-alert` > paste `supabase/functions/chat-alert/index.ts` > **turn "Verify JWT" off** > Deploy.

Steps 1 and 2 may be done long before Firebase.

**The way back:** turn off **Chat alerts** under Settings > Features. Or `supabase/undo/025_chat_alerts.sql`, before the undo of 024.
