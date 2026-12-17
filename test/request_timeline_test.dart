import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:parishrecord/providers/user_providers.dart';
import 'package:parishrecord/screens/user/user_request_detail_screen.dart';
import 'package:parishrecord/utils/request_timeline.dart';

Timestamp _t(int day, [int hour = 9]) =>
    Timestamp.fromDate(DateTime(2026, 12, day, hour));

List<String> _keys(RequestTimeline t) => [for (final e in t.entries) e.key];

void main() {
  final completed = <String, dynamic>{
    'status': 'completed',
    'requested_at': _t(1),
    'chapel_status': 'verified',
    'chapel_verified_at': _t(2),
    'verification': {'verified_at': _t(3), 'verified_by_name': 'Ana'},
    'approved_at': _t(4),
    'fee_amount': 900,
    'paid_at': _t(5),
    'printed_at': _t(6),
    'ready_at': _t(7),
    'released_at': _t(8),
  };

  test('completed request lists every step, newest first', () {
    final t = RequestTimeline.fromRequest(completed);
    expect(_keys(t), [
      'completed',
      'ready',
      'printing',
      'paid',
      'approved',
      'verified',
      'chapel',
      'submitted',
    ]);
    expect(t.entries.first.at, DateTime(2026, 12, 8, 9));
    expect(t.entries.every((e) => e.state == TimelineState.done), isTrue);
    expect(t.nextStep, isNull);
    final verified = t.entries.firstWhere((e) => e.key == 'verified');
    expect(verified.note, 'Verified by Ana');
    final paid = t.entries.firstWhere((e) => e.key == 'paid');
    expect(paid.note, '₱900 paid');
  });

  test('pending payment: current step on top, next is payment', () {
    final t = RequestTimeline.fromRequest({
      'status': 'pending_payment',
      'requested_at': _t(1),
      'verification': {'verified_at': _t(3)},
      'approved_at': _t(4),
      'fee_amount': 500,
    });
    expect(_keys(t), ['approved', 'verified', 'submitted']);
    expect(t.entries.first.state, TimelineState.current);
    expect(t.entries.first.label, contains('pending for payment'));
    expect(t.nextStep, 'Payment at the parish office');
  });

  test('rejected request ends on the reason, nothing next', () {
    final t = RequestTimeline.fromRequest({
      'status': 'rejected',
      'requested_at': _t(1),
      'verification': {'verified_at': _t(3)},
      'processed_at': _t(4),
      'rejected_at': _t(5),
      'status_note': 'Record not found',
    });
    expect(_keys(t), ['rejected', 'verified', 'submitted']);
    expect(t.entries.first.state, TimelineState.stopped);
    expect(t.entries.first.note, 'Record not found');
    expect(t.entries.first.at, DateTime(2026, 12, 5, 9));
    expect(t.nextStep, isNull);
  });

  test('older rejections fall back to processed_at', () {
    final t = RequestTimeline.fromRequest({
      'status': 'rejected',
      'requested_at': _t(1),
      'processed_at': _t(4),
    });
    expect(t.entries.first.at, DateTime(2026, 12, 4, 9));
  });

  test('cancelled request', () {
    final t = RequestTimeline.fromRequest({
      'status': 'cancelled',
      'requested_at': _t(1),
      'cancelled_at': _t(2),
    });
    expect(_keys(t), ['cancelled', 'submitted']);
    expect(t.entries.first.state, TimelineState.stopped);
  });

  test('returned by the Chapel President shows the note', () {
    final t = RequestTimeline.fromRequest({
      'status': 'pending',
      'requested_at': _t(1),
      'chapel_status': 'returned',
      'chapel_verified_at': _t(2),
      'chapel_note': 'Wrong barangay',
    });
    expect(_keys(t), ['chapel_returned', 'submitted']);
    expect(t.entries.first.note, 'Wrong barangay');
    expect(t.nextStep, isNull);
  });

  test('waiting on the Chapel President', () {
    final t = RequestTimeline.fromRequest({
      'status': 'pending',
      'requested_at': _t(1),
      'chapel_status': 'pending',
    });
    expect(_keys(t), ['submitted']);
    expect(t.entries.single.state, TimelineState.current);
    expect(t.nextStep, 'Confirmation by your Chapel President');
  });

  test('no-fee certificate has no payment step', () {
    final t = RequestTimeline.fromRequest({
      'status': 'printing',
      'requested_at': _t(1),
      'approved_at': _t(4),
      'printed_at': _t(6),
    });
    expect(_keys(t), ['printing', 'approved', 'verified', 'submitted']);
    expect(t.entries[1].label, 'Approved');
    // Reached but saved no date (older verification).
    expect(t.entries[2].at, isNull);
  });

  test('older requests show reached steps without a date', () {
    final t = RequestTimeline.fromRequest({
      'status': 'paid',
      'requested_at': '2026-11-02T10:00:00.000',
      'fee_amount': 500,
    });
    expect(_keys(t), ['paid', 'approved', 'verified', 'submitted']);
    expect(t.entries.first.at, isNull);
    expect(t.entries.last.at, DateTime(2026, 11, 2, 10));
    expect(t.nextStep, 'Certificate printing');
  });

  testWidgets('detail screen shows the timeline instead of the empty text',
      (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          requestDetailProvider('r1').overrideWith(
            (ref) async => {
              ...completed,
              'request_id': 'r1',
              'request_type': 'marriage',
              'certificate_for_name': 'Ana & Ben',
            },
          ),
        ],
        child: const MaterialApp(home: UserRequestDetailScreen(requestId: 'r1')),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('No timeline updates yet.'), findsNothing);
    expect(find.text('Released – request completed'), findsOneWidget);
    expect(find.text('Request submitted'), findsOneWidget);
    final top = tester.getTopLeft(find.byKey(const ValueKey('timeline-completed')));
    final bottom =
        tester.getTopLeft(find.byKey(const ValueKey('timeline-submitted')));
    expect(top.dy, lessThan(bottom.dy));
  });
}
