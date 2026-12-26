import 'package:material_ui/material_ui.dart';

import '../app_scope.dart';
import '../cards/card_designs.dart';
import '../cards/card_look.dart';
import '../cards/member_card.dart';
import '../club_api.dart';
import '../member_data.dart';
import '../theme.dart';

/// Lets the member choose the look of their own card. A tap on a card saves it.
class CardDesignScreen extends StatefulWidget {
  const CardDesignScreen({super.key, required this.data});

  final MemberData data;

  @override
  State<CardDesignScreen> createState() => _CardDesignScreenState();
}

class _CardDesignScreenState extends State<CardDesignScreen> {
  /// The design being saved. One at a time.
  String? _saving;

  Future<void> _choose(CardDesign design) async {
    if (_saving != null) return;
    setState(() => _saving = design.id);
    String text;
    try {
      await widget.data.saveCardDesign(design.id);
      text = 'Your card is now "${design.label}".';
    } on ClubError catch (e) {
      text = e.message;
    }
    if (!mounted) return;
    setState(() => _saving = null);
    showMessage(context, text);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Card design')),
        body: ListenableBuilder(
          listenable: widget.data,
          builder: (context, _) {
            final data = widget.data;
            final chosen = cardDesignOf(data.cardDesign, data.cardElement).id;
            return ListView(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
              children: [
                const Text('Tap a card to use it.'),
                const SizedBox(height: 14),
                for (final d in cardDesignsFor(data.cardElement)) _option(data, d, selected: d.id == chosen),
              ],
            );
          },
        ),
      );

  Widget _option(MemberData data, CardDesign d, {required bool selected}) => Padding(
        padding: const EdgeInsets.only(bottom: 18),
        child: Semantics(
          button: true,
          selected: selected,
          label: '${d.label} card',
          child: InkWell(
            key: Key('design-${d.id}'),
            borderRadius: BorderRadius.circular(20),
            onTap: selected || _saving != null ? null : () => _choose(d),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Container(
                padding: const EdgeInsets.all(3),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: selected ? AppColors.blue : Colors.transparent, width: 3),
                ),
                // The label above says it all; the same name and ID five times would only be noise.
                child: ExcludeSemantics(
                  child: MemberCard(name: data.shownName, memberNo: data.access?.memberNo, element: data.cardElement, design: d.id),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 4, 8, 0),
                child: SizedBox(
                  height: 28,
                  child: Row(children: [
                    Expanded(child: ExcludeSemantics(child: Text(d.label, style: const TextStyle(fontWeight: FontWeight.w800)))),
                    if (_saving == d.id)
                      const SizedBox.square(
                          dimension: 20, child: CircularProgressIndicator(strokeWidth: 2.5, semanticsLabel: 'Saving'))
                    else if (selected) ...[
                      const Icon(Icons.check_circle, size: 20, color: AppColors.blue),
                      const SizedBox(width: 4),
                      const Text('In use', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: AppColors.blue)),
                    ],
                  ]),
                ),
              ),
            ]),
          ),
        ),
      );
}
