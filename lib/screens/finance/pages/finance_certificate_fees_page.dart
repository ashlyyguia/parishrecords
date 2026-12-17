import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:printing/printing.dart';
import 'package:universal_html/html.dart' as html;

import '../../../providers/finance_providers.dart';
import '../../../utils/donation_display.dart';
import '../../../utils/record_date_filter.dart';
import '../../../widgets/app_loading.dart';
import '../../admin/widgets/finance_module_design.dart'
    hide formatPaymentMethod;
import '../widgets/finance_records_layout.dart';
import '../widgets/certificate_payment_widgets.dart';
import '../../../utils/request_workflow.dart';
import '../../../services/certificate_fee_repository.dart';
import '../../../services/donations_repository.dart';
import '../../admin/pages/admin_certificate_fees_page.dart'
    show RecordCertificateFeeForm;
import '../../../services/report_pdf_service.dart';

class FinanceCertificateFeesPage extends ConsumerStatefulWidget {
  const FinanceCertificateFeesPage({super.key});

  @override
  ConsumerState<FinanceCertificateFeesPage> createState() =>
      _FinanceCertificateFeesPageState();
}

class _FinanceCertificateFeesPageState
    extends ConsumerState<FinanceCertificateFeesPage> {
  bool _exportBusy = false;
  bool _actionBusy = false;
  String _filterType = 'All';

  static const _certificateTypes = [
    'Baptism',
    'Marriage',
    'Confirmation',
    'Death',
    'Good Moral',
    'No Record',
  ];

  static String _certTypeKey(Map<String, dynamic> d) {
    final t = (d['certificate_type'] as String?)?.trim();
    if (t == null || t.isEmpty || t == 'Parish Certification') return 'Baptism';
    return t;
  }

  /// Short tile label for the PDF breakdown ("Death" reads "Funeral").
  static String _typeTileLabel(String key) => key == 'Death' ? 'Funeral' : key;
  static String _certTypeLabel(Map<String, dynamic> d) => _typeTileLabel(_certTypeKey(d));

  DateTime? _from;
  DateTime? _to;

  static final _style =
      FinanceModuleStyle.of(FinanceModuleKind.certificateFees);

  List<Map<String, dynamic>> _certificateRows(List<Map<String, dynamic>> rows) {
    return rows.where((r) {
      final campaign =
          (r['campaign'] ?? '').toString().trim().toLowerCase();
      return campaign == 'certificate';
    }).toList();
  }

  List<Map<String, dynamic>> _filterRows(List<Map<String, dynamic>> rows) {
    var list = _certificateRows(rows);
    if (_filterType != 'All') {
      list = list.where((r) => _certTypeKey(r) == _filterType).toList();
    }
    if (_from != null || _to != null) {
      list = list
          .where(
            (r) => RecordDateFilter.matchesValue(
              r['created_at'],
              from: _from,
              to: _to,
            ),
          )
          .toList();
    }
    return list;
  }

  Future<void> _exportPdf(List<Map<String, dynamic>> rows) async {
    if (_exportBusy) return;
    setState(() => _exportBusy = true);
    try {
      final filtered = _filterRows(rows);
      final collected = filtered.where((r) => !FeePaymentStatus.isAwaitingPayment(r)).toList();
      final grandTotal = collected.fold<double>(0, (t, r) => t + ((r['amount'] as num?)?.toDouble() ?? 0));
      final awaiting = filtered.length - collected.length;
      final bytesNew = await ReportPdfService.tableReport(
        title: 'Certificate Payments Report',
        period: [
          ReportPdfService.periodLabel(_from, _to),
          if (_filterType != 'All')
            'Certificate: ${CertificateFeeRepository.getDisplayName(_filterType)}',
        ].join(' · '),
        headers: const ['Date', 'Payer', 'Certificate For', 'Certificate', 'Method', 'Status', 'Amount'],
        rows: [
          for (final r in filtered)
            [
              ReportPdfService.shortDate(r['created_at']),
              ReportPdfService.donorName(r),
              CertificateFeeRepository.certificateForLabel(r),
              (r['certificate_type'] ?? '—').toString(),
              formatPaymentMethod((r['method'] ?? 'cash').toString()),
              FeePaymentStatus.label(r),
              r['amount_pending'] == true ? 'Pending' : ReportPdfService.peso((r['amount'] as num?) ?? 0),
            ],
        ],
        right: const {6},
        tiles: [
          ['Total collected', ReportPdfService.peso(grandTotal), '${collected.length} paid'],
          if (awaiting > 0)
            ['Pending for payment', '$awaiting', 'Not counted in the total'],
        ],
        breakdown: _filterType == 'All'
            ? ReportPdfService.groupTotalTiles(collected, labelOf: _certTypeLabel, order: [for (final t in _certificateTypes) _typeTileLabel(t)])
            : const [],
        breakdownLabel: 'Total per certificate type',
        totalLine: 'Grand total: ${ReportPdfService.peso(grandTotal)}',
        landscape: false,
        signatures: const [['Prepared by:', 'Finance Officer'], ['Verified by:', 'Parish Administrator']],
        generatedBy: ReportPdfService.currentUserLabel(),
      );

      final bytes = bytesNew;
      final name =
          'certificate_payments_${DateTime.now().millisecondsSinceEpoch}.pdf';

      if (kIsWeb) {
        final base64Str = base64Encode(bytes);
        final url = 'data:application/pdf;base64,$base64Str';
        (html.AnchorElement(href: url)..setAttribute('download', name)).click();
      } else {
        await Printing.sharePdf(bytes: bytes, filename: name);
      }

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Certificate Payments PDF exported.')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Export failed: $e')));
      }
    } finally {
      if (mounted) setState(() => _exportBusy = false);
    }
  }

  // ── Record a certificate fee (same form as Admin → Certificate Fees) ──
  Future<void> _markPaid(Map<String, dynamic> fee) async {
    setState(() => _actionBusy = true);
    try {
      final ok = await confirmCertificatePayment(context, fee);
      if (ok) ref.invalidate(donationsListProvider(200));
    } finally {
      if (mounted) setState(() => _actionBusy = false);
    }
  }

  Future<void> _recordCertificateFee() async {
    final result = await showFinanceFormSheet<Map<String, dynamic>>(
      context: context,
      style: _style,
      title: 'Record certificate fee',
      child: const RecordCertificateFeeForm(),
      actions: const [],
    );
    if (result == null) return;
    try {
      await DonationsRepository().create(
        amount: (result['amount'] as num).toDouble(),
        method: result['method']?.toString() ?? 'cash',
        campaign: 'certificate',
        certificateType: result['certificateType']?.toString(),
        donorName: result['payerName']?.toString(),
        certificateForName: result['certificateForName']?.toString(),
        anonymous: result['anonymous'] == true,
        createdAt: result['date'] as DateTime?,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Certificate fee recorded.')),
      );
      ref.invalidate(donationsListProvider(200));
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Could not save: $e')));
    }
  }

  // ── Edit / delete (same behaviour as Admin → Certificate Fees) ──
  Future<void> _editFee(Map<String, dynamic> record) async {
    final id = record['donation_id']?.toString() ?? '';
    if (id.isEmpty) return;
    final amountCtrl = TextEditingController(
      text: (record['amount'] as num?)?.toDouble().toStringAsFixed(2) ?? '0.00',
    );
    final payerCtrl =
        TextEditingController(text: record['donor_name']?.toString() ?? '');
    final certForCtrl = TextEditingController(
      text: record['certificate_for_name']?.toString() ?? '',
    );
    // Certificate fees are paid in cash at the parish office for now.
    const methods = ['cash'];
    var method = (record['method'] ?? 'cash').toString();
    if (!methods.contains(method)) method = 'cash';
    var type = _certTypeKey(record);
    if (!_certificateTypes.contains(type)) type = _certificateTypes.first;
    var anonymous = record['anonymous'] == true;

    final save = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('Edit Certificate Fee'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<String>(
                  initialValue: type,
                  decoration: const InputDecoration(
                    labelText: 'Certificate type',
                    prefixIcon: Icon(Icons.verified_outlined),
                    border: OutlineInputBorder(),
                  ),
                  isExpanded: true,
                  items: [
                    for (final t in _certificateTypes)
                      DropdownMenuItem(
                        value: t,
                        child: Text(
                          CertificateFeeRepository.getDisplayName(t),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                  onChanged: (v) => setDialogState(() => type = v ?? type),
                ),
                const SizedBox(height: 12),
                TextField(
                  key: const ValueKey('edit-fee-amount'),
                  controller: amountCtrl,
                  readOnly: true,
                  enableInteractiveSelection: false,
                  decoration: InputDecoration(
                    labelText: 'Amount (₱)',
                    prefixIcon: const Icon(Icons.payments),
                    suffixIcon: const Icon(Icons.lock_outline, size: 18),
                    helperText: 'Set by the certificate fee; cannot be edited here',
                    filled: true,
                    fillColor: Theme.of(context)
                        .colorScheme
                        .surfaceContainerHighest
                        .withValues(alpha: 0.5),
                    border: const OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: payerCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Payer Name',
                    prefixIcon: Icon(Icons.person),
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: certForCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Certificate For',
                    hintText: 'Person named on the certificate',
                    prefixIcon: Icon(Icons.badge_outlined),
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                CheckboxListTile(
                  value: anonymous,
                  onChanged: (v) => setDialogState(() => anonymous = v ?? false),
                  title: const Text('Anonymous'),
                  controlAffinity: ListTileControlAffinity.leading,
                  contentPadding: EdgeInsets.zero,
                ),
                const SizedBox(height: 8),
                DropdownButtonFormField<String>(
                  initialValue: method,
                  decoration: const InputDecoration(
                    labelText: 'Method',
                    prefixIcon: Icon(Icons.payment),
                    border: OutlineInputBorder(),
                  ),
                  items: [
                    for (final m in methods)
                      DropdownMenuItem(
                        value: m,
                        child: Text(formatPaymentMethod(m)),
                      ),
                  ],
                  onChanged: (v) => setDialogState(() => method = v ?? 'cash'),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: _style.accent),
              onPressed: () {
                final a = double.tryParse(amountCtrl.text.trim());
                if (a == null || a <= 0) {
                  ScaffoldMessenger.of(dialogContext).showSnackBar(
                    const SnackBar(content: Text('Please enter a valid amount')),
                  );
                  return;
                }
                Navigator.of(dialogContext).pop(true);
              },
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
    if (save != true || !mounted) return;
    setState(() => _actionBusy = true);
    try {
      await DonationsRepository().update(
        id,
        amount: double.parse(amountCtrl.text.trim()),
        method: method,
        campaign: 'certificate',
        certificateType: type,
        donorName: payerCtrl.text.trim().isNotEmpty ? payerCtrl.text.trim() : null,
        certificateForName: certForCtrl.text,
        anonymous: anonymous,
      );
      if (!mounted) return;
      ref.invalidate(donationsListProvider(200));
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Certificate fee updated.')),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Update failed: $e')));
      }
    } finally {
      if (mounted) setState(() => _actionBusy = false);
    }
  }

  Future<void> _deleteFee(Map<String, dynamic> record) async {
    final id = record['donation_id']?.toString() ?? '';
    if (id.isEmpty) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Delete Certificate Fee'),
        content: const Text('Are you sure? This cannot be undone.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            style: FilledButton.styleFrom(backgroundColor: Colors.red),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _actionBusy = true);
    try {
      await DonationsRepository().delete(id);
      if (!mounted) return;
      ref.invalidate(donationsListProvider(200));
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Certificate fee deleted.')));
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Delete failed: $e')));
      }
    } finally {
      if (mounted) setState(() => _actionBusy = false);
    }
  }

  Widget _headerActions(Widget? exportBtn) => Wrap(
        spacing: 8,
        runSpacing: 8,
        alignment: WrapAlignment.end,
        children: [
          FilledButton.icon(
            key: const ValueKey('add-certificate-fee'),
            style: FilledButton.styleFrom(backgroundColor: _style.accent),
            onPressed: _recordCertificateFee,
            icon: const Icon(Icons.add, size: 18),
            label: const Text('Add Certificate Fee'),
          ),
          ?exportBtn,
        ],
      );

  Widget _buildShell({
    required Widget body,
    List<Widget> summaryChips = const [],
    int? recordCount,
    Widget? exportBtn,
  }) {
    return FinanceRecordsLayout(
      style: _style,
      title: 'Certificate Records',
      subtitle: 'Certificate payment records from donations.',
      from: _from,
      to: _to,
      onFromChanged: (d) => setState(() => _from = d),
      onToChanged: (d) => setState(() => _to = d),
      onClearDates: () => setState(() {
        _from = null;
        _to = null;
      }),
      onRefresh: () => ref.invalidate(donationsListProvider(200)),
      exportButton: _headerActions(exportBtn),
      summaryChips: summaryChips,
      recordCount: recordCount,
      extraFilters: DropdownButtonFormField<String>(
        key: const ValueKey('certificate-type-filter'),
        initialValue: _filterType,
        // Fill the filter's width and cut long names ("Certificate of Good
        // Moral Character") with an ellipsis instead of overflowing it.
        isExpanded: true,
        decoration: InputDecoration(
          labelText: 'Certificate type',
          prefixIcon: Icon(Icons.verified_outlined, color: _style.accent),
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
          isDense: true,
          contentPadding:
              const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        ),
        items: [
          const DropdownMenuItem(value: 'All', child: Text('All')),
          for (final t in _certificateTypes)
            DropdownMenuItem(
              value: t,
              child: Text(
                CertificateFeeRepository.getDisplayName(t),
                overflow: TextOverflow.ellipsis,
              ),
            ),
        ],
        onChanged: (v) => setState(() => _filterType = v ?? 'All'),
      ),
      body: body,
    );
  }

  @override
  Widget build(BuildContext context) {
    final donationsAsync = ref.watch(donationsListProvider(200));

    Widget? exportBtn;
    exportBtn = donationsAsync.whenOrNull(
      data: (rows) => FilledButton.icon(
        style: FilledButton.styleFrom(backgroundColor: _style.accent),
        onPressed: _exportBusy ? null : () => _exportPdf(rows),
        icon: _exportBusy
            ? const SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: Colors.white,
                ),
              )
            : const Icon(Icons.picture_as_pdf, size: 18),
        label: const Text('Export PDF'),
      ),
    );

    return donationsAsync.when(
      data: (rows) {
        final filtered = _filterRows(rows);

        if (filtered.isEmpty) {
          return _buildShell(
            exportBtn: exportBtn,
            body: FinanceEmptyState(style: _style),
          );
        }

        double total = 0;
        var awaiting = 0;
        for (final r in filtered) {
          if (FeePaymentStatus.isAwaitingPayment(r)) {
            awaiting++;
            continue;
          }
          total += (r['amount'] as num?)?.toDouble() ?? 0;
        }

        return _buildShell(
          exportBtn: exportBtn,
          summaryChips: [
            FinanceSummaryChip(
              label: 'Collected',
              value: '₱${total.toStringAsFixed(2)}',
              color: _style.accent,
            ),
            if (awaiting > 0)
              FinanceSummaryChip(
                label: 'Pending for payment',
                value: '$awaiting',
                color: Colors.orange.shade800,
              ),
          ],
          recordCount: filtered.length,
          body: FinanceRecordsTableCard(
            style: _style,
            child: LayoutBuilder(
              builder: (context, constraints) {
                return SingleChildScrollView(
                  scrollDirection: Axis.vertical,
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: ConstrainedBox(
                      constraints:
                          BoxConstraints(minWidth: constraints.maxWidth),
                      child: DataTable(
                        headingRowColor: WidgetStatePropertyAll(
                          _style.accentSoft,
                        ),
                        columns: const [
                          DataColumn(label: Text('Date')),
                          DataColumn(label: Text('Payer')),
                          DataColumn(label: Text('Certificate For')),
                          DataColumn(label: Text('Certificate')),
                          DataColumn(label: Text('Method')),
                          DataColumn(label: Text('Status')),
                          DataColumn(
                            label: Text('Amount (₱)'),
                            numeric: true,
                          ),
                          DataColumn(label: Text('Actions')),
                        ],
                        rows: filtered.map((r) {
                          final ts = r['created_at'];
                          String dateStr = '—';
                          if (ts != null) {
                            try {
                              final dt = ts is DateTime
                                  ? ts
                                  : DateTime.tryParse(ts.toString());
                              if (dt != null) {
                                dateStr =
                                    DateFormat('MMM d, yyyy').format(dt);
                              }
                            } catch (_) {}
                          }
                          final payer = r['anonymous'] == true
                              ? 'Anonymous'
                              : (r['donor_name']
                                            ?.toString()
                                            .trim()
                                            .isNotEmpty ==
                                        true
                                    ? r['donor_name'].toString()
                                    : '—');
                          final amount = (r['amount'] as num?)
                                  ?.toDouble()
                                  .toStringAsFixed(2) ??
                              '0.00';
                          return DataRow(
                            cells: [
                              DataCell(Text(dateStr)),
                              DataCell(
                                Text(
                                  payer,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                              ),
                              DataCell(Text(CertificateFeeRepository.certificateForLabel(r))),
                              DataCell(
                                Text(
                                  CertificateFeeRepository.getDisplayName(
                                    _certTypeKey(r),
                                  ),
                                ),
                              ),
                              DataCell(
                                Text(
                                  formatPaymentMethod(
                                    (r['method'] ?? 'cash').toString(),
                                  ),
                                ),
                              ),
                              DataCell(CertificatePaymentStatusChip(fee: r)),
                              DataCell(
                                Text(
                                  amount,
                                  style: TextStyle(
                                    fontWeight: FontWeight.bold,
                                    color: FeePaymentStatus.isAwaitingPayment(r)
                                        ? Colors.grey.shade600
                                        : _style.accent,
                                  ),
                                ),
                              ),
                              DataCell(
                                Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    if (FeePaymentStatus.isAwaitingPayment(r))
                                      Padding(
                                        padding: const EdgeInsets.only(right: 4),
                                        child: FilledButton.tonalIcon(
                                          onPressed: _actionBusy
                                              ? null
                                              : () => _markPaid(r),
                                          icon: const Icon(
                                            Icons.payments_outlined,
                                            size: 18,
                                          ),
                                          label: const Text('Mark Paid'),
                                        ),
                                      ),
                                    IconButton(
                                      icon: const Icon(Icons.edit_outlined,
                                          size: 20),
                                      tooltip: 'Edit',
                                      onPressed: _actionBusy
                                          ? null
                                          : () => _editFee(r),
                                    ),
                                    IconButton(
                                      icon: const Icon(Icons.delete_outline,
                                          size: 20),
                                      tooltip: 'Delete',
                                      color:
                                          Theme.of(context).colorScheme.error,
                                      onPressed: _actionBusy
                                          ? null
                                          : () => _deleteFee(r),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          );
                        }).toList(),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        );
      },
      loading: () => _buildShell(
        exportBtn: exportBtn,
        body: const Center(child: AppLoading()),
      ),
      error: (e, _) => _buildShell(
        exportBtn: exportBtn,
        body: Center(child: Text('Failed to load records: $e')),
      ),
    );
  }
}
