# Voice messages in chat (stage 19)

Built on 26 December 2026 on `claude/stage-19-voice-messages`, on top of stage 18: database step 029 and app 0.15.0. The plan is
[chat.md](chat.md), section 8.

## What members get
- An empty message box shows a microphone. Tap, speak, and tap Send, or tap Stop and listen first. **2 minutes at most** (the owner's choice).
- In the last 10 seconds the time turns red and counts down. At 2 minutes the recording stops and waits for Send.
- A call, another app, a dark screen, leaving the app or a crash stops the recording. **What was said is kept** and waits in its chat.
  It is never sent by itself and never goes on in the same recording.
- Play, pause, go to any place, 1x, 1.5x, 2x. One sound at a time. It remembers the place. A red dot shows what I haven't played yet. Only my
  phone knows that; the sender sees "read", as for any message.

## What staff get
- A reported voice message comes with the report. Staff listen to it there. It isn't kept on their phone.
- Nobody can read a voice message later, so closing the report asks "What was heard, and what was done?".

## Decisions
| Decision | Why |
|---|---|
| Item 48, not answered yet, so the suggested limits: 60 a day, 1 MB, arrives by itself also on mobile data | One minute is about 250 KB. The numbers stand in one database function, `_chat_file_rule` |
| Sound as AAC in small frames (`.aac`), one channel, 24 kHz, 32 kbit a second | Cut off anywhere it still plays to its last whole frame. Android and iPhone both record and play it |
| The length is counted in frames, on the sender's phone and again on each receiver's | A clock is wrong when the phone is busy, and a changed app could lie |
| A recording has its message id from the first second | A crash while sending can't send it twice |
| The recording is copied into the chat's files and removed after the message is saved | Moving it lost it in 13% of the trial runs |
| The list of unsent recordings is the folder itself, not a table | A lost database can't lose a recording |
| Silence isn't refused. The app says "No sound was heard. Listen to it before you send it" | Some phones report no loudness at all, and then nobody could send |
| Playing through the earpiece when the phone is held to the ear isn't built | It needs one more package. The speaker, headphones and Bluetooth work |
| Leaving the app pauses the sound | Playing on in the background is item 54, later |
| Four packages were added: `record`, `just_audio`, `audio_session`, `wakelock_plus` | All widely used. The last one keeps the screen on while somebody speaks, or it goes dark after half a minute |

## Putting it live
Part of the go-live from step 026 on: [go-live-chat-files.md](go-live-chat-files.md).
- **Switch:** Settings > Features > Voice messages in chat. It starts on. An app before 0.15.0 keeps the message and says "Update the app to see this".
- **Check:** `supabase/migrations/029_chat_voice.sql` ends with lines that must all say OK. **Way back:** `supabase/undo/029_chat_voice.sql`.

## The proof
- `supabase/tests/run_chat_voice_tests.sh`: 23 checks with Supabase's own storage.
- `mobile/test/chat_voice_test.dart`: 18 tests. A call at every second of a 2 minute recording; a crash at 200 random places; killed at every step of
  Send: never lost and never sent twice; the database lost; every screen, also on a small phone with large text.
- Real sound made on the computer (121 seconds, cut at 2 minutes by the app's own counter: 2,812 frames) plays without an error.
- `supabase/tests/run_chat_app_tests.sh`: the app's own code with the real server.
- **Not tested:** a real microphone, a real call, how it sounds, and playing between Android and iPhone.
