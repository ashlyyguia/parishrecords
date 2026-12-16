import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:parishrecord/models/notification.dart';
import 'package:parishrecord/widgets/notification_panel.dart';

LocalNotification n(String id, {int minutesAgo = 0, bool read = false, bool archived = false}) =>
    LocalNotification(
      id: id,
      title: 'Title $id',
      body: 'Body $id',
      createdAt: DateTime(2026, 12, 16, 12).subtract(Duration(minutes: minutesAgo)),
      read: read,
      archived: archived,
    );

Future<void> pumpPanel(
  WidgetTester tester,
  AsyncValue<List<LocalNotification>> value, {
  ValueChanged<LocalNotification>? onOpen,
  VoidCallback? onMarkAllRead,
  VoidCallback? onSeeAll,
  VoidCallback? onRetry,
}) {
  return tester.pumpWidget(MaterialApp(
    home: Scaffold(
      body: NotificationPanel(
        notifications: value,
        now: DateTime(2026, 12, 16, 12),
        onOpen: onOpen ?? (_) {},
        onMarkAllRead: onMarkAllRead ?? () {},
        onSeeAll: onSeeAll ?? () {},
        onRetry: onRetry ?? () {},
      ),
    ),
  ));
}

void main() {
  test('visibleItems drops archived, sorts newest first, caps at 8', () {
    final all = [
      for (var i = 0; i < 10; i++) n('$i', minutesAgo: i * 10),
      n('arch', minutesAgo: 0, archived: true),
    ]..shuffle();
    final visible = NotificationPanel.visibleItems(all);
    expect(visible.length, 8);
    expect(visible.first.id, '0');
    expect(visible.any((e) => e.archived), isFalse);
    expect(visible.map((e) => e.id).toList(), ['0', '1', '2', '3', '4', '5', '6', '7']);
  });

  test('unreadCount ignores read and archived', () {
    expect(
      NotificationPanel.unreadCount([n('a'), n('b', read: true), n('c', archived: true)]),
      1,
    );
  });

  testWidgets('shows header count, rows with time, and mark all', (tester) async {
    var markAll = 0;
    await pumpPanel(
      tester,
      AsyncValue.data([n('a', minutesAgo: 5), n('b', minutesAgo: 120, read: true)]),
      onMarkAllRead: () => markAll++,
    );
    expect(find.text('Notifications'), findsOneWidget);
    expect(find.text('1 unread'), findsOneWidget);
    expect(find.text('Title a'), findsOneWidget);
    expect(find.text('5m'), findsOneWidget);
    expect(find.text('2h'), findsOneWidget);
    await tester.tap(find.text('Mark all as read'));
    expect(markAll, 1);
  });

  testWidgets('hides mark all when nothing is unread', (tester) async {
    await pumpPanel(tester, AsyncValue.data([n('a', read: true)]));
    expect(find.text('Mark all as read'), findsNothing);
    expect(find.textContaining('unread'), findsNothing);
  });

  testWidgets('tapping a row calls onOpen with that notification', (tester) async {
    LocalNotification? opened;
    await pumpPanel(tester, AsyncValue.data([n('a'), n('b', minutesAgo: 1)]),
        onOpen: (x) => opened = x);
    await tester.tap(find.text('Title b'));
    expect(opened?.id, 'b');
  });

  testWidgets('empty state', (tester) async {
    await pumpPanel(tester, const AsyncValue.data([]));
    expect(find.text("You're all caught up"), findsOneWidget);
  });

  testWidgets('error state with retry', (tester) async {
    var retried = 0;
    await pumpPanel(tester, AsyncValue.error(Exception('x'), StackTrace.empty),
        onRetry: () => retried++);
    expect(find.text("Couldn't load notifications"), findsOneWidget);
    await tester.tap(find.text('Retry'));
    expect(retried, 1);
  });

  testWidgets('loading state without previous data shows spinner', (tester) async {
    await pumpPanel(tester, const AsyncValue.loading());
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
  });

  testWidgets('see all calls onSeeAll', (tester) async {
    var seeAll = 0;
    await pumpPanel(tester, AsyncValue.data([n('a')]), onSeeAll: () => seeAll++);
    await tester.tap(find.text('See all notifications'));
    expect(seeAll, 1);
  });
}
