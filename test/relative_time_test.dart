import 'package:flutter_test/flutter_test.dart';
import 'package:parishrecord/utils/relative_time.dart';

void main() {
  final now = DateTime(2026, 12, 16, 12, 0);

  test('under a minute is "just now"', () {
    expect(formatRelativeTime(now.subtract(const Duration(seconds: 59)), now: now), 'just now');
  });
  test('future times are "just now"', () {
    expect(formatRelativeTime(now.add(const Duration(minutes: 3)), now: now), 'just now');
  });
  test('minutes', () {
    expect(formatRelativeTime(now.subtract(const Duration(minutes: 5)), now: now), '5m');
    expect(formatRelativeTime(now.subtract(const Duration(minutes: 59)), now: now), '59m');
  });
  test('hours', () {
    expect(formatRelativeTime(now.subtract(const Duration(minutes: 60)), now: now), '1h');
    expect(formatRelativeTime(now.subtract(const Duration(hours: 23)), now: now), '23h');
  });
  test('days up to 6', () {
    expect(formatRelativeTime(now.subtract(const Duration(hours: 24)), now: now), '1d');
    expect(formatRelativeTime(now.subtract(const Duration(days: 6)), now: now), '6d');
  });
  test('7+ days same year shows month and day', () {
    expect(formatRelativeTime(DateTime(2026, 12, 1, 9), now: now), 'Dec 1');
  });
  test('previous year includes the year', () {
    expect(formatRelativeTime(DateTime(2025, 11, 30), now: now), 'Nov 30, 2025');
  });
}
