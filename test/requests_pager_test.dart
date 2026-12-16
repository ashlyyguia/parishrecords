import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:parishrecord/services/requests_pager.dart';
import 'package:parishrecord/services/requests_repository.dart';

Map<String, dynamic> row(String id) => {'request_id': id};

void main() {
  test('refresh loads the first page', () async {
    final pager = RequestsPager(({from, to, cursor}) async =>
        RequestsPage(rows: [row('a')], cursor: 'c1', hasMore: true));
    await pager.refresh();
    expect(pager.rows.map((r) => r['request_id']), ['a']);
    expect(pager.hasMore, isTrue);
    expect(pager.loading, isFalse);
    expect(pager.error, isNull);
  });

  test('loadMore appends and passes the cursor', () async {
    final cursors = <Object?>[];
    final pager = RequestsPager(({from, to, cursor}) async {
      cursors.add(cursor);
      return cursor == null
          ? RequestsPage(rows: [row('a')], cursor: 'c1', hasMore: true)
          : RequestsPage(rows: [row('b')], cursor: 'c2', hasMore: false);
    });
    await pager.refresh();
    expect(await pager.loadMore(), isTrue);
    expect(cursors, [null, 'c1']);
    expect(pager.rows.map((r) => r['request_id']), ['a', 'b']);
    expect(pager.hasMore, isFalse);
  });

  test('setRange sends the dates and restarts from the first page', () async {
    final seen = <(DateTime?, DateTime?, Object?)>[];
    final pager = RequestsPager(({from, to, cursor}) async {
      seen.add((from, to, cursor));
      return RequestsPage(rows: [row('x')], cursor: 'c', hasMore: true);
    });
    await pager.refresh();
    await pager.loadMore();
    await pager.setRange(DateTime(2026, 1, 1), DateTime(2026, 1, 31));
    expect(seen.last, (DateTime(2026, 1, 1), DateTime(2026, 1, 31), null));
    expect(pager.rows.length, 1);
    await pager.refresh();
    expect(seen.last.$1, DateTime(2026, 1, 1)); // refresh keeps the range
  });

  test('a first-load failure sets error and clears rows', () async {
    final pager = RequestsPager(({from, to, cursor}) async => throw Exception('boom'));
    await pager.refresh();
    expect(pager.error, isNotNull);
    expect(pager.rows, isEmpty);
    expect(pager.loading, isFalse);
  });

  test('a loadMore failure keeps rows and returns false', () async {
    final pager = RequestsPager(({from, to, cursor}) async {
      if (cursor != null) throw Exception('boom');
      return RequestsPage(rows: [row('a')], cursor: 'c1', hasMore: true);
    });
    await pager.refresh();
    expect(await pager.loadMore(), isFalse);
    expect(pager.rows.length, 1);
    expect(pager.hasMore, isTrue);
    expect(pager.error, isNull);
  });

  test('a slower older load is dropped', () async {
    final slow = Completer<RequestsPage>();
    var calls = 0;
    final pager = RequestsPager(({from, to, cursor}) {
      calls++;
      if (calls == 1) return slow.future;
      return Future.value(
          RequestsPage(rows: [row('new')], cursor: null, hasMore: false));
    });
    final first = pager.refresh();
    await pager.setRange(DateTime(2026), null);
    slow.complete(RequestsPage(rows: [row('old')], cursor: null, hasMore: false));
    await first;
    expect(pager.rows.map((r) => r['request_id']), ['new']);
  });

  test('setRange clears rows and cursor while the new range loads', () async {
    Completer<RequestsPage>? pending;
    final pager = RequestsPager(({from, to, cursor}) {
      if (pending != null) return pending!.future;
      return Future.value(
          RequestsPage(rows: [row('a')], cursor: 'c1', hasMore: true));
    });
    await pager.refresh();
    expect(pager.rows, isNotEmpty);
    expect(pager.hasMore, isTrue);

    pending = Completer<RequestsPage>();
    final reload = pager.setRange(DateTime(2026, 2, 1), DateTime(2026, 2, 28));
    expect(pager.rows, isEmpty);
    expect(pager.hasMore, isFalse);
    expect(pager.loading, isTrue);

    pending.complete(RequestsPage(rows: [row('b')], cursor: null, hasMore: false));
    await reload;
    expect(pager.rows.map((r) => r['request_id']), ['b']);
    expect(pager.loading, isFalse);
  });
}
