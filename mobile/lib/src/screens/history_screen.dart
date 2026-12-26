import 'package:material_ui/material_ui.dart';

import '../activity_row.dart';
import '../app_scope.dart';
import '../format.dart';
import '../points_api.dart';
import '../widgets.dart';

class HistoryScreen extends StatefulWidget {
  const HistoryScreen({super.key});

  @override
  State<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends State<HistoryScreen> {
  List<LedgerEntry>? _rows;
  String? _error;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_rows == null && _error == null) _load();
  }

  Future<void> _load() async {
    try {
      final rows = await AppScope.apiOf(context).history();
      if (mounted) setState(() => _rows = rows);
    } catch (_) {
      if (mounted) setState(() => _error = 'Couldn\'t load your history. Please try again.');
    }
  }

  void _retry() {
    setState(() => _error = null);
    _load();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('History')),
        body: LoadView(
          ready: _rows != null,
          problem: _error,
          onRetry: _retry,
          builder: (_) => _rows!.isEmpty ? const Center(child: Text('No point movements yet.')) : _days(_rows!),
        ),
      );

  /// The rows come newest first, so one day's rows are next to each other.
  Widget _days(List<LedgerEntry> rows) {
    final days = <String, List<LedgerEntry>>{};
    for (final e in rows) {
      (days[formatDay(e.createdAt)] ??= []).add(e);
    }
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
      children: [
        for (final day in days.entries) ...[
          CardHeading(day.key),
          SoftCard.list(
            child: Column(
              children: withLines([for (final e in day.value) ActivityRow(e, showDay: false, showBalance: true)]),
            ),
          ),
        ],
      ],
    );
  }
}
