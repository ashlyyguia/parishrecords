import 'package:intl/intl.dart';

/// Short "time ago" label for notification rows: "just now", "5m", "3h",
/// "2d", then "Dec 1" (same year) or "Nov 30, 2025".
String formatRelativeTime(DateTime time, {DateTime? now}) {
  final current = now ?? DateTime.now();
  final local = time.toLocal();
  final diff = current.difference(local);
  if (diff.inSeconds < 60) return 'just now';
  if (diff.inMinutes < 60) return '${diff.inMinutes}m';
  if (diff.inHours < 24) return '${diff.inHours}h';
  if (diff.inDays < 7) return '${diff.inDays}d';
  if (local.year == current.year) return DateFormat('MMM d').format(local);
  return DateFormat('MMM d, y').format(local);
}
