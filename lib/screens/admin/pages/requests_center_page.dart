// ignore_for_file: unnecessary_underscores, deprecated_member_use

import 'package:flutter/material.dart';
import '../../../services/requests_repository.dart';
import '../../../services/requests_pager.dart';
import '../../../utils/request_filter.dart';
import '../../../widgets/request_filter_bar.dart';
import '../../../widgets/request_record_check.dart';
import '../../../widgets/reject_request_dialog.dart';
import '../../../widgets/verify_request_dialog.dart';
import '../../../services/audit_service.dart';
import '../../../utils/when_label.dart';
import '../admin_design_system.dart';

class AdminRequestsCenterPage extends StatefulWidget {
  const AdminRequestsCenterPage({super.key});

  @override
  State<AdminRequestsCenterPage> createState() =>
      _AdminRequestsCenterPageState();
}

class _AdminRequestsCenterPageState extends State<AdminRequestsCenterPage> {
  final RequestsRepository _repo = RequestsRepository();
  final TextEditingController _searchCtrl = TextEditingController();

  late final RequestsPager _pager = RequestsPager(
    ({from, to, cursor}) =>
        _repo.listPage(limit: 100, from: from, to: to, cursor: cursor),
  );
  RequestFilter _filter = const RequestFilter();

  @override
  void initState() {
    super.initState();
    _loadRequests();
  }

  void _loadRequests() {
    _pager.refresh();
  }

  void _onFilterChanged(RequestFilter next) {
    final rangeChanged = next.from != _filter.from || next.to != _filter.to;
    setState(() => _filter = next);
    if (rangeChanged) _pager.setRange(next.from, next.to);
  }

