# Chat's screens in the phone app (stage 14)

**What it is:** what a member sees and taps. It stands on [the phone's store](chat-phone.md) and follows the [mockup](design/chat/mockup.html).
**Built and tested on 26 December 2026,** app 0.10.0, not on a real phone. Rule numbers (D15, F13) are those of [chat.md](chat.md).

**Since app 0.20.0** chat has its own bottom menu, and the gear and the buttons on top are gone: [chat-menu.md](chat-menu.md).

## The screens

```
Chat tab ──► a group ──► Group info ──► a person (registered name, card number, Staff mark)
   │            │             └──► change, add people, leave, close, open again
   │            └──► a message: reply, copy, who has read it, delete for me, delete for everyone
   ├──► Open a group (staff with "Open chat groups")
   └──► Chat settings: notice, lock, phones
Me ──► Log out: keep the chats or remove them · Log out everywhere
```

Chat shows for a member with the permission "Use chat". The club turns it off for everybody in Settings > Features. Then the bar and Home are as before,
and the chats stay on the phone.

## Logic and flow check

| Found while building | Done |
|---|---|
| The app shows nothing until the server answers, so chats couldn't be read without a connection | The Chat tab opens from the phone alone. The other tabs still wait |
| "Log out everywhere" would have ended this login first. Without a connection the lost phone would have stayed logged in | The others end first. If that fails, nothing changes and the app says so |
| Going to the end at each new message moves the text away from somebody who reads further up | New messages wait below with a number, and count as unread until they are seen |
| A chat on the screen while the lock is shut would mark messages as read | Read means: it stood on an open screen |
| Someone could take another person's display name | A line in each group says "Bob is called Gallen now". The Staff mark comes from the server, and the registered name is one tap away |
| A phone whose screen lock was taken away could never open locked chats | Then it opens without asking. When the phone gives no clear answer, it stays shut |
| The new bar was planned for stage 17 | It changes by itself with the switch, so nothing is left to do then |

## Decisions, with the reason

| Decided | Why |
|---|---|
| The lock is off until the member turns it on | Not every phone has one, and asking each time isn't what everybody wants. It asks again after one minute away |
| "Helper" (item 40) is left out | No flow or screen uses it |
| "Who has read it" loads when you tap it | R11. Live ticks for 50 people would be 50 times the traffic |
| A long message is refused, not cut | Nobody should find out later that half is missing |
| A group's picture is a letter on one of five colours | Pictures come with photos (stage 18). The colours are in the [club's list](brand/colours.md) already |
| The list of running apps can show the last screen, chat too | Hiding it would also stop screenshots of the whole app. Can be added when you want it |

## Tests

| What | Where | Result on 26 December 2026 |
|---|---|---|
| Each screen and flow above, on a stand-in server | `mobile/test/chat_screens_test.dart` | 32 of 32 |
| Small phone, large text, size of buttons, contrast, names for screen readers | the same file | Pass |
| Speed: a group with 10,000 messages opens; 100 waiting messages come in | the same file | 50 ms and 145 ms on a computer. The goals are 300 ms and 2 s on a phone |

**Not tested:** a real phone: fingerprint and face, the keyboard, the speed there. An Android build wasn't made (no APK until you ask), so the first APK
also tests the changed Android files (`MainActivity`, `styles.xml`).
