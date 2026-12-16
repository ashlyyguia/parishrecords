import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:parishrecord/models/notification.dart';
import 'package:parishrecord/providers/notification_provider.dart';
import 'package:parishrecord/services/notifications_repository.dart';
import 'package:parishrecord/widgets/notification_bell.dart';

class FakeRepo extends NotificationsRepository {
  FakeRepo({this.hangSetRead = false});
  final bool hangSetRead;
  final List<String> setReadIds = [];
  final List<List<String>> bulkCalls = [];
  @override
  Future<void> setRead(String id, bool read) {
    setReadIds.add(id);
    return hangSetRead ? Completer<void>().future : Future.value();
  }
  @override
  Future<void> bulkSetRead(List<String> ids, bool read) async => bulkCalls.add(ids);
}

LocalNotification n(String id, {bool read = false, String? type}) => LocalNotification(
      id: id,
      title: 'Title $id',
      body: 'Body $id',
      createdAt: DateTime.now().subtract(const Duration(minutes: 5)),
      read: read,
      type: type,
    );

Future<FakeRepo> pumpBell(
  WidgetTester tester,
  List<LocalNotification> list, {
  bool hangSetRead = false,
}) async {
  final repo = FakeRepo(hangSetRead: hangSetRead);
  final router = GoRouter(
    initialLocation: '/staff/dashboard',
    routes: [
      GoRoute(
        path: '/staff/dashboard',
        builder: (_, _) => const Scaffold(
          body: Align(alignment: Alignment.topRight, child: NotificationBell()),
        ),
      ),
      GoRoute(path: '/staff/requests', builder: (_, _) => const Text('REQUESTS PAGE')),
      GoRoute(path: '/staff/notifications', builder: (_, _) => const Text('INBOX PAGE')),
    ],
  );
  await tester.pumpWidget(ProviderScope(
    overrides: [
      notificationsProvider.overrideWith((ref) async => list),
      currentUserRoleProvider.overrideWithValue('staff'),
      notificationsRepositoryProvider.overrideWithValue(repo),
    ],
    child: MaterialApp.router(
      routerConfig: router,
      builder: (context, child) => MediaQuery(
        // The test font (Ahem) is far wider than the real UI font; halve the
        // text scale so the fixed "Notifications" header title fits.
        data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(0.5)),
        child: child!,
      ),
    ),
  ));
  await tester.pumpAndSettle();
  return repo;
}

void main() {
  testWidgets('badge shows unread count', (tester) async {
    await pumpBell(tester, [n('a'), n('b'), n('c', read: true)]);
    expect(find.text('2'), findsOneWidget);
    expect(find.byTooltip('Notifications'), findsOneWidget);
  });

  testWidgets('tap opens panel; tapping unread row marks read and navigates', (tester) async {
    final repo = await pumpBell(tester, [n('a', type: 'request')]);
    await tester.tap(find.byTooltip('Notifications'));
    await tester.pumpAndSettle();
    expect(find.text('Title a'), findsOneWidget);
    await tester.tap(find.text('Title a'));
    await tester.pumpAndSettle();
    expect(repo.setReadIds, ['a']);
    expect(find.text('REQUESTS PAGE'), findsOneWidget);
  });

  testWidgets('navigates even when setRead never completes', (tester) async {
    final repo = await pumpBell(
      tester,
      [n('a', type: 'request')],
      hangSetRead: true,
    );
    await tester.tap(find.byTooltip('Notifications'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Title a'));
    await tester.pumpAndSettle();
    expect(repo.setReadIds, ['a']);
    expect(find.text('REQUESTS PAGE'), findsOneWidget);
  });

  testWidgets('read row with no target goes to the inbox without setRead', (tester) async {
    final repo = await pumpBell(tester, [n('a', read: true, type: 'misc')]);
    await tester.tap(find.byTooltip('Notifications'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Title a'));
    await tester.pumpAndSettle();
    expect(repo.setReadIds, isEmpty);
    expect(find.text('INBOX PAGE'), findsOneWidget);
  });

  testWidgets('mark all as read sends exactly the unread ids', (tester) async {
    final repo = await pumpBell(tester, [n('a'), n('b', read: true), n('c')]);
    await tester.tap(find.byTooltip('Notifications'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Mark all as read'));
    await tester.pumpAndSettle();
    expect(repo.bulkCalls.single.toSet(), {'a', 'c'});
  });

  testWidgets('see all goes to the role inbox', (tester) async {
    await pumpBell(tester, [n('a')]);
    await tester.tap(find.byTooltip('Notifications'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('See all notifications'));
    await tester.pumpAndSettle();
    expect(find.text('INBOX PAGE'), findsOneWidget);
  });
}
