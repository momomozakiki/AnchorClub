import 'package:material_ui/material_ui.dart';

import 'companies_api.dart';
import 'news_links.dart';

typedef ContactWay = ({String key, IconData icon, String label, String text, Uri link});

/// The ways to reach a company. Only what its owner filled in, and only links that are safe to open.
List<ContactWay> contactWays(Company c) {
  String digits(String p) => p.replaceAll(RegExp('[^0-9]'), '');
  final web = c.website.isEmpty ? null : safeLink(c.website);
  return [
    if (c.whatsapp.isNotEmpty)
      (
        key: 'whatsapp',
        icon: Icons.chat_outlined,
        label: 'WhatsApp',
        text: c.whatsapp,
        // Written out, because Uri.https would write each space as +, which some apps show as it is.
        link: Uri.parse('https://wa.me/${digits(c.whatsapp)}?text=${Uri.encodeComponent('Hi, I found ${c.name} on AnchorClub.')}')
      ),
    if (c.phone.isNotEmpty)
      (key: 'call', icon: Icons.call_outlined, label: 'Call', text: c.phone, link: Uri(scheme: 'tel', path: '+${digits(c.phone)}')),
    if (c.email.isNotEmpty)
      (key: 'email', icon: Icons.mail_outline, label: 'Email', text: c.email, link: Uri(scheme: 'mailto', path: c.email)),
    if (web != null)
      (
        key: 'website',
        icon: Icons.public,
        label: 'Website',
        text: c.website.replaceFirst(RegExp('^https?://', caseSensitive: false), ''),
        link: web
      ),
  ];
}
