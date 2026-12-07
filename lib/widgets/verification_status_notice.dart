import 'package:flutter/material.dart';

import '../utils/verification.dart';

/// Shows a parishioner that a household/member is waiting for, or was
/// returned by, the Chapel President. Nothing is shown once verified.
class VerificationStatusNotice extends StatelessWidget {
  const VerificationStatusNotice({
    super.key,
    required this.status,
    this.note,
    this.compact = false,
    this.what = 'household',
  });

  final String status;
  final String? note;

  /// A small chip (list rows) instead of the full banner.
  final bool compact;

  /// "household" or "member", for the banner wording.
  final String what;

  @override
  Widget build(BuildContext context) {
    if (status == VerificationStatus.verified) return const SizedBox.shrink();
    final returned = status == VerificationStatus.returned;
    final color = returned ? Colors.red.shade700 : Colors.orange.shade800;
    final icon = returned ? Icons.undo : Icons.hourglass_top;

    if (compact) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(999),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 12, color: color),
            const SizedBox(width: 4),
            Text(
              returned ? 'Returned' : 'Pending verification',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: color,
              ),
            ),
          ],
        ),
      );
    }

    final reason = (note ?? '').trim();
    final message = returned
        ? 'The Chapel President returned this $what'
              '${reason.isEmpty ? '.' : ': $reason'} '
              'Update it to send it for verification again.'
        : 'Waiting for the Chapel President of your barangay to verify this '
              '$what. The parish office will see it once it is verified.';
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 20, color: color),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  VerificationStatus.label(status),
                  style: TextStyle(fontWeight: FontWeight.w700, color: color),
                ),
                const SizedBox(height: 2),
                Text(message),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
