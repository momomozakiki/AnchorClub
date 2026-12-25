# How other chat apps do it

Compared on 25 December 2026. Links are in [sources.md](sources.md).

| Question | Others | AnchorClub |
|---|---|---|
| Where messages live | WhatsApp: on the phones; it says undelivered messages wait up to 30 days on its servers. Telegram: on its servers | On the phones. They wait 30 days at most |
| Files | WhatsApp keeps media for a while on its servers to make forwarding quicker | Waits 14 days at most. Forwarding sends it again |
| The same file many times | The owner's complaint about WhatsApp and others: too many copies of the same picture (not checked here) | One copy per phone, named by its print |
| Same message sent twice on a bad connection | Telegram and Matrix: the phone gives each message an id | The same (R1), and the id is remembered after the words are gone (R2) |
| Order | Telegram and Zulip: the server numbers messages | The same (R3) |
| Catching up | Telegram: a counter for each chat, the app asks for the difference | The same, all chats in one question |
| Your message on the screen at once | Zulip shows it first and matches it to the server's copy later | The same |
| Where a message is | Signal: sending, sent, delivered, read. Telegram: sent and read | Waiting, sent, received by all, seen |
| Delete for everyone | Signal: 24 hours | Up to 12 months, words only. The file stays with those who have it |
| Edit | WhatsApp: 15 minutes, marked | The same, later: see [../roadmap.md](../roadmap.md) |
| Second device | Signal: linked devices get a copy of new messages | Two phones, each from the day it is added |
| Voice messages | WhatsApp: listen before sending, pause a recording, 1.5x and 2x, play while in another chat | Listen before sending, 1.5x and 2x. A recording is never continued after a stop, and playing outside the chat comes later |
| Reports | WhatsApp sends the reported message and a few before it | Up to 5 before and after, checked against a fingerprint |
| Many phones coming back at once | Slack's outage of 22 February 2022 | Wait longer after each failed try, plus a random part |
| Backup | WhatsApp: Google account or iCloud, with a password or a 64-digit key | None at first. See [backup-later.md](backup-later.md) |

**Later, if members ask:** reactions, polls, search inside old messages, a warning before sending a 6-digit number that may be a PIN, "typing" (it uses many
live messages). **Not planned:** calls, stories, public join links, bots. **Not until a lawyer has checked:** sending points inside a chat.
