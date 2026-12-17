import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../models/record.dart';
import '../services/requests_repository.dart';
import '../services/user_requests_repository.dart';

/// Status chip colours/icons shared by the staff and admin request screens.
Color requestStatusColor(String status) {
  switch (RequestStatus.normalize(status)) {
    case RequestStatus.pending:
      return Colors.orange;
    case RequestStatus.verified:
      return Colors.blue;
    case RequestStatus.pendingPayment:
      return Colors.amber.shade800;
    case RequestStatus.paid:
    case RequestStatus.approved:
      return Colors.teal;
    case RequestStatus.printing:
      return Colors.indigo;
    case RequestStatus.ready:
      return Colors.purple;
    case RequestStatus.completed:
      return Colors.green;
    case RequestStatus.rejected:
    case RequestStatus.cancelled:
      return Colors.red;
    default:
      return Colors.grey;
  }
}

IconData requestStatusIcon(String status) {
  switch (RequestStatus.normalize(status)) {
    case RequestStatus.pending:
      return Icons.pending_outlined;
    case RequestStatus.verified:
      return Icons.verified_outlined;
    case RequestStatus.pendingPayment:
      return Icons.hourglass_top_rounded;
    case RequestStatus.paid:
    case RequestStatus.approved:
      return Icons.payments_outlined;
    case RequestStatus.printing:
      return Icons.print_outlined;
    case RequestStatus.ready:
      return Icons.inventory_2_outlined;
    case RequestStatus.completed:
      return Icons.check_circle_outline;
    case RequestStatus.rejected:
    case RequestStatus.cancelled:
      return Icons.cancel_outlined;
    default:
      return Icons.help_outline;
  }
}

String requestStatusText(String status) =>
    UserRequestsRepository.statusLabel(status);

IconData _stepIcon(String nextStatus) {
  switch (nextStatus) {
    case RequestStatus.printing:
      return Icons.print_outlined;
    case RequestStatus.ready:
      return Icons.inventory_2_outlined;
    default:
      return Icons.task_alt;
  }
}

/// Button for the request's next office step (Print certificate → Mark
/// ready for release → Mark released), or null when there is none.
Widget? requestNextStepButton({
  required Map<String, dynamic> request,
  required Future<void> Function(String nextStatus) onStep,
  bool compact = false,
}) {
  final step = RequestStatus.nextStaffStep(request['status']);
  if (step == null) return null;
  final color = requestStatusColor(step.status);
  if (compact) {
    return IconButton(
      key: ValueKey('request-step-${step.status}'),
      tooltip: step.label,
      onPressed: () => onStep(step.status),
      icon: Icon(_stepIcon(step.status), color: color),
      constraints: const BoxConstraints(minWidth: 40, minHeight: 40),
      padding: EdgeInsets.zero,
    );
  }
  return FilledButton.icon(
    key: ValueKey('request-step-${step.status}'),
    onPressed: () => onStep(step.status),
    icon: Icon(_stepIcon(step.status), size: 18),
    label: Text(step.label),
    style: FilledButton.styleFrom(
      backgroundColor: color,
      foregroundColor: Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
    ),
  );
}

/// Line shown on a request that is waiting on someone else.
String? requestWaitingNote(Map<String, dynamic> request) {
  if (RequestStatus.normalize(request['status']) ==
      RequestStatus.pendingPayment) {
    final amount = (request['fee_amount'] as num?)?.toDouble();
    return amount != null && amount > 0
        ? 'Waiting for payment of ₱${amount.toStringAsFixed(2)} (Finance marks it paid)'
        : 'Waiting for payment (Finance marks it paid)';
  }
  return null;
}

RecordType? _recordTypeFor(String requestType) {
  switch (requestType.trim().toLowerCase()) {
    case 'baptism':
      return RecordType.baptism;
    case 'marriage':
      return RecordType.marriage;
    case 'confirmation':
      return RecordType.confirmation;
    case 'death':
    case 'funeral':
      return RecordType.funeral;
    case 'good_moral':
      return RecordType.goodMoral;
    case 'no_record':
      return RecordType.noRecord;
    default:
      return null;
  }
}

/// Moves the request to its next office step. For "Print certificate" it
/// then opens the certificate for the register record linked at
/// verification, under the current role's records area. Returns true when
/// the status changed.
Future<bool> runRequestStep(
  BuildContext context,
  Map<String, dynamic> request,
  String nextStatus, {
  RequestsRepository? repository,
}) async {
  final id = (request['request_id'] ?? request['id'] ?? '').toString();
  if (id.isEmpty) return false;

  if (nextStatus == RequestStatus.completed) {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Mark as released?'),
        content: Text(
          'Confirm that the certificate of '
          '${RequestsRepository.personOnCertificate(request)} was handed '
          'over. The request will be marked Completed and the parishioner '
          'notified.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Mark released'),
          ),
        ],
      ),
    );
    if (ok != true || !context.mounted) return false;
  }

  try {
    await (repository ?? RequestsRepository()).updateStatus(
      id,
      status: nextStatus,
    );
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
  if (!context.mounted) return true;

  final messenger = ScaffoldMessenger.of(context);
  switch (nextStatus) {
    case RequestStatus.printing:
      final recordId = (request['record_id'] ?? '').toString();
      final type = _recordTypeFor((request['request_type'] ?? '').toString());
      if (recordId.isEmpty || type == null) {
        messenger.showSnackBar(
          const SnackBar(
            content: Text(
              'Marked as Printing. No register record is linked, so print '
              'the certificate from Records.',
            ),
          ),
        );
        return true;
      }
      messenger.showSnackBar(
        const SnackBar(content: Text('Marked as Printing. Opening the certificate…')),
      );
      final path = GoRouterState.of(context).uri.path;
      final base = path.startsWith('/admin')
          ? '/admin'
          : path.startsWith('/staff')
          ? '/staff'
          : '';
      context.push('$base/records/$recordId/certificate', extra: type);
      return true;
    case RequestStatus.ready:
      messenger.showSnackBar(
        const SnackBar(
          content: Text(
            'Ready for release. The parishioner was notified to pick it up.',
          ),
        ),
      );
      return true;
    default:
      messenger.showSnackBar(
        const SnackBar(
          content: Text('Released. The request is completed and the parishioner was notified.'),
        ),
      );
      return true;
  }
}
