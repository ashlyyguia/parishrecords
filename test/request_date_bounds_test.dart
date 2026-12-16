import 'package:flutter_test/flutter_test.dart';
import 'package:parishrecord/services/requests_repository.dart';

void main() {
  test('start is 00:00 on from, end is 00:00 the day after to', () {
    final b = requestDateBounds(
      DateTime(2026, 6, 15, 14, 30),
      DateTime(2026, 6, 20, 9),
    );
    expect(b.start, DateTime(2026, 6, 15));
    expect(b.endExclusive, DateTime(2026, 6, 21));
  });

  test('to at month end rolls into the next month', () {
    expect(requestDateBounds(null, DateTime(2026, 12, 31)).endExclusive,
        DateTime(2027, 1, 1));
  });

  test('nulls pass through', () {
    final b = requestDateBounds(null, null);
    expect(b.start, isNull);
    expect(b.endExclusive, isNull);
  });
}
