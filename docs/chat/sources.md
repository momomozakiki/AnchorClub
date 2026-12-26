# Sources

All read on 25 December 2026. Prices and limits change: read them again before you rely on one.

**The phone's store**
- SQLite: [write-ahead log](https://www.sqlite.org/wal.html), [how a database gets damaged](https://www.sqlite.org/howtocorrupt.html),
  [files inside or outside](https://www.sqlite.org/intern-v-extern-blob.html) (a test from 2011 on a PC)
- drift: [locking the database](https://drift.simonbinder.eu/docs/platforms/encryption/), [testing upgrades](https://drift.simonbinder.eu/migrations/tests/)
- Flutter: [offline first](https://docs.flutter.dev/app-architecture/design-patterns/offline-first)
- Android: [app folder](https://developer.android.com/training/data-storage/app-specific), [automatic backup](https://developer.android.com/identity/data/autobackup)
- Apple: [app folder](https://developer.apple.com/library/archive/documentation/FileManagement/Conceptual/FileSystemProgrammingGuide/FileSystemOverview/FileSystemOverview.html)
- Browsers: [storage limits](https://developer.mozilla.org/docs/Web/API/Storage_API/Storage_quotas_and_eviction_criteria), [folders from a website](https://caniuse.com/mdn-api_window_showdirectorypicker)

**Voice**
- Android: [sound formats](https://developer.android.com/media/platform/supported-formats), [sharing the microphone](https://developer.android.com/media/platform/sharing-audio-input)
- Apple: [interruptions](https://developer.apple.com/documentation/avfaudio/handling-audio-interruptions). That sound from before a call can be lost is one developer's
  [report in Apple's forum](https://developer.apple.com/forums/thread/781778), not Apple's own statement
- Flutter packages: [record](https://pub.dev/packages/record), [just_audio](https://pub.dev/packages/just_audio)
- [WhatsApp's voice message features](https://blog.whatsapp.com/making-voice-messages-better)

**Server**
- Supabase: [live limits](https://supabase.com/docs/guides/realtime/limits), [live messages](https://supabase.com/docs/guides/realtime/broadcast),
  [who may listen](https://supabase.com/docs/guides/realtime/authorization), [download limits](https://supabase.com/docs/guides/platform/manage-your-usage/egress),
  [deleting stored files](https://supabase.com/docs/guides/storage/management/delete-objects), [signing out](https://supabase.com/docs/guides/auth/signout),
  [copying a project](https://supabase.com/docs/guides/platform/clone-project), [regions](https://supabase.com/docs/guides/platform/regions), [prices](https://supabase.com/pricing)
- [Singapore to Ireland, 174.86 ms](https://www.economize.cloud/resources/aws/latency/ap-southeast-1-vs-eu-west-1/), a published figure, not measured here
- [Slack's outage of 22 February 2022](https://slack.engineering/slacks-incident-on-2-22-22/)

**Other chat apps**
- WhatsApp: [privacy policy](https://www.whatsapp.com/legal/privacy-policy), [editing](https://blog.whatsapp.com/now-you-can-edit-your-whatsapp-messages),
  [locked backups](https://engineering.fb.com/2021/09/10/security/whatsapp-e2ee-backups/). Several of its help pages couldn't be opened by a tool
- Telegram: [updates](https://core.telegram.org/api/updates), [sending](https://core.telegram.org/method/messages.sendMessage), [questions](https://telegram.org/faq)
- Signal: [ticks](https://support.signal.org/hc/en-us/articles/360007320751-How-do-I-know-if-my-message-was-delivered-or-read), [linked devices](https://support.signal.org/hc/en-us/articles/360007320551-Linked-Devices),
  [delete for everyone](https://support.signal.org/hc/en-us/articles/360050426432-Delete-for-everyone)
- [Matrix](https://spec.matrix.org/latest/client-server-api/), [Zulip](https://dokk.org/documentation/zulip/8.1/_sources/subsystems/sending-messages.md.txt)

**Safety, stores and law**
- [What people want from reporting](https://arxiv.org/html/2306.10478v1), [why "already uploaded" can leak](https://eprint.iacr.org/2016/977)
- [Google Play, content from members](https://support.google.com/googleplay/android-developer/answer/9876937?hl=en), [Apple's review rules](https://developer.apple.com/app-store/review/guidelines/), 1.2
- [Singapore, keeping personal data](https://www.pdpc.gov.sg/-/media/Files/PDPC/PDF-Files/Advisory-Guidelines/AG-on-Key-Concepts/Chapter-18-9-Oct-2019.pdf), section 25
- [Malaysia, Act 709](https://miea.com.my/sites/default/files/webmaster/Personal%20Data%20Protection%20Act%202010%20Act%20709_15Jun2016.pdf), section 10, a copy, not the official site

**Backup later**
- Google Drive: [the app's hidden folder](https://developers.google.com/workspace/drive/api/guides/appdata), [permissions](https://developers.google.com/workspace/drive/api/guides/api-specific-auth)
