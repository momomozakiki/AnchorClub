import 'package:material_ui/material_ui.dart';

import 'app_scope.dart';
import 'format.dart';
import 'points_api.dart';
import 'theme.dart';
import 'widgets.dart';

/// One movement of points, on the home screen and in History.
class ActivityRow extends StatelessWidget {
  const ActivityRow(this.entry, {super.key, this.showDay = true, this.showBalance = false});

  final LedgerEntry entry;

  /// Off in History, where the day is the heading above.
  final bool showDay;
  final bool showBalance;

  @override
  Widget build(BuildContext context) {
    final e = entry;
    final plus = e.amount > 0;
    final time = formatTime(e.createdAt);
    final small = [
      showDay ? '${formatDay(e.createdAt)}, $time' : time,
      if (e.isStock) 'Top-up stock',
      if (e.note != null && e.note!.isNotEmpty) e.note!,
    ].join(' · ');
    const mute = TextStyle(fontSize: 12, color: AppColors.mute, fontFeatures: tabular);
    // The stock isn't the member's balance, so the eye doesn't hide it.
    final after = e.isStock ? formatPoints(e.balanceAfter) : balanceText(context, e.balanceAfter);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(children: [
        IconDot(plus ? Icons.south : Icons.north_east,
            size: 40, back: plus ? AppColors.pale : AppColors.navy, fore: plus ? AppColors.skyTop : Colors.white),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(e.title, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
            Text(small, style: mute),
          ]),
        ),
        const SizedBox(width: 8),
        Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Text('${plus ? '+' : ''}${formatPoints(e.amount)}',
              style: TextStyle(
                  fontSize: 16, fontWeight: FontWeight.w800, fontFeatures: tabular, color: plus ? AppColors.blue : AppColors.navy)),
          if (showBalance)
            Text('= $after', style: mute, semanticsLabel: after == hiddenBalance ? 'Balance hidden' : null),
        ]),
      ]),
    );
  }
}
