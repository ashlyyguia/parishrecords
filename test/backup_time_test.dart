import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:parishrecord/utils/backup_time.dart';

void main() {
  test('normalizeBackupTime keeps valid HH:mm and defaults the rest', () {
    expect(normalizeBackupTime('07:30'), '07:30');
    expect(normalizeBackupTime('23:59'), '23:59');
    for (final bad in ['24:00', '7:30', '', null, 730]) {
      expect(normalizeBackupTime(bad), defaultBackupTime);
    }
    expect(defaultBackupTime, '02:00');
  });

  test('format and parse round-trip', () {
    expect(formatBackupTime(const TimeOfDay(hour: 5, minute: 7)), '05:07');
    expect(parseBackupTime('18:45'), const TimeOfDay(hour: 18, minute: 45));
    expect(parseBackupTime('bad'), const TimeOfDay(hour: 2, minute: 0));
  });
}
