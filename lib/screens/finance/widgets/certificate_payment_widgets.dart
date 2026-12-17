import 'package:flutter/material.dart';

import '../../../services/requests_repository.dart';
import '../../../utils/donation_display.dart';

/// "Pending for Payment" / "Payment Received" chip for a certificate fee.
class CertificatePaymentStatusChip extends StatelessWidget {
  const CertificatePaymentStatusChip({super.key, required this.fee});

  final Map<String, dynamic> fee;

  @override
  Widget build(BuildContext context) {
    final pending = FeePaymentStatus.isAwaitingPayment(fee);
    final color = pending ? Colors.orange.shade800 : Colors.green.shade700;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            pending ? Icons.hourglass_top_rounded : Icons.check_circle,
            size: 14,
            color: color,
          ),
          const SizedBox(width: 4),
          Text(
            FeePaymentStatus.label(fee),
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}

/// Asks Finance to confirm the counter payment (and how it was paid), then
/// records it. Returns true when the payment was recorded.
Future<bool> confirmCertificatePayment(
  BuildContext context,
  Map<String, dynamic> fee, {
  RequestsRepository? repository,
}) async {
  final id = (fee['donation_id'] ?? fee['id'] ?? '').toString();
  if (id.isEmpty) return false;
  final amount = (fee['amount'] as num?)?.toDouble() ?? 0;
  final payer = (fee['donor_name'] ?? '').toString().trim();
  final certFor = (fee['certificate_for_name'] ?? '').toString().trim();
  // Counter payments are cash only for now.
  const methods = ['cash'];
  var method = (fee['method'] ?? 'cash').toString();
  if (!methods.contains(method)) method = 'cash';

  final confirmed = await showDialog<String>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setLocal) => AlertDialog(
        title: const Text('Mark payment received'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${payer.isNotEmpty ? payer : 'The requester'} paid '
              '₱${amount.toStringAsFixed(2)} for the '
              '${(fee['certificate_type'] ?? 'certificate').toString()} '
              'certificate${certFor.isNotEmpty ? ' of $certFor' : ''}.',
            ),
            const SizedBox(height: 16),
            DropdownButtonFormField<String>(
              initialValue: method,
              decoration: const InputDecoration(
                labelText: 'Payment method',
                border: OutlineInputBorder(),
              ),
              items: [
                for (final m in methods)
                  DropdownMenuItem(value: m, child: Text(formatPaymentMethod(m))),
              ],
              onChanged: (v) => setLocal(() => method = v ?? 'cash'),
            ),
            const SizedBox(height: 12),
            Text(
              'The fee will be recorded as collected today, the request moves '
              'to Ready for Printing, and the parishioner is notified.',
              style: Theme.of(ctx).textTheme.bodySmall,
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton.icon(
            onPressed: () => Navigator.pop(ctx, method),
            icon: const Icon(Icons.payments_outlined),
            label: const Text('Payment received'),
          ),
        ],
      ),
    ),
  );
  if (confirmed == null || !context.mounted) return false;

  try {
    await (repository ?? RequestsRepository())
        .recordCertificatePayment(id, method: confirmed);
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Payment received. The fee is recorded and the parishioner was notified.',
          ),
        ),
      );
    }
    return true;
  } catch (e) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(e.toString().replaceFirst('Exception: ', '')),
          backgroundColor: Theme.of(context).colorScheme.error,
        ),
      );
    }
    return false;
  }
}
