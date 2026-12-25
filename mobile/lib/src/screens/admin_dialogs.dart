import 'package:material_ui/material_ui.dart';

import '../app_scope.dart';
import '../format.dart';

/// Points to add or take back, with a reason and the admin's PIN. Null when they cancel.
Future<({int amount, String reason, String pin})?> askAdjust(
    BuildContext context, String title, String addLabel, String removeLabel) async {
  final amount = TextEditingController();
  final reason = TextEditingController();
  final pin = TextEditingController();
  var remove = false;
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
          TextField(controller: reason, decoration: const InputDecoration(labelText: 'Reason (required)')),
          PinField(key: const Key('adjust-pin'), controller: pin),
        ])),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(
            onPressed: () {
              final n = parsePoints(amount.text);
              if (n == null || n < 1 || reason.text.trim().isEmpty) return;
              if (!RegExp(r'^\d{6}$').hasMatch(pin.text)) return;
              Navigator.pop(ctx, (amount: remove ? -n : n, reason: reason.text.trim(), pin: pin.text));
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
