import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../../app/app_colors.dart';
import '../../../providers/requests_provider.dart';
import '../../../services/requests_pager.dart';
import '../../../services/requests_repository.dart';
import '../../../utils/request_filter.dart';
import '../../../widgets/request_filter_bar.dart';
import '../../../widgets/request_record_check.dart';
import '../../../widgets/reject_request_dialog.dart';
import '../../../widgets/verify_request_dialog.dart';
import '../../../services/audit_service.dart';
import '../../../widgets/page_header.dart';
import '../../../utils/when_label.dart';
import '../../../widgets/request_workflow_actions.dart';

class StaffRequestsInboxPage extends ConsumerStatefulWidget {
  const StaffRequestsInboxPage({super.key});

  @override
  ConsumerState<StaffRequestsInboxPage> createState() =>
      _StaffRequestsInboxPageState();
}

class _StaffRequestsInboxPageState
    extends ConsumerState<StaffRequestsInboxPage> {
  final _searchCtrl = TextEditingController();
  late final RequestsPager _pager = RequestsPager(
    ({from, to, cursor}) => RequestsRepository()
        .listPage(limit: 100, from: from, to: to, cursor: cursor),
  );
  RequestFilter _filter = const RequestFilter();

  @override
  void initState() {
    super.initState();
    _pager.refresh();
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    _pager.dispose();
    super.dispose();
  }

  void _reload() {
    ref.invalidate(certificateRequestsProvider(100));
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

  Future<void> _setStatus(Map<String, dynamic> row, String status) async {
    final id = (row['request_id'] ?? '').toString();
    if (id.isEmpty) return;

    String? note;
    if (status == 'rejected') {
      note = await showRejectRequestDialog(
        context,
        typeLabel: RequestsRepository.certificateTypeLabel(
          (row['request_type'] ?? '').toString(),
        ),
        personName: RequestsRepository.personOnCertificate(row),
      );
      if (note == null || !mounted) return;
    }

    final repo = RequestsRepository();
    try {
      await repo.updateStatus(
        id,
        status: status,
        notificationSent: true,
        note: note,
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(e.toString().replaceFirst('Exception: ', '')),
          backgroundColor: Theme.of(context).colorScheme.error,
        ),
      );
      return;
    }

    final requester = RequestsRepository.personOnCertificate(row);
    final type = (row['request_type'] ?? '').toString();

    try {
      await AuditService.log(
        action: 'request_status_change',
        userId: 'staff',
        details: 'Request $id ($type / $requester) updated to $status'
            '${note != null ? ' — reason: $note' : ''}',
      );
    } catch (_) {}

    _reload();

    if (!mounted) return;
    final snackMessage = status == 'approved'
        ? 'Approved. The parishioner was notified that it is ready for payment; Finance will see it as Pending for Payment.'
        : status == 'rejected'
            ? 'Request rejected. The parishioner was notified with your message.'
            : 'Request updated: ${status.toUpperCase()}';
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(snackMessage),
        backgroundColor: status == 'approved' ? Colors.green : Colors.orange,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
    );
  }

  /// Checks a pending request against the parish register; approval is
  /// only possible afterwards.
  Future<void> _verify(Map<String, dynamic> row) async {
    final id = (row['request_id'] ?? '').toString();
    if (id.isEmpty) return;
    final result = await showVerifyRequestDialog(context, request: row);
    if (result == null || !mounted) return;
    try {
      await RequestsRepository().verify(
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
          userId: 'staff',
          details: 'Request $id verified against register record '
              '${result.record.id} (${result.record.name})',
        );
      } catch (_) {}
      _reload();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Request verified. The parishioner was notified; you can now approve it.',
          ),
          backgroundColor: Colors.blue,
          behavior: SnackBarBehavior.floating,
        ),
      );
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

  void _viewRequestDetails(BuildContext context, Map<String, dynamic> request) {
    final type = request['request_type']?.toString() ?? 'Certificate';
    final typeLabel = RequestsRepository.certificateTypeLabel(type);
    final personName = RequestsRepository.personOnCertificate(request);
    final submittedBy = RequestsRepository.submittedByName(request);
    final status = request['status']?.toString() ?? 'pending';

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('$typeLabel certificate request'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (personName.isNotEmpty)
                Text(
                  'Person on certificate: $personName',
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
              if (submittedBy.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text('Requested by: $submittedBy'),
              ],
              const SizedBox(height: 8),
              Text('Status: ${status.toUpperCase()}'),
              const SizedBox(height: 8),
              if (request['purpose'] != null)
                Text('Purpose: ${request['purpose']}'),
              RequestDetailLines(request: request),
              RequestVerificationInfo(request: request),
              RequestStatusNote(
                request: request,
                title: 'Message sent to parishioner',
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final width = MediaQuery.of(context).size.width;
    final isMobile = width < 768;

    return ListenableBuilder(
      listenable: _pager,
      builder: (context, _) => CustomScrollView(
        slivers: [
          SliverPadding(
            padding: EdgeInsets.all(isMobile ? 16.0 : 24.0),
            sliver: SliverList(
              delegate: SliverChildListDelegate([
                _buildHeader(colorScheme, theme, isMobile),
                const SizedBox(height: 16),
                RequestFilterBar(
                  filter: _filter,
                  searchController: _searchCtrl,
                  onChanged: _onFilterChanged,
                ),
                const SizedBox(height: 16),
              ]),
            ),
          ),
          _buildRequestsSliver(colorScheme, theme, isMobile),
          const SliverToBoxAdapter(child: SizedBox(height: 24)),
        ],
      ),
    );
  }

  Widget _buildHeader(ColorScheme colorScheme, ThemeData theme, bool isMobile) {
    return PageHeader(
      icon: Icons.description_outlined,
      title: 'Certificate Requests',
      subtitle: 'Review and process certificate requests from parishioners',
      actions: [_buildRefreshButton(colorScheme, isMobile)],
    );
  }

  Widget _buildRefreshButton(ColorScheme colorScheme, bool isMobile) {
    return OutlinedButton.icon(
      onPressed: _reload,
      icon: Icon(Icons.refresh, size: isMobile ? 16 : 18),
      label: Text(isMobile ? 'Refresh' : 'Refresh'),
      style: OutlinedButton.styleFrom(
        foregroundColor: colorScheme.primary,
        side: BorderSide(color: colorScheme.primary),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        padding: isMobile
            ? const EdgeInsets.symmetric(horizontal: 12, vertical: 8)
            : const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      ),
    );
  }

  Widget _buildRequestsSliver(
    ColorScheme colorScheme,
    ThemeData theme,
    bool isMobile,
  ) {
    if (_pager.loading && _pager.rows.isEmpty) {
      return const SliverFillRemaining(
        child: Center(child: CircularProgressIndicator()),
      );
    }
    final e = _pager.error;
    if (e != null) {
      return SliverFillRemaining(
        child: Center(
          child: Container(
            padding: const EdgeInsets.all(24),
            decoration: BoxDecoration(
              color: colorScheme.errorContainer,
              borderRadius: BorderRadius.circular(16),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.error_outline,
                  color: colorScheme.error,
                  size: 48,
                ),
                const SizedBox(height: 16),
                Text(
                  'Failed to load requests',
                  style: theme.textTheme.titleMedium?.copyWith(
                    color: colorScheme.error,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  e.toString(),
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colorScheme.onErrorContainer.withValues(
                      alpha: 0.8,
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                OutlinedButton.icon(
                  onPressed: _reload,
                  icon: const Icon(Icons.refresh_rounded),
                  label: const Text('Retry'),
                ),
              ],
            ),
          ),
        ),
      );
    }
    final filtered = _filter.apply(_pager.rows);

    if (filtered.isEmpty) {
      return SliverFillRemaining(
        hasScrollBody: false,
        child: Center(
          child: Container(
            padding: const EdgeInsets.all(32),
            decoration: BoxDecoration(
              color: colorScheme.surfaceContainerLowest,
              borderRadius: BorderRadius.circular(20),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.inbox_outlined,
                  size: 64,
                  color: colorScheme.onSurface.withValues(alpha: 0.3),
                ),
                const SizedBox(height: 16),
                Text(
                  _filter.isActive
                      ? 'No requests match your filters'
                      : 'No requests found',
                  style: theme.textTheme.titleMedium?.copyWith(
                    color: colorScheme.onSurface.withValues(alpha: 0.6),
                  ),
                ),
                if (_pager.hasMore) ...[
                  const SizedBox(height: 8),
                  Text(
                    'Only the newest ${_pager.rows.length} requests were searched.',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colorScheme.onSurface.withValues(alpha: 0.5),
                    ),
                  ),
                  const SizedBox(height: 12),
                  _loadMoreButton(),
                ] else if (_filter.isActive)
                  Text(
                    'Try a different search or clear the filters',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colorScheme.onSurface.withValues(alpha: 0.5),
                    ),
                  ),
              ],
            ),
          ),
        ),
      );
    }

    return SliverMainAxisGroup(
      slivers: [
        SliverPadding(
          padding: EdgeInsets.symmetric(horizontal: isMobile ? 16.0 : 24.0),
          sliver: SliverList(
            delegate: SliverChildBuilderDelegate((context, i) {
              final r = filtered[i];
              final personName = RequestsRepository.personOnCertificate(r);
              final submittedBy = RequestsRepository.submittedByName(r);
              final type = (r['request_type'] ?? 'certificate').toString();
              final status = (r['status'] ?? 'pending').toString();
              final createdAt = whenLabelIso(
                (r['requested_at'] ?? r['created_at'] ?? '').toString(),
              );

              return Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: _RequestCard(
                  personName: personName.isNotEmpty ? personName : 'Unknown',
                  submittedByName: submittedBy,
                  type: type,
                  status: status,
                  createdAt: createdAt,
                  request: r,
                  onTap: () => _viewRequestDetails(context, r),
                  onVerify: status == 'pending' ? () => _verify(r) : null,
                  onApprove: status == 'verified'
                      ? () => _setStatus(r, 'approved')
                      : null,
                  onReject: status == 'pending' || status == 'verified'
                      ? () => _setStatus(r, 'rejected')
                      : null,
                  onStep: (next) async {
                    final changed = await runRequestStep(context, r, next);
                    if (changed) _reload();
                  },
                  colorScheme: colorScheme,
                  theme: theme,
                ),
              );
            }, childCount: filtered.length),
          ),
        ),
        if (_pager.hasMore)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Center(child: _loadMoreButton()),
            ),
          ),
      ],
    );
  }
}

