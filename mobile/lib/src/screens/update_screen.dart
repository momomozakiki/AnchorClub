import 'package:material_ui/material_ui.dart';

import '../app_scope.dart';
import '../app_version.dart';
import '../news_links.dart';
import '../widgets.dart';

const keepChatsNote = 'Install it over this app. Don\'t remove this app first: your chats are kept only on this phone.';

/// Opens a page of the club's website in the phone's own browser.
Future<void> openSite(BuildContext context, Uri page, [OpenLink open = openInBrowser]) async {
  var opened = false;
  try {
    opened = await open(page);
  } catch (_) {
    // No browser on this phone; the message below says so.
  }
  if (!opened && context.mounted) showMessage(context, 'Couldn\'t open $page');
}

/// Shown at each start while the club says that this version is too old. It can always be passed, so that a wrong number typed by the
/// club never locks anybody out of their points or chats.
class UpdateScreen extends StatelessWidget {
  const UpdateScreen({super.key, required this.news, required this.onLater, this.open = openInBrowser});

  final AppNews news;
  final VoidCallback onLater;
  final OpenLink open;

  @override
  Widget build(BuildContext context) => Scaffold(
        body: SafeArea(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 48, 16, 24),
            children: [
              const Center(child: AppLogo(size: 72)),
              const SizedBox(height: 14),
              Semantics(
                header: true,
                child: const Text('Please update the app', textAlign: TextAlign.center, style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
              ),
              const SizedBox(height: 20),
              SoftCard(
                padding: const EdgeInsets.all(20),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Text('This is version $appVersion. The club asks everybody to use ${news.version}.'),
                  if (news.notes case final notes?) ...[const SizedBox(height: 10), Text(notes)],
                  const SizedBox(height: 10),
                  const Text(keepChatsNote),
                  const SizedBox(height: 16),
                  FilledButton(key: const Key('update'), onPressed: () => openSite(context, news.page('app'), open), child: const Text('Get the new version')),
                ]),
              ),
              TextButton(key: const Key('update-later'), onPressed: onLater, child: const Text('Go on this time')),
            ],
          ),
        ),
      );
}
