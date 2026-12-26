import 'package:flutter/foundation.dart';

import 'news_links.dart';

/// This app's own version. The same as in pubspec.yaml; test/app_version_test.dart checks it.
const appVersion = '0.14.0';
const appBuild = 15;

/// The kind of phone, as the database names it (step 026).
String get platformName => defaultTargetPlatform == TargetPlatform.iOS ? 'iphone' : 'android';

const _builtWith = String.fromEnvironment('SITE_URL', defaultValue: 'https://momomozakiki.github.io/AnchorClub/');

/// What the club says about the app: whether there is a newer one, and where the website is.
class AppNews {
  const AppNews({this.version, this.notes, this.tooOld = false, this.site = _builtWith});

  /// The newer version, or null when this one is the newest.
  final String? version;
  final String? notes;

  /// The club asks for the update at each start.
  final bool tooOld;
  final String site;

  static AppNews parse(Object? answer) {
    if (answer is! Map || answer['ok'] != true) return const AppNews();
    final site = answer['site'], version = answer['version'], notes = answer['notes'];
    final newer = answer['newer'] == true && version is String;
    return AppNews(
      version: newer ? version : null,
      notes: newer && notes is String ? notes : null,
      tooOld: newer && answer['too_old'] == true,
      site: site is String && site.startsWith('https://') && site.endsWith('/') && safeLink(site) != null ? site : _builtWith,
    );
  }

  /// A page of the website, such as "privacy".
  Uri page(String name) => Uri.parse('$site#$name');
}
