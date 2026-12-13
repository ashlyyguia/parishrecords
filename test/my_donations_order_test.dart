import 'package:flutter_test/flutter_test.dart';
import 'package:parishrecord/services/donations_repository.dart';

void main() {
  test('sortNewestFirst puts the latest donation first', () {
    final rows = [
      {'donation_id': 'old', 'created_at': DateTime(2026, 1, 5)},
      {'donation_id': 'new', 'created_at': DateTime(2026, 12, 13)},
      {'donation_id': 'mid', 'created_at': DateTime(2026, 6, 1)},
    ];
    expect(
      DonationsRepository.sortNewestFirst(rows).map((r) => r['donation_id']),
      ['new', 'mid', 'old'],
    );
  });

  test('sortNewestFirst keeps rows without a date instead of dropping them',
      () {
    final rows = [
      {'donation_id': 'a', 'created_at': DateTime(2026, 1, 5)},
      {'donation_id': 'pending'},
    ];
    expect(DonationsRepository.sortNewestFirst(rows), hasLength(2));
  });
}
