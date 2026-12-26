import 'package:material_ui/material_ui.dart';

import 'theme.dart';

/// Small pieces used on more than one screen.

class AppLogo extends StatelessWidget {
  const AppLogo({super.key, required this.size, this.round = false});

  final double size;
  final bool round;

  @override
  Widget build(BuildContext context) => ClipRRect(
        borderRadius: BorderRadius.circular(round ? size / 2 : size * .28),
        // The name AnchorClub or a label is always next to it, so screen readers skip the picture.
        child: Image.asset('assets/logo.png', width: size, height: size, excludeFromSemantics: true),
      );
}

class SoftCard extends StatelessWidget {
  const SoftCard({super.key, required this.child, this.padding = const EdgeInsets.all(16), this.margin = const EdgeInsets.only(bottom: 14)});

  /// A card holding rows that bring their own height.
  const SoftCard.list({super.key, required this.child, this.margin = const EdgeInsets.only(bottom: 14)})
      : padding = const EdgeInsets.symmetric(horizontal: 16, vertical: 4);

  final Widget child;
  final EdgeInsets padding;
  final EdgeInsets margin;

  @override
  Widget build(BuildContext context) => Padding(
        padding: margin,
        child: DecoratedBox(
          decoration: BoxDecoration(borderRadius: BorderRadius.circular(22), boxShadow: AppColors.softShadow),
          // A Material, so taps inside show their ripple.
          child: Material(
            color: Colors.white,
            borderRadius: BorderRadius.circular(22),
            clipBehavior: Clip.antiAlias,
            child: Padding(padding: padding, child: child),
          ),
        ),
      );
}

/// An icon in a coloured circle.
class IconDot extends StatelessWidget {
  const IconDot(this.icon, {super.key, this.size = 42, this.back = AppColors.pale, this.fore = AppColors.skyTop});

  final IconData icon;
  final double size;
  final Color back;
  final Color fore;

  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(color: back, shape: BoxShape.circle),
        child: Icon(icon, size: size * .52, color: fore),
      );
}

/// One row of a menu: icon, title, small line, short value, arrow. Without [onTap] it only informs and
/// has no arrow. With [blocked] it is dimmed, can't be tapped, and shows that reason as the small line.
class MenuRow extends StatelessWidget {
  const MenuRow({super.key, required this.icon, required this.title, this.subtitle, this.value, this.blocked, this.onTap});

  final IconData icon;
  final String title;
  final String? subtitle;

  /// What it is set to now.
  final String? value;
  final String? blocked;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final off = blocked != null;
    final small = blocked ?? subtitle;
    return Semantics(
      button: onTap != null,
      enabled: onTap == null ? null : !off,
      child: InkWell(
        onTap: off ? null : onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 60),
          child: Row(children: [
            Opacity(opacity: off ? .45 : 1, child: IconDot(icon, size: 40)),
            const SizedBox(width: 12),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    Expanded(
                      child: Text(title,
                          style: TextStyle(
                              fontSize: 14, fontWeight: FontWeight.w700, color: off ? AppColors.mute : AppColors.navy)),
                    ),
                    if (value != null) ...[
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(value!,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            textAlign: TextAlign.end,
                            style: const TextStyle(fontSize: 13, color: AppColors.mute)),
                      ),
                    ],
                  ]),
                  if (small != null) Text(small, style: const TextStyle(fontSize: 12, color: AppColors.mute)),
                ]),
              ),
            ),
            if (!off && onTap != null) const Icon(Icons.chevron_right, color: AppColors.mute),
          ]),
        ),
      ),
    );
  }
}

/// Rows with thin lines between them.
List<Widget> withLines(List<Widget> rows) => [
      for (final (i, row) in rows.indexed) ...[if (i > 0) const Divider(height: 1), row],
    ];

/// A small rounded label such as "Pinned".
class Tag extends StatelessWidget {
  const Tag(this.text, {super.key, this.icon});

