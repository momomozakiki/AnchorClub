import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import 'app_scope.dart';
import 'theme.dart';

typedef TextPart = ({String text, Uri? link});
typedef OpenLink = Future<bool> Function(Uri uri);

final _address = RegExp('\\bhttps?://[^\\s<>"\']+', caseSensitive: false);
final _sentenceEnd = RegExp(r'[.,;:!?)\]]+$');

// Invisible marks that turn text around could make an address look like another one.
final _directionMarks = RegExp('[\u200e\u200f\u202a-\u202e\u2066-\u2069]');

/// The address as something safe to open, or null. Only web pages: never javascript:, intent:, file:, tel: ...
Uri? safeLink(String text) {
  if (_directionMarks.hasMatch(text)) return null;
  final uri = Uri.tryParse(text);
  if (uri == null || uri.host.isEmpty) return null;
  // In https://anchorclub.com@evil.example the part before the @ is only a user name.
  if (uri.userInfo.isNotEmpty) return null;
  return uri.isScheme('http') || uri.isScheme('https') ? uri : null;
}

/// Splits a post into plain text and web links, the same way as linkParts in src/domain/news.ts.
List<TextPart> linkParts(String text) {
  final parts = <TextPart>[];
  var last = 0;
  for (final m in _address.allMatches(text)) {
    // A full stop, comma or closing bracket at the end of a sentence isn't part of the address.
    final url = m[0]!.replaceFirst(_sentenceEnd, '');
    final uri = safeLink(url);
    if (uri == null) continue;
    if (m.start > last) parts.add((text: text.substring(last, m.start), link: null));
    parts.add((text: url, link: uri));
    last = m.start + url.length;
  }
  if (last < text.length) parts.add((text: text.substring(last), link: null));
  return parts;
}

/// Splits words where one of the [names] follows an @. The longest name first, so "Bob Five" isn't cut to "Bob".
List<(String, bool)> nameParts(String text, List<String> names) {
  final find = RegExp('@(?:${([...names]..sort((a, b) => b.length - a.length)).map(RegExp.escape).join('|')})');
  final parts = <(String, bool)>[];
  var last = 0;
  for (final m in find.allMatches(text)) {
    if (m.start > last) parts.add((text.substring(last, m.start), false));
    parts.add((m[0]!, true));
    last = m.end;
  }
  if (last < text.length) parts.add((text.substring(last), false));
  return parts;
}

/// Opens the phone's own browser, so the member sees the real address bar.
Future<bool> openInBrowser(Uri uri) => launchUrl(uri, mode: LaunchMode.externalApplication);

/// Text whose web addresses can be tapped. The address itself is the link text, so nobody is
/// sent somewhere they can't read first.
class LinkText extends StatefulWidget {
  const LinkText(this.text, {super.key, this.open = openInBrowser, this.linkColor = AppColors.blue, this.names = const []});

  final String text;
  final OpenLink open;
  final Color linkColor;

  /// Names that stand out where they follow an @, in chat.
  final List<String> names;

  @override
  State<LinkText> createState() => _LinkTextState();
}

class _LinkTextState extends State<LinkText> {
  final _taps = <TapGestureRecognizer>[];
  List<TextPart> _parts = const [];

  @override
  void initState() {
    super.initState();
    _split();
  }

  @override
  void didUpdateWidget(LinkText old) {
    super.didUpdateWidget(old);
    if (old.text != widget.text) _split();
  }

  void _split() {
    _clearTaps();
    _parts = linkParts(widget.text);
    for (final p in _parts) {
      _taps.add(TapGestureRecognizer()..onTap = p.link == null ? null : () => _open(p.link!));
    }
  }

  void _clearTaps() {
    for (final t in _taps) {
      t.dispose();
    }
    _taps.clear();
  }

  Future<void> _open(Uri uri) async {
    var opened = false;
    try {
      opened = await widget.open(uri);
    } catch (_) {
      // No browser on this phone; the message below says so.
    }
    if (!opened && mounted) showMessage(context, 'Couldn\'t open the link.');
  }

  @override
  void dispose() {
    _clearTaps();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Text.rich(TextSpan(children: [
        for (final (i, p) in _parts.indexed)
          if (p.link == null && widget.names.isNotEmpty) ...[
            for (final (text, named) in nameParts(p.text, widget.names)) TextSpan(text: text, style: named ? const TextStyle(fontWeight: FontWeight.w800) : null),
          ] else
          TextSpan(
            text: p.text,
            recognizer: p.link == null ? null : _taps[i],
            style: p.link == null ? null : TextStyle(color: widget.linkColor, decoration: TextDecoration.underline, decorationColor: widget.linkColor),
          ),
      ]));
}
