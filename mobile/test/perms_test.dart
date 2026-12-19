import 'package:flutter_test/flutter_test.dart';
import 'package:anchorclub_mobile/src/points_api.dart';

void main() {
  test('uses the list from the server when there is one', () {
    final p = Perms.of(PointsResult({'ok': true, 'is_admin': true, 'permissions': ['points.topup', 'points.view_all']}));
    expect(p.can('points.topup'), isTrue);
    expect(p.can('points.freeze'), isFalse);
  });

  test('before database step 014: role defaults', () {
    final admin = Perms.of(PointsResult({'ok': true, 'is_admin': true}));
    expect(admin.can('points.freeze'), isTrue);
    expect(admin.can('points.create'), isFalse);
    final sa = Perms.of(PointsResult({'ok': true, 'is_admin': true, 'is_super_admin': true}));
    expect(sa.can('points.create'), isTrue);
    expect(sa.can('points.request_stock'), isFalse);
    final member = Perms.of(PointsResult({'ok': true}));
    expect(member.can('points.send'), isTrue);
    expect(member.can('points.view_all'), isFalse);
  });
}
