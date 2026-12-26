import 'package:material_ui/material_ui.dart';

import 'club_api.dart';
import 'theme.dart';
import 'widgets.dart';

/// One offer, drawn as a ticket with the discount on its stub.
class OfferTicket extends StatelessWidget {
  const OfferTicket(this.offer, {super.key, required this.used, this.onRedeem});

  final Offer offer;
  final bool used;

  /// Null while an offer is being redeemed.
  final VoidCallback? onRedeem;

  @override
  Widget build(BuildContext context) => SoftCard(
        padding: EdgeInsets.zero,
        child: IntrinsicHeight(
          child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            _stub(),
            const SizedBox(width: 3, child: CustomPaint(painter: _TearLine())),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 12, 14, 8),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  if (offer.description.isNotEmpty)
                    Text(offer.description, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
                  Text(offer.forText, style: const TextStyle(fontSize: 12, color: AppColors.mute)),
                  const SizedBox(height: 4),
                  Text('Code ${offer.code}', style: const TextStyle(fontWeight: FontWeight.w700, letterSpacing: .5)),
                  const SizedBox(height: 4),
                  FilledButton(
                    key: Key('redeem-${offer.id}'),
                    style: FilledButton.styleFrom(
                        minimumSize: const Size(96, 40),
                        tapTargetSize: MaterialTapTargetSize.padded,
                        shape: const StadiumBorder(),
                        disabledForegroundColor: AppColors.mute),
                    onPressed: used ? null : onRedeem,
                    child: Text(used ? 'Redeemed' : 'Redeem'),
                  ),
                ]),
              ),
            ),
          ]),
        ),
      );

  Widget _stub() => Container(
        width: 92,
        padding: const EdgeInsets.all(8),
        alignment: Alignment.center,
        decoration: const BoxDecoration(gradient: AppColors.ticketGradient),
        child: offer.discount.isEmpty
            ? const Icon(Icons.confirmation_number_outlined, color: Colors.white, size: 32)
            : FittedBox(
                fit: BoxFit.scaleDown,
                child: Column(children: [
                  Text(offer.discount, style: const TextStyle(color: Colors.white, fontSize: 24, fontWeight: FontWeight.w800)),
                  const Text('off', style: TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w700)),
                ]),
              ),
      );
}

/// The dashed line where a ticket is torn.
class _TearLine extends CustomPainter {
  const _TearLine();

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = AppColors.pale;
    for (var y = 4.0; y < size.height - 4; y += 12) {
      canvas.drawRect(Rect.fromLTWH(0, y, size.width, 7), paint);
    }
  }

  @override
  bool shouldRepaint(_TearLine oldDelegate) => false;
}
