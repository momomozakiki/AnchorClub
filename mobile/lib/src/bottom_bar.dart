import 'package:material_ui/material_ui.dart';

import 'theme.dart';
import 'widgets.dart';

/// The places of the app. The bottom bar shows five of them: [plain], or [withChat].
enum BarItem {
  topUp('Top up', Icons.add_circle_outline),
  scan('Scan', Icons.qr_code_scanner),
  home('Home', null),
  offers('Offers', Icons.confirmation_number_outlined),
  me('Me', Icons.person_outline),
  chat('Chat', Icons.chat_bubble_outline);

  static const plain = [topUp, scan, home, offers, me];

  /// With chat, Top up is a tile on Home (docs/chat.md, D14).
  static const withChat = [chat, scan, home, offers, me];

  const BarItem(this.label, this.icon);
  final String label;
  final IconData? icon;
}

/// The bottom bar, with Home raised in the middle.
class BottomBar extends StatelessWidget {
  const BottomBar({super.key, required this.current, required this.onTap, this.historyForOffers = false, this.chat = false, this.unread = 0});

  final BarItem current;
  final ValueChanged<BarItem> onTap;

  /// While offers are turned off, their place shows History, so the bar keeps five places with Home in the middle.
  final bool historyForOffers;

  /// Chat stands in the first place, with the number of unread messages.
  final bool chat;
  final int unread;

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
                  for (final item in chat ? BarItem.withChat : BarItem.plain) Expanded(child: _slot(item)),
                ]),
              ),
            ),
          ),
        ),
        // The Home slot below already has the label, so screen readers meet Home once.
        ExcludeSemantics(
          child: GestureDetector(
            onTap: () => onTap(BarItem.home),
            child: Container(
              padding: const EdgeInsets.all(4),
              decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle, boxShadow: AppColors.softShadow),
              child: const AppLogo(size: 56, round: true),
            ),
          ),
        ),
      ]);

  Widget _icon(BarItem item, Widget icon) =>
      item == BarItem.chat && unread > 0 ? Badge(label: Text(unread > 99 ? '99+' : '$unread', semanticsLabel: '$unread unread'), backgroundColor: AppColors.red, child: icon) : icon;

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