  Future<void> _loadMore() async {
    final ok = await _pager.loadMore();
    if (!ok && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text("Couldn't load more requests")),
      );
    }
  }

  /// Checks a pending request against the parish register; approval is
  /// only possible afterwards.
  Future<void> _verify(Map<String, dynamic> request) async {
    final id = (request['request_id'] ?? '').toString();
    if (id.isEmpty) return;
    final result = await showVerifyRequestDialog(context, request: request);
    if (result == null || !mounted) return;
    try {
      await _repo.verify(
        id,
        recordId: result.record.id,
        recordName: result.record.name,
        recordDate: result.record.date,
        checks: result.checks,
        note: result.note,
      );
      try {
        await AuditService.log(
          action: 'request_verified',
          userId: 'admin',
          details: 'Request $id verified against register record '
              '${result.record.id} (${result.record.name})',
        );
      } catch (_) {}
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Request verified. The parishioner was notified; you can now approve it.',
          ),
        ),
      );
      _loadRequests();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Could not verify: ${e.toString().replaceFirst('Exception: ', '')}',
          ),
          backgroundColor: Theme.of(context).colorScheme.error,
        ),
      );
    }
  }

  Future<void> _updateStatus(
    String requestId,
    String newStatus, {
    Map<String, dynamic>? request,
  }) async {
    String? note;
    if (newStatus == 'rejected') {
      note = await showRejectRequestDialog(
        context,
        typeLabel: request == null
            ? ''
            : RequestsRepository.certificateTypeLabel(
                (request['request_type'] ?? '').toString(),
              ),
        personName: request == null
            ? ''
            : RequestsRepository.personOnCertificate(request),
      );
      if (note == null || !mounted) return;
    }
    try {
      await _repo.updateStatus(requestId, status: newStatus, note: note);
      if (!mounted) return;
      final snackMessage = newStatus == 'approved'
          ? 'Request approved. The parishioner was notified they can receive their certificate in about 5 minutes.'
          : newStatus == 'rejected'
          ? 'Request rejected. The parishioner was notified.'
          : 'Request marked as $newStatus';
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(snackMessage)));
      _loadRequests();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(e.toString().replaceFirst('Exception: ', '')),
          backgroundColor: Theme.of(context).colorScheme.error,
        ),
      );
    }
  }

  Future<void> _deleteRequest(String requestId) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete Request'),
        content: const Text(
          'Are you sure you want to delete this request? This action cannot be undone.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton.icon(
            onPressed: () => Navigator.pop(context, true),
            icon: const Icon(Icons.delete_outline),
            label: const Text('Delete'),
            style: FilledButton.styleFrom(backgroundColor: Colors.red),
          ),
        ],
      ),
    );

    if (confirmed != true) return;

    try {
      await _repo.delete(requestId);
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Request deleted')));
      _loadRequests();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Failed to delete request: $e'),
          backgroundColor: Theme.of(context).colorScheme.error,
        ),
      );
    }
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    _pager.dispose();
    super.dispose();
  }

  Color _getStatusColor(String status) {
    switch (status.toLowerCase()) {
      case 'approved':
      case 'completed':
        return Colors.green;
      case 'rejected':
      case 'cancelled':
        return Colors.red;
      case 'pending':
      case 'in_progress':
        return Colors.orange;
      case 'verified':
        return Colors.blue;
      default:
        return Colors.grey;
    }
  }

  IconData _getStatusIcon(String status) {
    switch (status.toLowerCase()) {
      case 'approved':
      case 'completed':
        return Icons.check_circle;
      case 'rejected':
      case 'cancelled':
        return Icons.cancel;
      case 'pending':
        return Icons.pending;
      case 'verified':
        return Icons.verified;
      case 'in_progress':
        return Icons.sync;
      default:
        return Icons.help;
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Container(
      decoration: AdminDesignSystem.pageBackground(context),
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              AdminDesignSystem.pageHeader(
                context,
                title: 'Requests & Approvals',
                subtitle: 'Manage certificate and document requests',
                icon: Icons.assignment_outlined,
              ),
              const SizedBox(height: 20),

              // Search and Filter Bar
              Container(
                decoration: AdminDesignSystem.cardDecoration(context),
                padding: const EdgeInsets.all(16),
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final bar = RequestFilterBar(
                      filter: _filter,
                      searchController: _searchCtrl,
                      onChanged: _onFilterChanged,
                    );
                    final refresh = FilledButton.icon(
                      onPressed: _loadRequests,
                      icon: const Icon(Icons.refresh),
                      label: const Text('Refresh'),
                      style: FilledButton.styleFrom(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 20,
                          vertical: 12,
                        ),
                      ),
                    );
                    if (constraints.maxWidth < 720) {
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          bar,
                          const SizedBox(height: 12),
                          Align(
                            alignment: Alignment.centerRight,
                            child: refresh,
                          ),
                        ],
                      );
                    }
                    return Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(child: bar),
                        const SizedBox(width: 12),
                        refresh,
                      ],
                    );
                  },
                ),
              ),

              const SizedBox(height: 20),

              // Requests List
              Expanded(
                child: Container(
                  decoration: AdminDesignSystem.cardDecoration(context),
                  child: ListenableBuilder(
                    listenable: _pager,
                    builder: (context, _) =>
                        _buildRequestsList(context, theme, colorScheme),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildRequestsList(
    BuildContext context,
    ThemeData theme,
    ColorScheme colorScheme,
  ) {
    if (_pager.loading && _pager.rows.isEmpty) {
      return const Center(child: CircularProgressIndicator(strokeWidth: 2));
    }
    if (_pager.error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.error_outline, size: 48, color: colorScheme.error),
              const SizedBox(height: 16),
              Text('Failed to load requests', style: theme.textTheme.titleMedium),
              const SizedBox(height: 8),
              Text(
                '${_pager.error}',
                textAlign: TextAlign.center,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colorScheme.error,
                ),
              ),
              const SizedBox(height: 16),
              OutlinedButton.icon(
                onPressed: _loadRequests,
                icon: const Icon(Icons.refresh_rounded),
                label: const Text('Retry'),
              ),
            ],
          ),
        ),
      );
    }

    final requests = _filter.apply(_pager.rows);

    if (requests.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.inbox_outlined, size: 64, color: colorScheme.outline),
            const SizedBox(height: 16),
            Text(
              _filter.isActive
                  ? 'No requests match your filters'
                  : 'No requests found',
              style: theme.textTheme.titleMedium?.copyWith(
                color: colorScheme.outline,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              _pager.hasMore
                  ? 'Only the newest ${_pager.rows.length} requests were searched.'
                  : _filter.isActive
                  ? 'Try a different search or clear the filters'
                  : 'Requests will appear here when submitted',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: colorScheme.outlineVariant,
              ),
            ),
            if (_pager.hasMore) ...[
              const SizedBox(height: 16),
              _loadMoreButton(),
            ],
          ],
        ),
      );
    }

    return ListView.separated(
      padding: const EdgeInsets.all(16),
      itemCount: requests.length + (_pager.hasMore ? 1 : 0),
      separatorBuilder: (_, __) => const Divider(height: 1),
      itemBuilder: (context, index) {
        if (index == requests.length) {
          return Padding(
            padding: const EdgeInsets.symmetric(vertical: 16),
            child: Center(child: _loadMoreButton()),
          );
        }
        return _buildRequestCard(context, requests[index]);
      },
    );
  }

  Widget _loadMoreButton() {
    return OutlinedButton.icon(
      onPressed: _pager.loadingMore ? null : _loadMore,
      icon: _pager.loadingMore
          ? const SizedBox(
              width: 16,
              height: 16,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : const Icon(Icons.expand_more),
      label: const Text('Load more'),
    );
  }

  Widget _buildRequestCard(BuildContext context, Map<String, dynamic> request) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    final requestId = request['request_id']?.toString() ?? '';
    final requestType = request['request_type']?.toString() ?? 'Unknown';
    final typeLabel = RequestsRepository.certificateTypeLabel(requestType);
    final personName = RequestsRepository.personOnCertificate(request);
    final submittedBy = RequestsRepository.submittedByName(request);
    final status = request['status']?.toString() ?? 'pending';
    final requestedAt = request['requested_at']?.toString() ?? '';
    final recordId = request['record_id']?.toString();
    final parishId = request['parish_id']?.toString();

    final statusColor = _getStatusColor(status);
    final statusIcon = _getStatusIcon(status);

    return Container(
      decoration: BoxDecoration(
        color: colorScheme.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: colorScheme.outline.withOpacity(0.1)),
      ),
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 12,
        ),
        leading: Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: statusColor.withOpacity(0.1),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Icon(statusIcon, color: statusColor, size: 24),
        ),
        title: Row(
          children: [
            Expanded(
              child: Text(
                '$typeLabel certificate',
                style: TextStyle(fontWeight: FontWeight.w600, fontSize: 15),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: statusColor.withOpacity(0.1),
                borderRadius: BorderRadius.circular(20),
              ),
              child: Text(
                status.toUpperCase(),
                style: TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w700,
                  color: statusColor,
                ),
              ),
            ),
          ],
        ),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SizedBox(height: 4),
            if (personName.isNotEmpty)
              Text(
                'Person on certificate: $personName',
                style: TextStyle(
                  color: colorScheme.onSurfaceVariant,
                  fontSize: 13,
                ),
              ),
            if (submittedBy.isNotEmpty) ...[
              const SizedBox(height: 2),
              Text(
                'Requested by: $submittedBy',
                style: TextStyle(
                  color: colorScheme.onSurfaceVariant,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ] else if (personName.isEmpty)
              Text(
                'Requested by: Unknown',
                style: TextStyle(
                  color: colorScheme.onSurfaceVariant,
                  fontSize: 13,
                ),
              ),
            if (recordId != null)
              Text(
                'Record ID: $recordId',
                style: TextStyle(fontSize: 11, color: colorScheme.outline),
              ),
            if (parishId != null)
              Text(
                'Parish ID: $parishId',
                style: TextStyle(fontSize: 11, color: colorScheme.outline),
              ),
            if (whenLabelIso(requestedAt).isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Row(
                  children: [
                    Icon(Icons.schedule, size: 13, color: colorScheme.primary),
                    const SizedBox(width: 4),
                    Flexible(
                      child: Text(
                        'Requested ${whenLabelIso(requestedAt)}',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            RequestDetailLines(request: request),
            RequestVerificationInfo(request: request),
            RequestStatusNote(
              request: request,
              title: 'Message sent to parishioner',
            ),
          ],
        ),
        trailing: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 140),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (status.toLowerCase() == 'pending')
                IconButton(
                  key: const ValueKey('request-verify'),
                  tooltip: 'Verify against the register',
                  onPressed: () => _verify(request),
                  icon: const Icon(Icons.fact_check_outlined, color: Colors.blue),
                  constraints: const BoxConstraints(
                    minWidth: 40,
                    minHeight: 40,
                  ),
                  padding: EdgeInsets.zero,
                ),
              if (status.toLowerCase() == 'verified')
                IconButton(
                  tooltip: 'Approve',
                  onPressed: () => _updateStatus(requestId, 'approved'),
                  icon: const Icon(
                    Icons.check_circle_outline,
                    color: Colors.green,
                  ),
                  constraints: const BoxConstraints(
                    minWidth: 40,
                    minHeight: 40,
                  ),
                  padding: EdgeInsets.zero,
                ),
              if (status.toLowerCase() == 'pending' ||
                  status.toLowerCase() == 'verified')
                IconButton(
                  tooltip: 'Reject',
                  onPressed: () =>
                      _updateStatus(requestId, 'rejected', request: request),
                  icon: const Icon(Icons.cancel_outlined, color: Colors.red),
                  constraints: const BoxConstraints(
                    minWidth: 40,
                    minHeight: 40,
                  ),
                  padding: EdgeInsets.zero,
                ),
              IconButton(
                tooltip: 'Delete',
                onPressed: requestId.isEmpty
                    ? null
                    : () => _deleteRequest(requestId),
                icon: const Icon(Icons.delete_outline, color: Colors.red),
                constraints: const BoxConstraints(minWidth: 40, minHeight: 40),
                padding: EdgeInsets.zero,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
