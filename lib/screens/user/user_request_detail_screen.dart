import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../providers/user_providers.dart';
import '../../services/requests_repository.dart';
import '../../services/user_requests_repository.dart';
import '../../utils/request_timeline.dart';
import '../../widgets/app_loading.dart';
import '../../widgets/reject_request_dialog.dart';

class UserRequestDetailScreen extends ConsumerWidget {
  final String requestId;
  const UserRequestDetailScreen({super.key, required this.requestId});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    final async = ref.watch(requestDetailProvider(requestId));

    return Scaffold(
      backgroundColor: colorScheme.surface,
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () => Navigator.of(context).maybePop(),
        ),
        title: const Text('Request Details'),
        actions: [
          IconButton(
            tooltip: 'Refresh',
            onPressed: () => ref.invalidate(requestDetailProvider(requestId)),
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: async.when(
        data: (row) {
          final type = (row['request_type'] ?? 'certificate').toString();
          final status = (row['status'] ?? 'pending').toString();
          final statusLabel =
              RequestsRepository.chapelStatusLabel(row) ??
              UserRequestsRepository.statusLabel(status);
          final requestedAt =
              (row['requested_at_display'] ?? row['requested_at'] ?? '')
                  .toString();
          final timeline = RequestTimeline.fromRequest(row);

          // Only a request the parish office hasn't acted on can be cancelled.
          final cancellable = UserRequestsRepository.canCancel(status);

          final personName = (row['certificate_for_name'] ??
                  row['requester_name'] ??
                  '')
              .toString();
          final submittedBy = (row['submitted_by_name'] ?? '').toString();
          final statusMessage =
              RequestsRepository.chapelStatusHint(row) ??
              RequestsRepository.parishionerGuidance(row);

          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              if (statusMessage != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Material(
                    color: _statusBannerColor(status, colorScheme),
                    borderRadius: BorderRadius.circular(12),
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(
                            status.toLowerCase() == 'rejected'
                                ? Icons.cancel_outlined
                                : status.toLowerCase() == 'approved'
                                ? Icons.check_circle_outline
                                : Icons.info_outline,
                            color: _statusBannerIconColor(status, colorScheme),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              statusMessage,
                              style: theme.textTheme.bodyMedium?.copyWith(
                                height: 1.4,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              if (RequestsRepository.statusNote(row).isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: RequestStatusNote(request: row),
                ),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        type.toUpperCase(),
                        style: theme.textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      if (personName.isNotEmpty) ...[
                        const SizedBox(height: 8),
                        Text(
                          'Person on certificate: $personName',
                          style: theme.textTheme.bodyMedium?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                      if (submittedBy.isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Text(
                          'Requested by: $submittedBy',
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                      const SizedBox(height: 8),
                      Text('Tracking ID: $requestId'),
                      if (requestedAt.isNotEmpty) ...[
                        const SizedBox(height: 8),
                        Text(
                          'Submitted: $requestedAt',
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          const Icon(Icons.info_outline, size: 18),
                          const SizedBox(width: 8),
                          Text(
                            'Status: $statusLabel',
                            style: theme.textTheme.bodyMedium?.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Status Timeline',
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 12),
                      if (timeline.nextStep != null)
                        _NextStepRow(text: timeline.nextStep!),
                      for (int i = 0; i < timeline.entries.length; i++)
                        _TimelineItem(
                          entry: timeline.entries[i],
                          isLast: i == timeline.entries.length - 1,
                        ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
              if (cancellable)
                FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: Colors.redAccent,
                  ),
                  onPressed: () async {
                    final ok = await showDialog<bool>(
                      context: context,
                      builder: (c) => AlertDialog(
                        title: const Text('Cancel request?'),
                        content: const Text(
                          'This will mark your request as cancelled.',
                        ),
                        actions: [
                          TextButton(
                            onPressed: () => Navigator.pop(c, false),
                            child: const Text('No'),
                          ),
                          FilledButton(
                            onPressed: () => Navigator.pop(c, true),
                            child: const Text('Yes, cancel'),
                          ),
                        ],
                      ),
                    );
                    if (ok != true) return;

                    try {
                      await ref
                          .read(userRequestsRepositoryProvider)
                          .cancel(requestId);
                      ref.invalidate(myRequestsProvider);
                      ref.invalidate(requestDetailProvider(requestId));
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('Request cancelled.')),
                        );
                      }
                    } catch (e) {
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(content: Text('Cancel failed: $e')),
                        );
                      }
                    }
                  },
                  icon: const Icon(Icons.cancel_outlined),
                  label: const Text('Cancel Request'),
                )
              else
                _ClosedRequestFooter(status: status),
            ],
          );
        },
        loading: () => const AppLoading(message: 'Loading request...'),
        error: (e, _) => Center(child: Text('Failed to load request: $e')),
      ),
    );
  }
}

class _NextStepRow extends StatelessWidget {
  const _NextStepRow({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    return Padding(
      key: const ValueKey('timeline-next-step'),
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        children: [
          SizedBox(
            width: 28,
            child: Icon(
              Icons.more_horiz,
              size: 20,
              color: cs.onSurface.withValues(alpha: 0.45),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              'Next: $text',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: cs.onSurface.withValues(alpha: 0.6),
                fontStyle: FontStyle.italic,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// One step of the status timeline (newest first).
class _TimelineItem extends StatelessWidget {
  const _TimelineItem({required this.entry, required this.isLast});

  final TimelineEntry entry;
  final bool isLast;

  static final _dateFormat = DateFormat('MMM d, yyyy • h:mm a');

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final (Color color, IconData icon) = switch (entry.state) {
      TimelineState.stopped => (cs.error, Icons.close_rounded),
      TimelineState.current => (cs.primary, Icons.radio_button_checked),
      TimelineState.done => (Colors.green.shade600, Icons.check_rounded),
    };
    final emphasised = entry.state != TimelineState.done;
    final when = entry.at != null
        ? _dateFormat.format(entry.at!)
        : 'Date not recorded';

    return IntrinsicHeight(
      key: ValueKey('timeline-${entry.key}'),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            width: 28,
            child: Column(
              children: [
                Container(
                  width: 28,
                  height: 28,
                  decoration: BoxDecoration(
                    color: emphasised ? color : color.withValues(alpha: 0.12),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    icon,
                    size: 16,
                    color: emphasised ? Colors.white : color,
                  ),
                ),
                if (!isLast)
                  Expanded(
                    child: Container(
                      width: 2,
                      margin: const EdgeInsets.symmetric(vertical: 4),
                      color: cs.outline.withValues(alpha: 0.3),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Padding(
              padding: EdgeInsets.only(top: 3, bottom: isLast ? 0 : 18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    entry.label,
                    style: theme.textTheme.bodyLarge?.copyWith(
                      fontWeight: emphasised ? FontWeight.w700 : FontWeight.w600,
                      color: entry.state == TimelineState.stopped
                          ? cs.error
                          : null,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    when,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: cs.onSurface.withValues(alpha: 0.65),
                    ),
                  ),
                  if (entry.note != null) ...[
                    const SizedBox(height: 4),
                    Text(
                      entry.note!,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: cs.onSurface.withValues(alpha: 0.8),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

Color _statusBannerColor(String status, ColorScheme colorScheme) {
  switch (status.trim().toLowerCase()) {
    case 'pending_payment':
      return Colors.amber.withValues(alpha: 0.16);
    case 'approved':
    case 'paid':
    case 'ready':
    case 'completed':
      return Colors.green.withValues(alpha: 0.12);
    case 'rejected':
      return colorScheme.errorContainer.withValues(alpha: 0.5);
    default:
      return colorScheme.primaryContainer.withValues(alpha: 0.4);
  }
}

Color _statusBannerIconColor(String status, ColorScheme colorScheme) {
  switch (status.trim().toLowerCase()) {
    case 'pending_payment':
      return Colors.amber.shade800;
    case 'approved':
    case 'paid':
    case 'ready':
    case 'completed':
      return Colors.green.shade700;
    case 'rejected':
      return colorScheme.error;
    default:
      return colorScheme.primary;
  }
}

/// Shown instead of "Cancel Request" once the request is no longer pending.
class _ClosedRequestFooter extends StatelessWidget {
  const _ClosedRequestFooter({required this.status});

  final String status;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final s = status.trim().toLowerCase();
    final rejected = s == 'rejected';
    final message = switch (s) {
      'rejected' =>
        'The parish office did not approve this request, so there is nothing '
            'to cancel. You can submit a new request with corrected details.',
      'cancelled' => 'You cancelled this request.',
      'verified' =>
        'The parish office has verified this request and it is awaiting '
            'approval, so it can no longer be cancelled.',
      'pending_payment' =>
        'This request is approved and waiting for your payment at the parish '
            'office, so it can no longer be cancelled.',
      'completed' => 'Your certificate was released. This request is completed.',
      _ =>
        'The parish office has already processed this request, so it can no '
            'longer be cancelled.',
    };
    return Card(
      key: const ValueKey('closed-request-footer'),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              message,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: cs.onSurface.withValues(alpha: 0.75),
              ),
            ),
            if (rejected || s == 'cancelled') ...[
              const SizedBox(height: 12),
              OutlinedButton.icon(
                key: const ValueKey('request-again'),
                onPressed: () =>
                    context.go('/records/certificate-request?user=1'),
                icon: const Icon(Icons.add_circle_outline),
                label: const Text('Submit a new request'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
