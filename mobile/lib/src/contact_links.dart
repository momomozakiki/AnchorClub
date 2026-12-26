import 'package:material_ui/material_ui.dart';

import 'companies_api.dart';
import 'introductions_api.dart';
import 'news_links.dart';

typedef ContactWay = ({String key, IconData icon, String label, String text, Uri link});

/// The ways to reach a company. Only what its owner filled in, and only links that are safe to open.
List<ContactWay> contactWays(Company c) => _ways(
    phone: c.phone, whatsapp: c.whatsapp, email: c.email, website: c.website, hello: 'Hi, I found ${c.name} on AnchorClub.');

/// The ways to reach a member who shared them in an introduction.
List<ContactWay> personWays(Contact c) =>
    _ways(phone: c.phone, whatsapp: c.whatsapp, email: c.email, hello: 'Hi, we were introduced on AnchorClub.');

List<ContactWay> _ways({required String phone, required String whatsapp, required String email, String website = '', required String hello}) {
  String digits(String p) => p.replaceAll(RegExp('[^0-9]'), '');
  final web = website.isEmpty ? null : safeLink(website);
  return [
    if (whatsapp.isNotEmpty)
      (
        key: 'whatsapp',
        icon: Icons.chat_outlined,
        label: 'WhatsApp',
        text: whatsapp,
        // Written out, because Uri.https would write each space as +, which some apps show as it is.
        link: Uri.parse('https://wa.me/${digits(whatsapp)}?text=${Uri.encodeComponent(hello)}')
      ),
    if (phone.isNotEmpty)
      (key: 'call', icon: Icons.call_outlined, label: 'Call', text: phone, link: Uri(scheme: 'tel', path: '+${digits(phone)}')),
    if (email.isNotEmpty)
      (key: 'email', icon: Icons.mail_outline, label: 'Email', text: email, link: Uri(scheme: 'mailto', path: email)),
    if (web != null)
      (
        key: 'website',
        icon: Icons.public,
        label: 'Website',
        text: website.replaceFirst(RegExp('^https?://', caseSensitive: false), ''),
        link: web
      ),
  ];
}
