import 'package:material_ui/material_ui.dart';

import '../access.dart';
import '../widgets.dart';

enum TopUpChoice { scanMember, chooseMember, askStock, myOwn }

/// The Top up tab for admins: top up a member, or themselves?
class TopUpChoices extends StatelessWidget {
  const TopUpChoices({super.key, required this.access, required this.onChosen});

  final Access access;
  final ValueChanged<TopUpChoice> onChosen;

  @override
  Widget build(BuildContext context) {
    final a = access;
    // The full reason is in the card above the list.
    final off = a.blocked == null ? null : 'Not available right now';
    final pinHint = a.pinSet ? null : 'Set your points PIN first';
    MenuRow row(String key, IconData icon, String title, TopUpChoice choice, {String? blocked, String? subtitle}) => MenuRow(
        key: Key(key), icon: icon, title: title, blocked: blocked, subtitle: subtitle, onTap: () => onChosen(choice));
    return TabList(children: [
      const TabTitle('Top up'),
      if (a.blocked != null) NoticeCard(a.blocked!, textKey: const Key('why-not')),
      SoftCard.list(
        child: Column(
          children: withLines([
            row('topup-scan', Icons.qr_code_scanner, 'Scan a member\'s code', TopUpChoice.scanMember,
                blocked: off ?? (a.canTopUpByScan ? null : 'You don\'t have permission to top up members.'),
                subtitle: pinHint),
            row('topup-choose', Icons.person_add_alt, 'Choose a member', TopUpChoice.chooseMember,
                blocked: a.canChooseMember ? null : 'You don\'t have permission to top up from the member list.',
                subtitle: pinHint),
            if (!a.isSuperAdmin) ...[
              row('ask-stock', Icons.inventory_2_outlined, 'Ask for top-up stock', TopUpChoice.askStock,
                  blocked: off ?? (a.canAskStock ? null : 'You don\'t have permission to ask for stock.')),
              row('topup-own', Icons.add_circle_outline, 'Top up my own points', TopUpChoice.myOwn, blocked: off),
            ],
          ]),
        ),
      ),
    ]);
  }
}
