# A backup to Google Drive, for later

**Decided as a future plan, not designed.** The first version has no backup: a lost phone means lost chats. This file says why the first version must keep
a few things true (section 13 of [../chat.md](../chat.md)), and what has to be decided when the backup's turn comes.

## Why it can be added without a rebuild

| Kept true in the first version | What it gives the backup |
|---|---|
| `copy.db` and `files/` are the whole chat | A backup is one database file and a folder. Nothing else to hunt for |
| `copy.db` is made by SQLite itself, once a day | It is always whole. Copying the open `chat.db` could give a broken one |
| A file's name is its print | Files never change, so each is sent once. A restored file can be checked by its name |
| The phone's key never leaves the phone | The backup locks its own copy with its own key. The first version's key can stay simple |
| The phone's id is a random number in the database | A new phone can say "I replace that one" and get what still waits for it, up to 30 days |
| A phone asks from its own numbers | A copy from last week catches up like a phone that was off for a week. Its gap is shown (R6) |
| Removals and delete marks are pulled by number | Something the club removed, or a sender deleted, after the backup goes again at the first contact |
| A file can be `missing` | Chats can open first, and files come back one by one |
| Upgrades work on an old copy | A backup from an older app can be opened |

## What Google Drive offers (read on 25 December 2026)

- A hidden folder for each app, `appDataFolder`. Only the app can open it, and the member doesn't see it in Drive.
- It asks for the permission `drive.appdata`, which Google calls non-sensitive, so the app needs only Google's basic check.
- **Trap:** Google deletes that folder when the member removes the app from their Drive. Files in it can't be shared or put in the bin.
- It needs a Google Cloud project, best in the client's name, and members who have a Google account.

## To decide then

1. **iPhone members:** Google Drive too, with a Google login, or iCloud? The owner named only Google Drive.
2. **The key.** A password the member chooses, or a long number they keep. If it is lost, the backup is lost: the club must not hold a copy. WhatsApp offers
   both a password and a 64-digit key.
3. **Which files.** All, or without the large ones. About 0.7 GB a year for photos and documents in the made-up club, and up to 1.2 GB more with 20 voice
   messages a day. It would use the member's own storage: check this with Google's pages.
4. **When.** Wi-Fi only, while charging, how often. The member sees the time of the last good backup.
5. **A full removal by an admin** reaches the backup only at that phone's next backup. A restored phone must pull removals before it shows a file.
6. **One phone writes the backup** when a member has two.

## Tests it must pass

A backup stopped at every step; a backup from every older app version; a restore with half of the files; a wrong password; a file the club removed after the
backup; a restore while the lost phone comes back online.
