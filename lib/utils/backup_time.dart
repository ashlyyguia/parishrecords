import 'package:flutter/material.dart';

/// Daily Telegram backup time, "HH:mm" in Manila time (matches the backend).
const String defaultBackupTime = '02:00';

final RegExp _timeRe = RegExp(r'^([01]\d|2[0-3]):[0-5]\d$');

String normalizeBackupTime(Object? value) =>
    value is String && _timeRe.hasMatch(value) ? value : defaultBackupTime;

String formatBackupTime(TimeOfDay t) =>
    '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

TimeOfDay parseBackupTime(String value) {
  final v = normalizeBackupTime(value);
  return TimeOfDay(hour: int.parse(v.substring(0, 2)), minute: int.parse(v.substring(3, 5)));
}
