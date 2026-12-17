import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:parishrecord/models/notification.dart';
import 'package:parishrecord/providers/notification_provider.dart';
import 'package:parishrecord/screens/notifications/notifications_screen.dart';
import 'package:parishrecord/services/notifications_repository.dart';

/// Records the date range asked for and returns [ranged] for it.
class FakeRepo extends NotificationsRepository {
  FakeRepo({this.ranged = const []});
  final List<LocalNotification> ranged;
  final List<({DateTime? from, DateTime? to})> listCalls = [];
  final List<List<String>> bulkCalls = [];

  @override
  Future<List<LocalNotification>> listStrict({
    int limit = inboxFetchLimit,
    String? roleHint,
    DateTime? from,
    DateTime? to,
  }) async {
    listCalls.add((from: from, to: to));
    return ranged;
  }

  @override
  Future<void> bulkSetRead(List<String> ids, bool read) async =>
      bulkCalls.add(ids);
}

LocalNotification n(String id, {bool read = false, DateTime? at}) =>
    LocalNotification(
      id: id,
      title: 'Title $id',
      body: 'Body $id',
      createdAt: at ?? DateTime(2026, 12, 10, 9),
      read: read,
    );

final _all = [n('new1'), n('new2'), n('new3', read: true)];

List<Override> _overrides(FakeRepo repo) => [
  notificationsProvider.overrideWith((ref) async => _all),
  currentUserRoleProvider.overrideWithValue('staff'),
  notificationsRepositoryProvider.overrideWithValue(repo),
];

Future<ProviderContainer> pumpScreen(WidgetTester tester, FakeRepo repo) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: _overrides(repo),
      child: MaterialApp(
        builder: (context, child) => MediaQuery(
          // The test font (Ahem) is much wider than the real UI font.
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: const TextScaler.linear(0.5)),
          child: child!,
        ),
        home: const NotificationsScreen(),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return ProviderScope.containerOf(
    tester.element(find.byType(NotificationsScreen)),
  );
}

void main() {
  group('filteredNotificationsProvider', () {
    test('no date range: uses the cached inbox, no extra query', () async {
      final repo = FakeRepo();
      final c = ProviderContainer(overrides: _overrides(repo));
      addTearDown(c.dispose);
      c.listen(filteredNotificationsProvider, (_, _) {});

      final list = await c.read(filteredNotificationsProvider.future);
      expect(list.map((e) => e.id), ['new1', 'new2', 'new3']);
      expect(repo.listCalls, isEmpty);
    });

    test('date range: queries the repository with from/to', () async {
      final repo = FakeRepo(ranged: [n('old1', at: DateTime(2026, 3, 2))]);
      final c = ProviderContainer(overrides: _overrides(repo));
      addTearDown(c.dispose);
      c.listen(filteredNotificationsProvider, (_, _) {});

      c
          .read(notificationsDateRangeProvider.notifier)
          .setFrom(DateTime(2026, 3, 1));
      c.read(notificationsDateRangeProvider.notifier).setTo(DateTime(2026, 3, 31));

      final list = await c.read(filteredNotificationsProvider.future);
      expect(list.map((e) => e.id), ['old1']);
      expect(repo.listCalls.last.from, DateTime(2026, 3, 1));
      expect(repo.listCalls.last.to, DateTime(2026, 3, 31));
    });

    test('only one side set still filters', () async {
      final repo = FakeRepo();
      final c = ProviderContainer(overrides: _overrides(repo));
      addTearDown(c.dispose);
      c.listen(filteredNotificationsProvider, (_, _) {});

      c
          .read(notificationsDateRangeProvider.notifier)
          .setTo(DateTime(2026, 1, 15));
      await c.read(filteredNotificationsProvider.future);
      expect(repo.listCalls.single.from, isNull);
      expect(repo.listCalls.single.to, DateTime(2026, 1, 15));
    });
  });

  group('NotificationsScreen date filter', () {
    testWidgets('filter swaps the list, counts and mark-all scope', (
      tester,
    ) async {
      final repo = FakeRepo(
        ranged: [
          n('old1', at: DateTime(2026, 3, 2)),
          n('old2', read: true, at: DateTime(2026, 3, 5)),
        ],
      );
      final c = await pumpScreen(tester, repo);

      expect(find.text('From'), findsOneWidget);
      expect(find.text('To'), findsOneWidget);
      expect(find.text('Title new1'), findsOneWidget);
      expect(find.text('Mark all read'), findsOneWidget);

      c
          .read(notificationsDateRangeProvider.notifier)
          .setFrom(DateTime(2026, 3, 1));
      await tester.pumpAndSettle();

      expect(find.text('Title new1'), findsNothing);
      expect(find.text('Title old1'), findsOneWidget);
      expect(find.text('Mark shown as read'), findsOneWidget);
      // Unread tab count follows the filter (1 unread in range).
      expect(find.text('1'), findsNWidgets(2)); // Unread 1, Read 1

      await tester.tap(find.text('Mark shown as read'));
      await tester.pumpAndSettle();
      expect(repo.bulkCalls.single, ['old1']);

      // The bell badge still counts the whole inbox, not the filter.
      expect(await c.read(unreadNotificationsCountProvider.future), 2);
    });

    testWidgets('empty range shows a clear button that resets it', (
      tester,
    ) async {
      final repo = FakeRepo();
      final c = await pumpScreen(tester, repo);

      c
          .read(notificationsDateRangeProvider.notifier)
          .setFrom(DateTime(2020, 1, 1));
      c.read(notificationsDateRangeProvider.notifier).setTo(DateTime(2020, 1, 2));
      await tester.pumpAndSettle();

      expect(find.text('No notifications in this date range'), findsOneWidget);
      await tester.tap(find.text('Clear dates'));
      await tester.pumpAndSettle();

      expect(c.read(notificationsDateRangeProvider).isActive, isFalse);
      expect(find.text('Title new1'), findsOneWidget);
      expect(find.text('Mark all read'), findsOneWidget);
    });
  });
}