class _RequestCard extends StatelessWidget {
  final String personName;
  final String submittedByName;
  final String type;
  final String status;
  final String createdAt;
  final Map<String, dynamic> request;
  final VoidCallback onTap;
  final VoidCallback? onVerify;
  final VoidCallback? onApprove;
  final VoidCallback? onReject;
  final Future<void> Function(String nextStatus) onStep;
  final ColorScheme colorScheme;
  final ThemeData theme;

  const _RequestCard({
    required this.personName,
    required this.submittedByName,
    required this.type,
    required this.status,
    required this.createdAt,
    required this.request,
    required this.onTap,
    this.onVerify,
    this.onApprove,
    this.onReject,
    required this.onStep,
    required this.colorScheme,
    required this.theme,
  });

  @override
  Widget build(BuildContext context) {
    final statusColor = requestStatusColor(status);
    final statusIcon = requestStatusIcon(status);
    final stepButton = requestNextStepButton(request: request, onStep: onStep);
    final waitingNote = requestWaitingNote(request);

    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: const BorderSide(color: AppColors.border),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: statusColor.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(statusIcon, color: statusColor, size: 20),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          RequestsRepository.certificateTypeLabel(type),
                          style: GoogleFonts.poppins(
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                            color: colorScheme.onSurface,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Person: $personName',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: colorScheme.onSurface.withValues(alpha: 0.75),
                          ),
                        ),
                        if (submittedByName.isNotEmpty) ...[
                          const SizedBox(height: 2),
                          Text(
                            'Requested by: $submittedByName',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: colorScheme.onSurface.withValues(
                                alpha: 0.75,
                              ),
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                        const SizedBox(height: 2),
                        if (waitingNote != null) ...[
                          const SizedBox(height: 4),
                          Text(
                            waitingNote,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: statusColor,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                        if (RequestsRepository.needsRecordCheck(request)) ...[
                          const SizedBox(height: 6),
                          RequestRecordCheckBadge(request: request),
                        ],
                        RequestVerificationInfo(request: request, compact: true),
                        RequestStatusNote(
                          request: request,
                          title: 'Message sent to parishioner',
                        ),
                      ],
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: statusColor.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Text(
                      requestStatusText(status).toUpperCase(),
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: statusColor,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
              if (createdAt.isNotEmpty) ...[
                const SizedBox(height: 12),
                Row(
                  children: [
                    Icon(
                      Icons.access_time,
                      size: 14,
                      color: colorScheme.onSurface.withValues(alpha: 0.5),
                    ),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        'Requested $createdAt',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colorScheme.onSurface.withValues(alpha: 0.7),
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
              if (stepButton != null) ...[
                const SizedBox(height: 16),
                const Divider(),
                const SizedBox(height: 12),
                SizedBox(width: double.infinity, child: stepButton),
              ],
              if (onVerify != null || onApprove != null || onReject != null) ...[
                const SizedBox(height: 16),
                const Divider(),
                const SizedBox(height: 12),
                Row(
                  children: [
                    if (onVerify != null)
                      Expanded(
                        child: FilledButton.icon(
                          key: const ValueKey('request-verify'),
                          onPressed: onVerify,
                          icon: const Icon(Icons.fact_check_outlined, size: 18),
                          label: const Text('Verify'),
                          style: FilledButton.styleFrom(
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10),
                            ),
                          ),
                        ),
                      ),
                    if (onVerify != null && onReject != null)
                      const SizedBox(width: 12),
                    if (onApprove != null)
                      Expanded(
                        child: FilledButton.icon(
                          onPressed: onApprove,
                          icon: const Icon(
                            Icons.check_circle_outline,
                            size: 18,
                          ),
                          label: const Text('Approve'),
                          style: FilledButton.styleFrom(
                            backgroundColor: Colors.green,
                            foregroundColor: Colors.white,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10),
                            ),
                          ),
                        ),
                      ),
                    if (onApprove != null && onReject != null)
                      const SizedBox(width: 12),
                    if (onReject != null)
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: onReject,
                          icon: const Icon(Icons.cancel_outlined, size: 18),
                          label: const Text('Reject'),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: Colors.red,
                            side: const BorderSide(color: Colors.red),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