  final String text;
  final IconData? icon;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
        decoration: BoxDecoration(color: AppColors.pale, borderRadius: BorderRadius.circular(99)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          if (icon != null) ...[Icon(icon, size: 13, color: AppColors.skyTop), const SizedBox(width: 4)],
          Flexible(child: Text(text, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: AppColors.skyTop))),
        ]),
      );
}

/// A short message in a card: why something is off, or that something went wrong.
class NoticeCard extends StatelessWidget {
  const NoticeCard(this.text, {super.key, this.textKey, this.icon = Icons.info_outline, this.action, this.onAction});

  final String text;
  final Key? textKey;
  final IconData icon;
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) => SoftCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Icon(icon, color: AppColors.blue),
            const SizedBox(width: 12),
            Expanded(child: Text(text, key: textKey)),
          ]),
          if (action != null)
            Align(alignment: Alignment.centerRight, child: TextButton(onPressed: onAction, child: Text(action!))),
        ]),
      );
}

/// The big answer after an action: a tick (or a warning), what happened, and one button.
class ResultView extends StatelessWidget {
  const ResultView({super.key, required this.icon, this.big, required this.children, required this.button, required this.onButton});

  final IconData icon;
  final String? big;
  final List<Widget> children;
  final String button;
  final VoidCallback onButton;

  @override
  Widget build(BuildContext context) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: 40),
          Center(
            child: Container(
              padding: const EdgeInsets.all(14),
              decoration: const BoxDecoration(color: AppColors.pale, shape: BoxShape.circle),
              child: IconDot(icon, size: 96, back: AppColors.blue, fore: Colors.white),
            ),
          ),
          const SizedBox(height: 20),
          if (big != null)
            Text(big!,
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 34, fontWeight: FontWeight.w800, fontFeatures: tabular)),
          const SizedBox(height: 8),
          ...children,
          const SizedBox(height: 28),
          FilledButton(onPressed: onButton, child: Text(button)),
        ],
      );
}

/// Shows a spinner, or what went wrong with a way to try again, until there is something to show.
class LoadView extends StatelessWidget {
  const LoadView({super.key, required this.ready, this.problem, required this.onRetry, this.extra, required this.builder});

  final bool ready;
  final String? problem;
  final VoidCallback onRetry;

  /// One more button under Try again.
  final Widget? extra;
  final WidgetBuilder builder;

  @override
  Widget build(BuildContext context) {
    if (ready) return builder(context);
    if (problem == null) return const Center(child: CircularProgressIndicator());
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const IconDot(Icons.cloud_off_outlined, size: 64),
          const SizedBox(height: 16),
          Text(problem!, textAlign: TextAlign.center),
          const SizedBox(height: 16),
          FilledButton(onPressed: onRetry, child: const Text('Try again')),
          ?extra,
        ]),
      ),
    );
  }
}

/// The title at the top of a tab, which has no app bar.
class TabTitle extends StatelessWidget {
  const TabTitle(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(2, 14, 2, 14),
        child: Semantics(header: true, child: Text(text, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800))),
      );
}

/// A small heading above a card.
class CardHeading extends StatelessWidget {
  const CardHeading(this.text, {super.key, this.action});

  final String text;
  final Widget? action;

  @override
  Widget build(BuildContext context) => ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 40),
        child: Row(children: [
          const SizedBox(width: 2),
          Expanded(
            child: Semantics(header: true, child: Text(text, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800))),
          ),
          ?action,
        ]),
      );
}

/// Space around a tab's list: the status bar above, and the bottom bar the list scrolls under.
EdgeInsets tabPadding(BuildContext context) {
  final safe = MediaQuery.paddingOf(context);
  return EdgeInsets.fromLTRB(16, safe.top, 16, safe.bottom + 16);
}

/// A tab that scrolls.
class TabList extends StatelessWidget {
  const TabList({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => ListView(padding: tabPadding(context), children: children);
}

/// A tab that can't be used now: only the reason, no form and no camera.
class BlockedTab extends StatelessWidget {
  const BlockedTab(this.title, this.reason, {super.key});

  final String title;
  final String reason;

  @override
  Widget build(BuildContext context) =>
      TabList(children: [TabTitle(title), NoticeCard(reason, textKey: const Key('why-not'))]);
}
