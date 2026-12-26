import 'package:material_ui/material_ui.dart';

import 'app_scope.dart';
import 'cards/member_card.dart';
import 'format.dart';
import 'member_data.dart';

/// The signed-in member's own Earth Card. Empty when there is no account (any more).
class MyCard extends StatelessWidget {
  const MyCard(this.data, {super.key, this.name});

  final MemberData data;

  /// Another name to try on the card, instead of the saved one.
  final String? name;

  @override
  Widget build(BuildContext context) {
    final a = data.access;
    // Can happen under an open screen, when the login runs out.
    if (a == null) return const SizedBox.shrink();
    return MemberCard(
      name: name ?? data.shownName,
      memberNo: a.memberNo,
      element: data.cardElement,
      design: data.cardDesign,
      balance: a.me['balance'] as num? ?? 0,
      hidden: AppScope.balanceHiddenOf(context),
      onToggleHidden: () => AppScope.toggleBalance(context),
      status: a.isSuperAdmin
          ? '${a.roleName}: your top-ups create new points.'
          : a.isAdmin
              ? 'Top-up stock: ${formatPoints((a.me['stock'] as num?) ?? 0)} points'
              : null,
    );
  }
}
