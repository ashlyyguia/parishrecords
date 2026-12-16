import 'package:flutter_test/flutter_test.dart';
import 'package:parishrecord/app/notification_routes.dart';
import 'package:parishrecord/models/notification.dart';

void main() {
  test('admin: /staff/requests maps to /admin/requests', () {
    expect(
      sanitizeNotificationRoute('/staff/requests', 'admin'),
      '/admin/requests',
    );
  });

  test('admin: /staff/records maps to /admin/records', () {
    expect(
      sanitizeNotificationRoute('/staff/records', 'admin'),
      '/admin/records',
    );
  });

  test('staff keeps /staff/requests', () {
    expect(
      sanitizeNotificationRoute('/staff/requests', 'staff'),
      '/staff/requests',
    );
  });

  test('admin tap on request notification with /staff route lands in admin', () {
    final n = LocalNotification(
      id: 'n1',
      title: 'New certificate request',
      body: 'A parishioner submitted a request',
      createdAt: DateTime(2026, 12, 16),
      type: 'request',
      route: '/staff/requests',
    );
    expect(
      resolveNotificationTapRoute(notification: n, userRole: 'admin'),
      '/admin/requests',
    );
  });
}
