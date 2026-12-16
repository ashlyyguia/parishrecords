import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Shells and the inbox route each must no longer list in its sidebar.
const shells = {
  'lib/screens/admin/enhanced_admin_shell.dart': '/admin/notifications',
  'lib/screens/staff/staff_shell.dart': '/staff/notifications',
  'lib/screens/chapel/chapel_shell.dart': '/chapel/notifications',
  'lib/screens/finance/finance_shell.dart': '/finance/notifications',
  'lib/screens/user/user_shell.dart': '/user/notifications',
};

void main() {
  for (final entry in shells.entries) {
    group(entry.key, () {
      final src = File(entry.key).readAsStringSync();

      test('has no Notifications nav item', () {
        final navItem = RegExp(r"_NavItem\(\s*'Notifications'");
        // Admin keeps one non-nav _NavItem for the page title; it must be
        // the static _notificationsPageItem, not part of the nav lists.
        final matches = navItem.allMatches(src).length;
        final allowed = src.contains('_notificationsPageItem') ? 1 : 0;
        expect(matches, allowed);
      });

      test('mounts NotificationBell', () {
        expect(src.contains('NotificationBell('), isTrue);
      });

      test('no sidebar unread badge logic remains', () {
        expect(src.contains("item.route == '${entry.value}'"), isFalse);
      });
    });
  }

  test('user shell highlights nothing and titles /user/notifications', () {
    final src = File('lib/screens/user/user_shell.dart').readAsStringSync();
    expect(
      RegExp(r"startsWith\('/user/notifications'\)\) return -1").hasMatch(src),
      isTrue,
    );
    expect(src.contains("'Notifications'"), isTrue);
  });

  test('dead AdminShell file is removed', () {
    expect(File('lib/screens/admin/admin_shell.dart').existsSync(), isFalse);
  });
}
