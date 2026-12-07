import 'package:intl/intl.dart';

/// "3 hours ago", "1 day ago", "Just now".
String relativeTime(DateTime dt, {DateTime? now}) {
  final diff = (now ?? DateTime.now()).difference(dt);
  String n(int v, String unit) => '$v $unit${v == 1 ? '' : 's'} ago';
  if (diff.isNegative || diff.inMinutes < 1) return 'Just now';
  if (diff.inHours < 1) return n(diff.inMinutes, 'minute');
  if (diff.inDays < 1) return n(diff.inHours, 'hour');
  if (diff.inDays < 7) return n(diff.inDays, 'day');
  if (diff.inDays < 30) return n(diff.inDays ~/ 7, 'week');
  if (diff.inDays < 365) return n(diff.inDays ~/ 30, 'month');
  return n(diff.inDays ~/ 365, 'year');
}

/// Exact local date and time plus how long ago, e.g.
/// "Dec 7, 2026 · 2:15 PM (3 hours ago)".
String whenLabel(DateTime dt, {DateTime? now}) {
  final local = dt.toLocal();
  final exact = DateFormat('MMM d, yyyy · h:mm a').format(local);
  return '$exact (${relativeTime(local, now: now)})';
}

/// [whenLabel] for an ISO-8601 string; returns '' when it can't be parsed.
String whenLabelIso(String? iso) {
  final dt = DateTime.tryParse((iso ?? '').trim());
  return dt == null ? '' : whenLabel(dt);
}
