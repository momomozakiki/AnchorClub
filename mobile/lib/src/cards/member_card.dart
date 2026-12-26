import 'package:material_ui/material_ui.dart';

import '../element.dart';
import '../format.dart';
import '../theme.dart';
import '../widgets.dart';
import 'card_designs.dart';
import 'card_look.dart';

/// The Earth Card 地球证 (docs/design/app-redesign/member-cards.html). Takes plain values only and
/// knows nothing about the screens or the server, so it can be used anywhere.
class MemberCard extends StatelessWidget {
  const MemberCard({
    super.key,
    required this.name,
    required this.memberNo,
    this.element,
    this.design,
    this.balance,
    this.hidden = false,
    this.onToggleHidden,
    this.status,
  });

  final String name;
  final num? memberNo;

  /// Null shows no coin (a Super Admin has no element).
  final ClubElement? element;

  /// The name of a design in [cardDesigns]. Null or unknown: the usual one.
  final String? design;

  /// Null leaves the balance line out.
  final num? balance;

  /// Shows dots instead of the balance, for screen readers too.
  final bool hidden;

  /// Null leaves the eye button out.
  final VoidCallback? onToggleHidden;

  /// A short line under the balance, such as an admin's top-up stock. The name and ID always stay last.
  final String? status;

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
        // Every size is a share of the width, so the card keeps the shape of a real one (85.6 x 54 mm).
        // It grows taller only when large text or the extra line needs room.
        final w = box.maxWidth;
        final side = w * .06;
        final look = cardDesignOf(design, element).look(element);
        final radius = BorderRadius.circular(w * .0374);
        return DecoratedBox(
          decoration: BoxDecoration(gradient: look.background, borderRadius: radius, boxShadow: AppColors.cardShadow),
          child: DecoratedBox(
            position: DecorationPosition.foreground,
            decoration: BoxDecoration(
                borderRadius: radius, border: look.border == null ? null : Border.all(color: look.border!)),
            child: ClipRRect(
              borderRadius: radius,
              child: CustomPaint(
                painter: look.art,
                child: ConstrainedBox(
                  constraints: BoxConstraints(minHeight: w * 54 / 85.6),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    // Spare room goes between the two parts, never under the ID.
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Padding(
                        padding: EdgeInsets.fromLTRB(side, w * .055, side, w * look.gap),
                        child: DefaultTextStyle.merge(
                          style: TextStyle(color: look.text, height: 1.15),
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            _title(w),
                            if (balance != null) ...[SizedBox(height: w * .02), _balance(balance!, w, look)],
                            if (status != null) ...[const SizedBox(height: 4), _status(status!, look)],
                          ]),
                        ),
                      ),
                      CustomPaint(
                        painter: look.foot,
                        child: Padding(
                          padding: EdgeInsets.fromLTRB(side, 0, side, side),
                          child: DefaultTextStyle.merge(
                            style: TextStyle(color: look.footText, height: 1.15),
                            child: _who(w),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      });

  Widget _title(double w) => Row(children: [
        DecoratedBox(
          position: DecorationPosition.foreground,
          decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(w * .11 * .28), border: Border.all(color: const Color(0xB3FFFFFF))),
          child: AppLogo(size: w * .11),
        ),
        SizedBox(width: w * .026),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('地球证', locale: const Locale('zh'), style: TextStyle(fontSize: w * .05, fontWeight: FontWeight.w800)),
            Text('Earth Card', style: TextStyle(fontSize: w * .036)),
          ]),
        ),
        // As wide as the eye button below it, so the two line up.
        if (element != null) SizedBox(width: 48, child: Center(child: ElementCoin(element!, size: w * .115))),
      ]);

  Widget _balance(num balance, double w, CardLook look) => Row(children: [
        Expanded(
          // Shrinks a very long number instead of cutting it off.
          child: FractionallySizedBox(
            alignment: Alignment.centerLeft,
            widthFactor: look.balanceWidth,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text.rich(
              TextSpan(children: [
                TextSpan(
                  text: hidden ? hiddenBalance : formatPoints(balance),
                  style: TextStyle(fontSize: w * .11, fontWeight: FontWeight.w800, fontFeatures: tabular),
                ),
                TextSpan(text: ' points', style: TextStyle(fontSize: w * .04)),
              ]),
              key: const Key('balance'),
              semanticsLabel: hidden ? 'Balance hidden' : 'Balance ${formatPoints(balance)} points',
              ),
            ),
          ),
        ),
        if (onToggleHidden != null)
          IconButton(
            key: const Key('eye'),
            tooltip: hidden ? 'Show balance' : 'Hide balance',
            onPressed: onToggleHidden,
            style: IconButton.styleFrom(
              backgroundColor: look.button,
              foregroundColor: look.buttonText,
              fixedSize: const Size.square(44),
              tapTargetSize: MaterialTapTargetSize.padded,
            ),
            icon: Icon(hidden ? Icons.visibility_off_outlined : Icons.visibility_outlined, size: 23),
          ),
      ]);

  Widget _status(String text, CardLook look) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        decoration: BoxDecoration(color: look.pill, borderRadius: BorderRadius.circular(14)),
        child: Text(text,
            key: const Key('card-status'),
            style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: look.pillText, fontFeatures: tabular)),
      );

  Widget _who(double w) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        // A Builder, to measure the name with the text style it will really have.
        Builder(
          builder: (context) => Text(name,
              key: const Key('card-name'), maxLines: 2, overflow: TextOverflow.ellipsis, style: _nameStyle(context, w)),
        ),
        const SizedBox(height: 2),
        Text('Earth Card ID No. ${formatMemberNo(memberNo)}',
            key: const Key('card-id'), style: TextStyle(fontSize: w * .038, fontFeatures: tabular)),
      ]);

  /// Shrinks the name a little to keep it on one line; a longer one gets two lines.
  TextStyle _nameStyle(BuildContext context, double w) {
    TextStyle style(double share) =>
        DefaultTextStyle.of(context).style.merge(TextStyle(fontSize: w * share, fontWeight: FontWeight.w700));
    for (var share = .07; share > .053; share -= .004) {
      final painter = TextPainter(
        text: TextSpan(text: name, style: style(share)),
        textDirection: TextDirection.ltr,
        textScaler: MediaQuery.textScalerOf(context),
        maxLines: 1,
      )..layout();
      final fits = painter.width <= w * .88;
      painter.dispose();
      if (fits) return style(share);
    }
    return style(.052);
  }
}
