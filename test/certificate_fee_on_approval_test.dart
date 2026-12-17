import 'package:flutter_test/flutter_test.dart';
import 'package:parishrecord/services/certificate_fee_repository.dart';
import 'package:parishrecord/services/requests_repository.dart';

void main() {
  group('feeKeyForRequestType', () {
    test('maps request types to the fee settings keys', () {
      expect(RequestsRepository.feeKeyForRequestType('baptism'), 'Baptism');
      expect(RequestsRepository.feeKeyForRequestType(' Marriage '), 'Marriage');
      expect(
        RequestsRepository.feeKeyForRequestType('confirmation'),
        'Confirmation',
      );
      expect(RequestsRepository.feeKeyForRequestType('death'), 'Death');
      expect(RequestsRepository.feeKeyForRequestType('funeral'), 'Death');
      expect(RequestsRepository.feeKeyForRequestType('good_moral'), 'Good Moral');
      expect(RequestsRepository.feeKeyForRequestType('no_record'), 'No Record');
    });

    test('unknown or empty types have no fee', () {
      expect(RequestsRepository.feeKeyForRequestType(''), isNull);
      expect(RequestsRepository.feeKeyForRequestType('certificate'), isNull);
    });
  });

  group('certificateFeeEntry', () {
    const fees = {'Baptism': 500.0, 'Marriage': 1000.0, 'Death': 0.0};

    test('builds a pending certificate fee linked to the request', () {
      final entry = RequestsRepository.certificateFeeEntry(
        requestId: 'req1',
        request: {
          'request_type': 'baptism',
          'submitted_by_name': 'Juan Dela Cruz',
          'certificate_for_name': 'Maria Dela Cruz',
          'created_by_uid': 'parishioner1',
        },
        fees: fees,
        recordedByUid: 'staff1',
      );
      expect(entry, isNotNull);
      expect(entry!['amount'], 500.0);
      expect(entry['campaign'], 'certificate');
      expect(entry['certificate_type'], 'Baptism');
      expect(entry['method'], 'cash');
      expect(entry['donor_name'], 'Juan Dela Cruz');
      expect(entry['certificate_for_name'], 'Maria Dela Cruz');
      expect(entry['donor_id'], 'staff1');
      expect(entry['request_id'], 'req1');
      expect(entry['source'], 'certificate_request');
      expect(entry['reconciled'], isFalse);
      expect(entry['anonymous'], isFalse);
      expect(entry['online'], isFalse);
      expect(entry['payment_status'], 'pending_payment');
      expect(FeePaymentStatus.isAwaitingPayment(entry), isTrue);
      expect(entry['requester_uid'], 'parishioner1');
      expect(entry['request_type'], 'baptism');
    });

    test('falls back to the requester name when no submitter is stored', () {
      final entry = RequestsRepository.certificateFeeEntry(
        requestId: 'req2',
        request: {'request_type': 'marriage', 'requester_name': 'Ana & Ben'},
        fees: fees,
        recordedByUid: 'staff1',
      );
      expect(entry!['donor_name'], 'Ana & Ben');
      expect(entry['certificate_for_name'], 'Ana & Ben');
      expect(entry['amount'], 1000.0);
    });

    test('certificate_for_name is null when the request names nobody', () {
      final entry = RequestsRepository.certificateFeeEntry(
        requestId: 'req3',
        request: {'request_type': 'baptism', 'submitted_by_name': 'Juan'},
        fees: fees,
        recordedByUid: 'staff1',
      );
      expect(entry!['certificate_for_name'], isNull);
    });

    test('no entry when the type has no fee or the fee is zero', () {
      expect(
        RequestsRepository.certificateFeeEntry(
          requestId: 'r',
          request: {'request_type': 'confirmation'},
          fees: fees,
          recordedByUid: 's',
        ),
        isNull,
      );
      expect(
        RequestsRepository.certificateFeeEntry(
          requestId: 'r',
          request: {'request_type': 'death'},
          fees: fees,
          recordedByUid: 's',
        ),
        isNull,
      );
    });
  });

  group('certificateForLabel', () {
    test('shows the stored name, trimmed', () {
      expect(
        CertificateFeeRepository.certificateForLabel(
          {'certificate_for_name': '  Maria Dela Cruz '},
        ),
        'Maria Dela Cruz',
      );
    });

    test('shows a dash when the entry has no name', () {
      expect(CertificateFeeRepository.certificateForLabel({}), '—');
      expect(
        CertificateFeeRepository.certificateForLabel(
          {'certificate_for_name': '  '},
        ),
        '—',
      );
    });
  });
}
