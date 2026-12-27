# Chat: the decisions, in order

All on 25 December 2026, Malaysia time. A later line wins over an earlier one. D numbers are those in [../chat.md](../chat.md).

| Time | The owner decided | Why, or what followed |
|---|---|---|
| about 10:30 | A chat like WhatsApp or Telegram, planned first, on its own branch | |
| about 10:30 | Admins open groups | D1. Someone answers for each group |
| 10:39 | Yes to five picks: no member to member chat at first; only admins open groups; admins read only their groups and reported messages; messages go after 12 months; website first | D1, D2. The last two were replaced later the same day |
| 11:39 | Keep the plan on its branch. The Claude on the owner's PC builds it later, on the owner's own new design | Don't build here. The plan has since been merged into `feat/app-redesign` |
| 11:44 | The look isn't part of this plan. Improve security and connection speed too | Sections 7 and 11 |
| 11:48 | One folder for each person's images and documents. Sending on points to the same file, never a second copy | D4. Too many copies is what annoys people in other chats |
| 11:50 | Deleting removes the pointer, not the file. Files are never cleaned up automatically | D5 |
| 11:52 | An admin can fully remove any image or document, harmful or not | D6 |
| 11:54 | No image or document stays on the server. Each phone keeps them in the app's own folder. The same for messages | D3. It replaces "12 months on the server" and leads to "phone app first" (D10) |
| 12:29 | Replan from these decisions, then check logic and flows again | Version 3. SQLite for messages and pointers, the folder for full files |
| 12:31 | Asked if the server still has to keep anything. Told: only until every phone has it, 30 days for words and 14 for files. No objection since | D11, agreed later the same day |
| 12:33 | Voice messages, 2 minutes at most | D7. The first version of the plan had left them for later |
| 13:32 | Accept that a lost phone means lost chats for now. A backup to Google Drive is a future plan | D8. See [backup-later.md](backup-later.md) |
| 21:38 | Approved the clickable mockup. Chat takes the Top up place in the bottom bar, and Top up becomes a Home tile | D14. The mockup is [../design/chat/mockup.html](../design/chat/mockup.html). It shows the registered name; the next line changes that |
| after 21:38 | Chat shows the display name each member chose. A tap on the person also shows the registered name | D15. It replaces the suggestion to show only the registered name |
| after 21:38 | Yes to: phone app first and no calls; 30 and 14 days waiting and 12 months of facts; a copy of a reported message | D9 to D13 |
| after 21:38 | An APK file first, Google Play after. The database moves to a new project in Singapore before members get the app | [../roadmap.md](../roadmap.md) |
| 27 December, 23:05 | Chat gets its own bottom menu: Chat, Members, Settings, Report, Home at the far right. Three dots like WhatsApp instead of the buttons on top | [../chat-menu.md](../chat-menu.md). D14's bar stays outside chat |
| 27 December, 23:14 | "Yes, all members": members write to each other | It replaces the first part of 10:39 (D1). Database step 033 |

## Ideas that were tried and dropped

| Idea | Why it was dropped |
|---|---|
| Messages kept on the server, phones hold a copy | Against D3. Its rules and tests are kept in [checks.md](checks.md), section 7, in case the owner changes this |
| Files stored once on the server, for everyone | Against D3, and it would tell people what others hold |
| Files deleted from phones after 30 days | Against D5 |
| No waiting copy at all, phone to phone | Both phones must be open at the same moment: 41% of files would never arrive in 30 days |
| A phone that sleeps for long loses its place | It lost messages that were only days old. The limit now counts from each message |
| One live channel for each chat | Someone just removed keeps hearing it until the login renews. One channel for each person instead |
| "Seen" ticks sent live in groups | One message to 50 people would become about 2,500 live messages |
| Images inside SQLite | Slower above about 100 KB, and every safety copy would copy them all again |
| Recording as `.m4a` | A recording cut off by a crash can't be opened |
| Moving a recording into the folder at Send | A crash at that moment lost it from its chat. It is copied instead |
