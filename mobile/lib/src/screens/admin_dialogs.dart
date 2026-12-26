import 'package:material_ui/material_ui.dart';

import '../app_scope.dart';
import '../format.dart';
import '../points_api.dart';

/// A choice from the club's reasons for giving points.
class ReasonField extends StatelessWidget {
  const ReasonField({super.key, required this.reasons, required this.value, required this.onChanged});

  final List<PointReason> reasons;
  final String? value;

  /// Null: it can't be changed now.
  final ValueChanged<PointReason>? onChanged;

  @override
  Widget build(BuildContext context) => DropdownButtonFormField<String>(
        initialValue: value,
        isExpanded: true,
        decoration: const InputDecoration(labelText: 'Reason'),
        items: [
          for (final r in reasons) DropdownMenuItem(value: r.label, child: Text(r.label, overflow: TextOverflow.ellipsis)),
        ],
        onChanged: onChanged == null ? null : (v) => onChanged!(reasons.firstWhere((r) => r.label == v)),
      );
}

/// Points to add or take back, with a reason and the admin's PIN. Null when they cancel.
/// With [reasons], adding needs one of them; taking back always needs a few words.
Future<({int amount, String reason, String pin})?> askAdjust(
    BuildContext context, String title, String addLabel, String removeLabel, {List<PointReason>? reasons}) async {
  final amount = TextEditingController();
  final reason = TextEditingController();
  final pin = TextEditingController();
  var remove = false;
  PointReason? chosen;
  return showDialog<({int amount, String reason, String pin})>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, set) => AlertDialog(
        title: Text(title),
        content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, spacing: 12, children: [
          SegmentedButton<bool>(
            segments: [
              ButtonSegment(value: false, label: Text(addLabel)),
              ButtonSegment(value: true, label: Text(removeLabel)),
            ],
            selected: {remove},
            onSelectionChanged: (v) => set(() => remove = v.first),
          ),
          TextField(
            controller: amount,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(labelText: 'Points'),
          ),
          if (reasons != null && !remove)
            ReasonField(
              key: const Key('adjust-reason'),
              reasons: reasons,
              value: chosen?.label,
              onChanged: (r) => set(() {
                // The usual number, unless something else was typed.
                if (r.usualPoints != null && (amount.text.trim().isEmpty || amount.text == '${chosen?.usualPoints}')) {
                  amount.text = '${r.usualPoints}';
                }
                chosen = r;
              }),
            )
          else
            TextField(controller: reason, decoration: const InputDecoration(labelText: 'Reason (required)')),
          PinField(key: const Key('adjust-pin'), controller: pin),
        ])),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(
            onPressed: () {
              final n = parsePoints(amount.text);
              final why = reasons != null && !remove ? chosen?.label ?? '' : reason.text.trim();
              if (n == null || n < 1 || why.isEmpty) return;
              if (!RegExp(r'^\d{6}$').hasMatch(pin.text)) return;
              Navigator.pop(ctx, (amount: remove ? -n : n, reason: why, pin: pin.text));
            },
            child: const Text('Save'),
          ),
        ],
      ),
    ),
  );
}

/// One line of text.
Future<String?> askText(BuildContext context, String label) {
  final c = TextEditingController();
  return showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      content: TextField(controller: c, decoration: InputDecoration(labelText: label)),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
        FilledButton(onPressed: () => Navigator.pop(ctx, c.text.trim()), child: const Text('Save')),
      ],
    ),
  );
}

/// Yes or no.
Future<bool> askSure(BuildContext context, String q) async =>
    await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        content: Text(q),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('No')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Yes')),
        ],
      ),
    ) ??
    false;
