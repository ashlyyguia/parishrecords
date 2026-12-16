import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:parishrecord/providers/notification_provider.dart';
import 'package:parishrecord/widgets/notification_bell.dart';
import 'package:parishrecord/widgets/shell_top_bar.dart';

void main() {
  testWidgets('shows title and bell', (tester) async {
    await tester.pumpWidget(ProviderScope(
      overrides: [
        notificationsProvider.overrideWith((ref) async => []),
        currentUserRoleProvider.overrideWithValue('staff'),
      ],
      child: const MaterialApp(home: Scaffold(body: ShellTopBar(title: 'Requests'))),
    ));
    await tester.pump();
    expect(find.text('Requests'), findsOneWidget);
    expect(find.byType(NotificationBell), findsOneWidget);
    expect(tester.getSize(find.byType(ShellTopBar)).height, 64);
    await tester.pumpWidget(const SizedBox());
  });
}
