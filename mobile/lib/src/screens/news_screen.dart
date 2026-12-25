import 'package:material_ui/material_ui.dart';

import '../app_scope.dart';
import '../club_api.dart';
import '../format.dart';
import '../news_links.dart';
import '../theme.dart';
import '../widgets.dart';

/// The club's announcements. Reading only: posts are written on the website.
class NewsScreen extends StatefulWidget {
  const NewsScreen({super.key, this.openLink = openInBrowser});

  final OpenLink openLink;

  @override
  State<NewsScreen> createState() => _NewsScreenState();
}

class _NewsScreenState extends State<NewsScreen> {
  List<NewsPost>? _posts;
  String? _problem;
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    _load();
  }

  Future<void> _load() async {
    try {
      final posts = sortNews(await AppScope.clubOf(context).news());
      if (mounted) setState(() => _posts = posts);
    } on ClubError catch (e) {
      if (!mounted) return;
      setState(() => _problem = e.message);
      if (_posts != null) showMessage(context, e.message);
    }
  }

  void _retry() {
    setState(() => _problem = null);
    _load();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('News')),
        body: LoadView(
          ready: _posts != null,
          problem: _problem,
          onRetry: _retry,
          builder: (_) => RefreshIndicator(
            onRefresh: _load,
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
              children: [
                if (_posts!.isEmpty) const SoftCard(child: Text('No news yet.')),
                for (final p in _posts!) _post(p),
              ],
            ),
          ),
        ),
      );

  Widget _post(NewsPost p) => SoftCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (p.pinned)
            const Align(
              alignment: Alignment.centerLeft,
              child: Padding(padding: EdgeInsets.only(bottom: 8), child: Tag('Pinned', icon: Icons.push_pin_outlined)),
            ),
          Text(p.title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
          Text(
            [
              if (p.createdAt != null) formatDate(p.createdAt!),
              if (p.updatedAt != null) 'edited ${formatDate(p.updatedAt!)}',
            ].join(' · '),
            style: const TextStyle(fontSize: 12, color: AppColors.mute),
          ),
          const SizedBox(height: 8),
          LinkText(p.body, open: widget.openLink),
        ]),
      );
}
