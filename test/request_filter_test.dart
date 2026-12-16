import 'package:flutter_test/flutter_test.dart';
import 'package:parishrecord/utils/request_filter.dart';

Map<String, dynamic> req({
  String id = 'abc123',
  String type = 'baptism',
  String status = 'pending',
  String forName = 'Maria Santos',
  String submittedBy = 'Jose Santos',
  String requestedAt = '2026-06-15T10:00:00.000',
}) => {
  'request_id': id,
  'request_type': type,
  'status': status,
  'certificate_for_name': forName,
  'requester_name': forName,
  'submitted_by_name': submittedBy,
  'requested_at': requestedAt,
};

void main() {
  group('search', () {
    test('matches the name on the certificate', () {
      expect(const RequestFilter(query: 'maria').matches(req()), isTrue);
    });
    test('matches the submitter', () {
      expect(const RequestFilter(query: 'JOSE').matches(req()), isTrue);
    });
    test('matches the type label and the raw type', () {
      expect(
        const RequestFilter(query: 'death / fun').matches(req(type: 'funeral')),
        isTrue,
      );
      expect(const RequestFilter(query: 'bapt').matches(req()), isTrue);
    });
    test('does not match the request id', () {
      expect(const RequestFilter(query: 'abc123').matches(req()), isFalse);
    });
    test('blank query matches everything', () {
      expect(const RequestFilter(query: '   ').matches(req()), isTrue);
    });
  });

  group('status', () {
    test('matches the chosen status, case-insensitive', () {
      expect(
        const RequestFilter(status: 'approved').matches(req(status: 'Approved')),
        isTrue,
      );
      expect(const RequestFilter(status: 'approved').matches(req()), isFalse);
    });
    test('a missing status counts as pending', () {
      final r = req()..remove('status');
      expect(const RequestFilter(status: 'pending').matches(r), isTrue);
    });
  });

  group('type', () {
    test('matches the chosen type', () {
      expect(const RequestFilter(type: 'marriage').matches(req(type: 'marriage')), isTrue);
      expect(const RequestFilter(type: 'marriage').matches(req()), isFalse);
    });
    test('death also matches funeral', () {
      expect(const RequestFilter(type: 'death').matches(req(type: 'funeral')), isTrue);
      expect(const RequestFilter(type: 'death').matches(req(type: 'death')), isTrue);
    });
    test('other types show only under all', () {
      expect(const RequestFilter(type: 'baptism').matches(req(type: 'good_moral')), isFalse);
      expect(const RequestFilter().matches(req(type: 'good_moral')), isTrue);
    });
  });

  group('dates', () {
    test('includes a request late on the to day', () {
      final f = RequestFilter(to: DateTime(2026, 6, 15));
      expect(f.matches(req(requestedAt: '2026-06-15T23:59:00.000')), isTrue);
      expect(f.matches(req(requestedAt: '2026-06-16T00:00:00.000')), isFalse);
    });
    test('excludes a request the day before from', () {
      final f = RequestFilter(from: DateTime(2026, 6, 15));
      expect(f.matches(req(requestedAt: '2026-06-14T23:59:00.000')), isFalse);
      expect(f.matches(req(requestedAt: '2026-06-15T00:00:00.000')), isTrue);
    });
    test('a request with no date fails only when a date filter is set', () {
      final r = req(requestedAt: '');
      expect(const RequestFilter().matches(r), isTrue);
      expect(RequestFilter(from: DateTime(2026)).matches(r), isFalse);
    });
    test('falls back to created_at', () {
      final r = req(requestedAt: '')..['created_at'] = '2026-06-15T10:00:00.000';
      expect(RequestFilter.requestDate(r), DateTime(2026, 6, 15, 10));
    });
  });

  test('all set filters must pass', () {
    final f = RequestFilter(
      query: 'maria',
      status: 'pending',
      type: 'baptism',
      from: DateTime(2026, 6, 1),
      to: DateTime(2026, 6, 30),
    );
    expect(f.matches(req()), isTrue);
    expect(f.matches(req(status: 'approved')), isFalse);
    expect(f.apply([req(), req(type: 'marriage')]).length, 1);
  });

  test('isActive, hasDateRange and clearing dates', () {
    expect(const RequestFilter().isActive, isFalse);
    expect(const RequestFilter(type: 'marriage').isActive, isTrue);
    final dated = RequestFilter(from: DateTime(2026, 1, 1));
    expect(dated.isActive, isTrue);
    expect(dated.hasDateRange, isTrue);
    final cleared = dated.copyWith(clearFrom: true);
    expect(cleared.from, isNull);
    expect(cleared.isActive, isFalse);
  });
}
