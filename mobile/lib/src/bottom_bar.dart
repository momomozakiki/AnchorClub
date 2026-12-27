import 'package:material_ui/material_ui.dart';

import 'theme.dart';
import 'widgets.dart';

/// The places of the app. The bottom bar shows some of them: [plain] or [withChat], and [inChat] while the member is in chat.
enum BarItem {
  topUp('Top up', Icons.add_circle_outline),
  scan('Scan', Icons.qr_code_scanner),
  home('Home', null),
  offers('Offers', Icons.confirmation_number_outlined),
  me('Me', Icons.person_outline),
  chat('Chat', Icons.chat_bubble_outline),
  members('Members', Icons.people_outline),
  chatSettings('Settings', Icons.settings_outlined),
  report('Report', Icons.flag_outlined);

  static const plain = [topUp, scan, home, offers, me];

  /// With chat, Top up is a tile on Home (docs/chat.md, D14).
  static const withChat = [chat, scan, home, offers, me];

  /// Chat's own bar (docs/chat-menu.md). Home stands last: it brings the usual bar back.
  static List<BarItem> inChat({required bool members, required bool report}) =>
      [chat, if (members) BarItem.members, chatSettings, if (report) BarItem.report, home];

  bool get ofChat => const [chat, members, chatSettings, report].contains(this);

  const BarItem(this.label, this.icon);
  final String label;
  final IconData? icon;
}

/// The bottom bar, with Home raised: in the middle, and at the right end in chat.
class BottomBar extends StatelessWidget {
  const BottomBar({super.key, required this.items, required this.current, required this.onTap, this.historyForOffers = false, this.unread = 0, this.reports = 0});

  final List<BarItem> items;

  final BarItem current;
  final ValueChanged<BarItem> onTap;

  /// While offers are turned off, their place shows History, so the bar keeps five places with Home in the middle.
  final bool historyForOffers;

  /// Unread messages, on Chat, and open reports, on Report.
  final int unread, reports;

  static const _raised = 24.0;

  @override
  Widget build(BuildContext context) => Stack(alignment: Alignment.topCenter, children: [
        // The raised part is inside this widget's own height, or taps on the top of the button would miss.
        Padding(
          padding: const EdgeInsets.only(top: _raised),
          child: DecoratedBox(
            decoration: const BoxDecoration(
                boxShadow: [BoxShadow(color: Color(0x4D10294F), blurRadius: 20, spreadRadius: -12, offset: Offset(0, -6))]),
            child: Material(
              color: Colors.white,
              child: SafeArea(
                top: false,
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  for (final item in items) Expanded(child: _slot(item)),
                ]),
              ),
            ),
          ),
        ),
        // Above its own slot, wherever that is. The slot has the label already, so screen readers meet Home once.
        ExcludeSemantics(
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            for (final item in items) Expanded(child: item == BarItem.home ? Center(heightFactor: 1, child: _logo()) : const SizedBox()),
          ]),
        ),
      ]);

  Widget _logo() => GestureDetector(
        key: const Key('bar-logo'),
        onTap: () => onTap(BarItem.home),
        child: Container(
          padding: const EdgeInsets.all(4),
          decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle, boxShadow: AppColors.softShadow),
          child: const AppLogo(size: 56, round: true),
        ),
      );

  Widget _icon(BarItem item, Widget icon) {
    final (n, what) = switch (item) { BarItem.chat => (unread, 'unread'), BarItem.report => (reports, 'open'), _ => (0, '') };
    return n == 0 ? icon : Badge(label: Text(n > 99 ? '99+' : '$n', semanticsLabel: '$n $what'), backgroundColor: AppColors.red, child: icon);
  }

  Widget _slot(BarItem item) {
    final on = item == current;
    final history = item == BarItem.offers && historyForOffers;
    final icon = history ? Icons.history : item.icon;
    final color = on ? AppColors.blue : AppColors.mute;
    return Semantics(
      button: true,
      selected: on,
      child: InkResponse(
        key: Key('bar-${item.name}'),
        onTap: () => onTap(item),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 10),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            SizedBox(height: 32, child: icon == null ? null : _icon(item, Icon(icon, size: 24, color: color))),
            Text(history ? 'History' : item.label,
                maxLines: 1,
                style: TextStyle(fontSize: 11, fontWeight: on ? FontWeight.w800 : FontWeight.w600, color: color)),
          ]),
        ),
      ),
    );
  }
}
