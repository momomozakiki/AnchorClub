# Photos and documents in chat (stage 18)

Built on 26 December 2026 on `claude/stage-18-photos-documents-vcbuyx`, on top of stage 17: database step 028, a private storage place
`chat-files`, app 0.14.0, and a few lines on the website's report page. The plan is [chat.md](chat.md), sections 5, 7, 9 and F7.

## What members get
- The paper clip in a chat: a photo from the phone, a new photo, or a document. It is shown once more before it goes, with room for words.
- A photo shows small at once and sharp when it has arrived. A tap opens it on the whole screen. A document opens in the phone's own app for it.
- **One copy.** The same file in six chats is one file on each phone. Send on makes a second message, never a second file.
- **My files** in Chat settings: every photo and document on this phone, where it is used, and "Erase from this phone".
- A file that isn't on the phone any more can be asked for again. The sender's phone brings it, if it still has it.
- Staff who run a group can give it a picture.

## What staff get
- A reported photo or document comes with the report. Staff look at it in the app. It isn't kept on their phone.
- **Remove this file everywhere**, with a reason: every phone erases it the next time it connects, in every chat. "Nobody can send it again" is on at first.
  It can't reach a phone that stays offline, a copy that somebody saved outside the app, or the same photo with one dot changed.

## How it works, in short
1. The sender's phone makes the file ready, saves it in its own folder, and locks it with a new key for this one message.
2. The locked file goes to the club's storage. Then the message goes, with the key. Nobody can fetch a file before its message was sent.
3. Each phone fetches it, opens it, checks that it is exactly the file that was sent, saves it, and says "here".
4. When every phone has said so, or after 14 days, the storage is told to throw it away. **The club keeps no files.**

## Decisions
| Decision | Why |
|---|---|
| Item 46, not answered yet, so the suggested limits: photo 1 MB, document 10 MB, 30 a day, "Erase from this phone", small preview up to 10 KB | They fit the free plan and a normal phone. The numbers stand in one database function, `_chat_file_rule` |
| JPEG, PNG, WebP, PDF, Word, Excel, PowerPoint, plain text and CSV. No old .doc, .xls, .ppt, no macros, programs, archives or web pages | Those can carry programs. The phone reads the kind from the bytes and never believes the name. The server can't look into a locked file, so the receiving phone checks again |
| A photo is at most 1,600 px on its longest side, and without notes | A photo from a phone says where it was taken |
| Documents over 2 MB wait for a tap, also on Wi-Fi | Knowing whether it is Wi-Fi needs one more package and tells little: many people share a connection from another phone |
| Free space isn't measured. When saving fails the app says that the phone is full, and the file waits on the server | A number from the phone can be wrong a second later. The save itself is the honest test |
| Files travel beside the words | A large photo never holds up a message |
| Phones throw away what nobody needs, through Supabase's own storage door | Then no program has to run on the server. The database says which ones, and refuses everything else |
| The key and the place stand on the server's own line, not in the message | The key goes when the file goes |
| Group pictures are 192 px and travel like a message. The server keeps none | Rule D3. When people are added the app sends the picture once more, without a line |
| Files of somebody I blocked aren't fetched | I don't want to see them. After unblocking they can be asked for |
| Documents are opened by the phone's own app, which may only read them | The app can't show Word files itself |
| The app asks for no permission to look at photos | The phone's own picker hands over only what was chosen. A package wanted that permission; it is taken out |

## Putting it live
Part of the go-live from step 026 on: [go-live-chat-files.md](go-live-chat-files.md). Step 028 makes the storage place and its rules by itself.
- **Switch:** Settings > Features > Photos and documents. It starts on. An app before 0.14.0 keeps what it gets and says "Update the app to see this";
  after the update the photo or document can be opened.
- **Check:** `supabase/migrations/028_chat_files.sql` ends with lines that must all say OK.
- **Way back:** `supabase/undo/028_chat_files.sql`. Files on phones stay. Empty the storage place `chat-files` first, in Supabase under Storage.
- **Room:** the free plan has 1 GB of storage. A file stays there only until every phone has it.

## The proof
- `supabase/tests/run_chat_file_tests.sh`: 94 checks with Supabase's own storage program, on a throwaway database.
- `mobile/test/chat_files_test.dart`: 30 tests. Killed at every step of saving, sending, erasing and removing; every answer lost, before and after; an upgrade
  from the chats of app 0.12.0; and 60 random stories with three phones, about 490 kills and 700 lost answers. In the end every phone had what
  it should, the folder and the notes said the same, and the server kept nothing.
- `mobile/test/chat_file_screens_test.dart`: every new screen, also on a small phone with large text and for screen readers.
- `supabase/tests/run_chat_app_tests.sh`: the app's own code with the real server and storage: a photo of 200 KB was on both other phones in
  0.4 seconds on one computer.
- **Not tested:** real phones: the pickers, the camera, other apps opening a document, a full phone, a slow connection.
