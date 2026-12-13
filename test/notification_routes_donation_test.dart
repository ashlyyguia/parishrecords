import 'package:flutter_test/flutter_test.dart';
import 'package:parishrecord/app/notification_routes.dart';

void main() {
  test('donations route per role', () {
    expect(donationsRouteForRole('finance'), '/finance/donations');
    expect(donationsRouteForRole('admin'), '/admin/donations');
    expect(donationsRouteForRole('parishioner'), '/user/donations');
    expect(donationsRouteForRole('user'), '/user/donations');
    expect(donationsRouteForRole(null), '/user/donations');
    expect(donationsRouteForRole('staff'), isNull);
    expect(donationsRouteForRole('chapel_president'), isNull);
  });

  test('parishioner keeps an explicit /user/donations route', () {
    expect(
      sanitizeNotificationRoute('/user/donations', 'parishioner'),
      '/user/donations',
    );
  });
}
