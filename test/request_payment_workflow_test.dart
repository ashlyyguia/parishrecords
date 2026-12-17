import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:parishrecord/services/requests_repository.dart';
import 'package:parishrecord/services/user_requests_repository.dart';

void main() {
  group('RequestStatus.canStaffMove', () {
    test('follows paid -> printing -> ready -> completed', () {
      expect(RequestStatus.canStaffMove('paid', 'printing'), isTrue);
      expect(RequestStatus.canStaffMove('printing', 'ready'), isTrue);
      expect(RequestStatus.canStaffMove('ready', 'completed'), isTrue);
    });

    test('legacy approved requests can be printed', () {
      expect(RequestStatus.canStaffMove('approved', 'printing'), isTrue);
    });

    test('cannot print before payment or skip steps', () {
      expect(RequestStatus.canStaffMove('pending_payment', 'printing'), isFalse);
      expect(RequestStatus.canStaffMove('verified', 'printing'), isFalse);
      expect(RequestStatus.canStaffMove('paid', 'ready'), isFalse);
      expect(RequestStatus.canStaffMove('paid', 'completed'), isFalse);
      expect(RequestStatus.canStaffMove('printing', 'completed'), isFalse);
      expect(RequestStatus.canStaffMove('completed', 'printing'), isFalse);
    });
  });

  group('RequestStatus.nextStaffStep', () {
    test('offers the next office action', () {
      expect(RequestStatus.nextStaffStep('paid')?.status, 'printing');
      expect(RequestStatus.nextStaffStep('approved')?.status, 'printing');
      expect(RequestStatus.nextStaffStep('printing')?.status, 'ready');
      expect(RequestStatus.nextStaffStep('ready')?.status, 'completed');
    });

    test('nothing to do while waiting on payment or when finished', () {
      for (final s in [
        'pending',
        'verified',
        'pending_payment',
        'completed',
        'rejected',
        'cancelled',
      ]) {
        expect(RequestStatus.nextStaffStep(s), isNull, reason: s);
      }
    });
  });

  test('isApprovedOrLater covers every step after approval', () {
    for (final s in [
      'approved',
      'pending_payment',
      'paid',
      'printing',
      'ready',
      'completed',
    ]) {
      expect(RequestStatus.isApprovedOrLater(s), isTrue, reason: s);
    }
    for (final s in ['pending', 'verified', 'rejected', 'cancelled']) {
      expect(RequestStatus.isApprovedOrLater(s), isFalse, reason: s);
    }
  });

  group('FeePaymentStatus', () {
    test('only pending_payment fees are awaiting payment', () {
      expect(
        FeePaymentStatus.isAwaitingPayment({'payment_status': 'pending_payment'}),
        isTrue,
      );
      expect(FeePaymentStatus.isAwaitingPayment({'payment_status': 'paid'}), isFalse);
      // Hand-entered and older fees have no field and count as paid.
      expect(FeePaymentStatus.isAwaitingPayment({}), isFalse);
    });

    test('labels', () {
      expect(
        FeePaymentStatus.label({'payment_status': 'pending_payment'}),
        'Pending for Payment',
      );
      expect(FeePaymentStatus.label({}), 'Payment Received');
    });
  });

  group('paymentReceivedPatch', () {
    test('marks the fee paid and keeps the approval time', () {
      final approvedAt = Timestamp.fromDate(DateTime(2026, 12, 1));
      final patch = RequestsRepository.paymentReceivedPatch(
        {'created_at': approvedAt},
        method: 'gcash',
        byUid: 'fin1',
      );
      expect(patch['payment_status'], 'paid');
      expect(patch['method'], 'gcash');
      expect(patch['payment_received_by'], 'fin1');
      expect(patch['approved_at'], approvedAt);
      expect(patch['created_at'], isA<FieldValue>());
    });

    test('does not overwrite an existing approval time', () {
      final patch = RequestsRepository.paymentReceivedPatch(
        {'approved_at': 'x', 'created_at': 'y'},
        method: ' ',
        byUid: 'fin1',
      );
      expect(patch.containsKey('approved_at'), isFalse);
      expect(patch['method'], 'cash');
    });
  });

  group('notificationForStatus', () {
    test('approval asks the parishioner to pay', () {
      final copy = RequestsRepository.notificationForStatus(
        status: 'pending_payment',
        typeLabel: 'Baptism',
        requesterName: 'Juan',
        amount: 500,
      );
      expect(copy.title, 'Ready for payment');
      expect(copy.body, contains('₱500'));
      expect(copy.body, contains('parish office'));
      expect(copy.body, isNot(contains('5 minutes')));
    });

    test('payment received mentions printing', () {
      final copy = RequestsRepository.notificationForStatus(
        status: 'paid',
        typeLabel: 'Baptism',
        amount: 500,
      );
      expect(copy.title, 'Payment received');
      expect(copy.body, contains('printing'));
    });

    test('ready and completed differ', () {
      final ready = RequestsRepository.notificationForStatus(
        status: 'ready',
        typeLabel: 'Baptism',
      );
      final done = RequestsRepository.notificationForStatus(
        status: 'completed',
        typeLabel: 'Baptism',
      );
      expect(ready.body, contains('ready for pickup'));
      expect(done.body, contains('released'));
    });

    test('printing is not sent to the parishioner', () {
      expect(RequestsRepository.notifiesParishioner('printing'), isFalse);
      expect(RequestsRepository.notifiesParishioner('pending_payment'), isTrue);
      expect(RequestsRepository.notifiesParishioner('ready'), isTrue);
      expect(RequestsRepository.notifiesParishioner('completed'), isTrue);
    });
  });

  group('My Requests tabs', () {
    test('only finished or closed requests are Completed', () {
      expect(UserRequestsRepository.filterBucket('completed'), 'completed');
      expect(UserRequestsRepository.filterBucket('rejected'), 'completed');
      expect(UserRequestsRepository.filterBucket('cancelled'), 'completed');
      for (final s in ['verified', 'pending_payment', 'paid', 'printing', 'ready']) {
        expect(UserRequestsRepository.filterBucket(s), 'processing', reason: s);
      }
      expect(UserRequestsRepository.filterBucket('pending'), 'pending');
    });

    test('status labels', () {
      expect(UserRequestsRepository.statusLabel('pending_payment'), 'Pending for Payment');
      expect(UserRequestsRepository.statusLabel('paid'), 'Payment Received');
      expect(UserRequestsRepository.statusLabel('printing'), 'Printing');
      expect(UserRequestsRepository.statusLabel('ready'), 'Ready for Release');
      expect(UserRequestsRepository.statusLabel('completed'), 'Completed');
    });
  });

  test('parishionerGuidance explains the payment step', () {
    final text = RequestsRepository.parishionerGuidance({
      'status': 'pending_payment',
      'request_type': 'marriage',
      'submitted_by_name': 'Ana',
      'fee_amount': 900,
    });
    expect(text, contains('ready for payment'));
    expect(text, contains('₱900'));
  });
}
