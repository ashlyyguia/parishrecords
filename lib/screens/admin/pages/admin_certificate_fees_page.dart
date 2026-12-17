// ignore_for_file: use_build_context_synchronously
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:universal_html/html.dart' as html;

import '../../../utils/firestore_date.dart';
import '../../../utils/record_date_filter.dart';
import '../../../widgets/app_loading.dart';
import '../../../widgets/record_date_range_filters.dart';
import '../../../services/certificate_fee_repository.dart';
import '../../../services/donations_repository.dart';
import '../widgets/finance_module_design.dart';
import '../../../services/report_pdf_service.dart';
import '../../../utils/request_workflow.dart';
import '../../finance/widgets/certificate_payment_widgets.dart';

class AdminCertificateFeesPage extends ConsumerStatefulWidget {
  const AdminCertificateFeesPage({super.key});
  @override
  ConsumerState<AdminCertificateFeesPage> createState() =>
      _AdminCertificateFeesPageState();
}

class _AdminCertificateFeesPageState
    extends ConsumerState<AdminCertificateFeesPage> {
  int _refreshKey = 0;
  bool _feePdfBusy = false;
  bool _actionBusy = false;
  DateTime? _from;
  DateTime? _to;

  /// Short tile label for the PDF breakdown ("Death" reads "Funeral").
  static String _pdfTypeLabel(String key) => key == 'Death' ? 'Funeral' : key;

  Future<void> _exportFeesPdf(List<Map<String, dynamic>> rows) async {
    if (_feePdfBusy) return;
    setState(() => _feePdfBusy = true);
    try {
      final paid =
          rows.where((r) => !FeePaymentStatus.isAwaitingPayment(r)).toList();
      final awaiting = rows.length - paid.length;
      final total = paid.fold<double>(
        0,
        (t, r) => t + ((r['amount'] as num?)?.toDouble() ?? 0),
      );
      final bytes = await ReportPdfService.tableReport(
        title: 'Certificate Payments Report',
        period: ReportPdfService.periodLabel(_from, _to),
        headers: const [
          'Date',
          'Payer',
          'Certificate For',
          'Certificate',
          'Method',
          'Status',
          'Amount',
        ],
        rows: [
          for (final r in rows)
            [
              ReportPdfService.shortDate(r['created_at']),
              ReportPdfService.donorName(r),
              CertificateFeeRepository.certificateForLabel(r),
              _CertificateFeesDataTable.certificateLabel(r),
              formatPaymentMethod((r['method'] ?? 'cash').toString()),
              FeePaymentStatus.label(r),
              ReportPdfService.peso((r['amount'] as num?) ?? 0),
            ],
        ],
        widths: const {
          0: pw.FixedColumnWidth(72),
          4: pw.FixedColumnWidth(58),
          5: pw.FixedColumnWidth(80),
          6: pw.FixedColumnWidth(72),
        },
        right: const {6},
        tiles: [
          [
            'Total collected',
            ReportPdfService.peso(total),
            '${paid.length} payments',
          ],
          [
            'Average fee',
            ReportPdfService.peso(paid.isEmpty ? 0 : total / paid.length),
          ],
          if (awaiting > 0)
            ['Pending for payment', '$awaiting', 'Not counted in the total'],
        ],
        breakdown: ReportPdfService.groupTotalTiles(
          paid,
          labelOf: (r) =>
              _pdfTypeLabel(_CertificateFeesPanel.certificateTypeKey(r)),
          order: [
            for (final t in _CertificateFeesPanel._certificateTypes)
              _pdfTypeLabel(t),
          ],
        ),
        breakdownLabel: 'Total per certificate type',
        totalLine: 'Grand total: ${ReportPdfService.peso(total)}',
        signatures: const [
          ['Prepared by:', 'Finance Officer'],
          ['Noted by:', 'Parish Priest'],
        ],
        generatedBy: ReportPdfService.currentUserLabel(),
      );
      await _savePdf(
        bytes,
        'certificate_payments_${DateTime.now().millisecondsSinceEpoch}.pdf',
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Certificate payments PDF exported.')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Export failed: $e')));
      }
    } finally {
      if (mounted) setState(() => _feePdfBusy = false);
    }
  }

  Future<void> _savePdf(List<int> bytes, String name) async {
    if (kIsWeb) {
      final url = 'data:application/pdf;base64,${base64Encode(bytes)}';
      (html.AnchorElement(href: url)..setAttribute('download', name)).click();
    } else {
      await Printing.sharePdf(bytes: Uint8List.fromList(bytes), filename: name);
    }
  }

  Future<void> _setFees() async {
    final saved = await showFinanceFormSheet<bool>(
      context: context,
      style: FinanceModuleStyle.of(FinanceModuleKind.certificateFees),
      title: 'Set certificate fees',
      child: const CertificateFeeSettingsForm(),
      actions: const [],
    );
    if (saved == null || !mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          saved ? 'Certificate fees updated.' : 'No fee changes to save.',
        ),
      ),
    );
  }

  Future<void> _markPaid(Map<String, dynamic> fee) async {
    final ok = await confirmCertificatePayment(context, fee);
    if (ok && mounted) setState(() => _refreshKey++);
  }

  Future<void> _recordCertificateFee() async {
    final result = await showFinanceFormSheet<Map<String, dynamic>>(
      context: context,
      style: FinanceModuleStyle.of(FinanceModuleKind.certificateFees),
      title: 'Record certificate fee',
      child: const RecordCertificateFeeForm(),
      actions: const [],
    );
    if (result != null) {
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
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Certificate fee recorded.')),
          );
          setState(() => _refreshKey++);
        }
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(SnackBar(content: Text('Error: $e')));
        }
      }
    }
  }

  List<Map<String, dynamic>> _filterCertificateRows(
    List<Map<String, dynamic>> all,
  ) {
    var rows = all.where((d) {
      final raw = (d['campaign'] ?? '').toString().trim().toLowerCase();
      return raw == 'certificate';
    }).toList();
    if (_from != null || _to != null) {
      rows = rows
          .where(
            (r) => RecordDateFilter.matchesValue(
              r['created_at'],
              from: _from,
              to: _to,
            ),
          )
          .toList();
    }
    return rows;
  }

  Future<void> _generateCertificateReport() async {
    try {
      final all = await DonationsRepository().list(limit: 200);
      final rows = _filterCertificateRows(all)
          .where((r) => !FeePaymentStatus.isAwaitingPayment(r))
          .toList();
      if (rows.isEmpty) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('No certificate fees to export.')),
          );
        }
        return;
      }
      await _exportFeesPdf(rows);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Report failed: $e')));
      }
    }
  }

  Future<void> _editDonation(Map<String, dynamic> record) async {
    final donationId = record['donation_id']?.toString() ?? '';
    if (donationId.isEmpty) return;

    final amountController = TextEditingController(
      text: (record['amount'] as num?)?.toDouble().toStringAsFixed(2) ?? '0.00',
    );
    final donorController = TextEditingController(
      text: record['donor_name']?.toString() ?? '',
    );
    final certForController = TextEditingController(
      text: record['certificate_for_name']?.toString() ?? '',
    );
    final methods = ['cash', 'gcash', 'bank_transfer', 'check', 'card'];
    String selectedMethod = record['method']?.toString() ?? 'cash';
    const selectedCampaign = 'certificate';
    String selectedType = _CertificateFeesPanel.certificateTypeKey(record);
    bool anonymous = record['anonymous'] == true;

    await showDialog(
      context: context,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            return AlertDialog(
              title: const Text('Edit Certificate Fee'),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    DropdownButtonFormField<String>(
                      value:
                          _CertificateFeesPanel._certificateTypes.contains(
                            selectedType,
                          )
                          ? selectedType
                          : _CertificateFeesPanel._certificateTypes.first,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'Certificate type',
                        prefixIcon: Icon(Icons.verified_outlined),
                        border: OutlineInputBorder(),
                      ),
                      items: _CertificateFeesPanel._certificateTypes
                          .map(
                            (t) => DropdownMenuItem(
                              value: t,
                              child: Text(
                                CertificateFeeRepository.getDisplayName(t),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          )
                          .toList(),
                      onChanged: (v) => setDialogState(
                        () => selectedType = v ?? selectedType,
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: amountController,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: const InputDecoration(
                        labelText: 'Amount (₱)',
                        prefixIcon: Icon(Icons.payments),
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: donorController,
                      decoration: const InputDecoration(
                        labelText: 'Payer Name',
                        prefixIcon: Icon(Icons.person),
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: certForController,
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
                      onChanged: (v) =>
                          setDialogState(() => anonymous = v ?? false),
                      title: const Text('Anonymous'),
                      controlAffinity: ListTileControlAffinity.leading,
                      contentPadding: EdgeInsets.zero,
                    ),
                    const SizedBox(height: 8),
                    DropdownButtonFormField<String>(
                      value: selectedMethod,
                      decoration: const InputDecoration(
                        labelText: 'Method',
                        prefixIcon: Icon(Icons.payment),
                        border: OutlineInputBorder(),
                      ),
                      items: methods
                          .map(
                            (m) => DropdownMenuItem(
                              value: m,
                              child: Text(formatPaymentMethod(m)),
                            ),
                          )
                          .toList(),
                      onChanged: (v) =>
                          setDialogState(() => selectedMethod = v ?? 'cash'),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(dialogContext).pop(),
                  child: const Text('Cancel'),
                ),
                FilledButton(
                  onPressed: () async {
                    final amount = double.tryParse(
                      amountController.text.trim(),
                    );
                    if (amount == null || amount <= 0) {
                      ScaffoldMessenger.of(dialogContext).showSnackBar(
                        const SnackBar(
                          content: Text('Please enter a valid amount'),
                        ),
                      );
                      return;
                    }
                    Navigator.of(dialogContext).pop();
                    if (!mounted) return;
                    setState(() => _actionBusy = true);
                    try {
                      await DonationsRepository().update(
                        donationId,
                        amount: amount,
                        method: selectedMethod,
                        campaign: selectedCampaign,
                        certificateType: selectedType,
                        donorName: donorController.text.trim().isNotEmpty
                            ? donorController.text.trim()
                            : null,
                        certificateForName: certForController.text,
                        anonymous: anonymous,
                      );
                      if (!mounted) return;
                      setState(() => _refreshKey++);
                      if (mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text('Certificate fee updated.'),
                          ),
                        );
                      }
                    } catch (e) {
                      if (mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(content: Text('Update failed: $e')),
                        );
                      }
                    } finally {
                      if (mounted) setState(() => _actionBusy = false);
                    }
                  },
                  child: const Text('Save'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  Future<void> _deleteDonation(String id) async {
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
    if (ok != true) return;
    if (!mounted) return;
    setState(() => _actionBusy = true);
    try {
      await DonationsRepository().delete(id);
      if (!mounted) return;
      setState(() => _refreshKey++);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Certificate fee deleted.')));
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Delete failed: $e')));
      }
    } finally {
      if (mounted) setState(() => _actionBusy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return FinanceModulePage(
      module: FinanceModuleKind.certificateFees,
      body: _CertificateFeesPanel(
        refreshKey: _refreshKey,
        pdfBusy: _feePdfBusy,
        from: _from,
        to: _to,
        onFromChanged: (d) => setState(() => _from = d),
        onToChanged: (d) => setState(() => _to = d),
        onClearDates: () => setState(() {
          _from = null;
          _to = null;
        }),
        onReportPdf: _generateCertificateReport,
        onRecord: _recordCertificateFee,
        onSetFees: _setFees,
        onExportTable: _exportFeesPdf,
        onEdit: _editDonation,
        onDelete: _deleteDonation,
        onMarkPaid: _markPaid,
      ),
    );
  }
}

class _CertificateFeesPanel extends StatelessWidget {
  const _CertificateFeesPanel({
    required this.refreshKey,
    required this.pdfBusy,
    this.from,
    this.to,
    required this.onFromChanged,
    required this.onToChanged,
    required this.onClearDates,
    required this.onReportPdf,
    required this.onRecord,
    required this.onSetFees,
    required this.onExportTable,
    required this.onEdit,
    required this.onDelete,
    required this.onMarkPaid,
  });

  static const _certificateTypes = [
    'Baptism',
    'Marriage',
    'Confirmation',
    'Death',
    'Good Moral',
    'No Record',
  ];

  static String certificateTypeKey(Map<String, dynamic> d) {
    final t = (d['certificate_type'] as String?)?.trim();
    if (t != null && t.isNotEmpty) {
      if (t == 'Parish Certification') return 'Baptism';
      return t;
    }
    return 'Baptism';
  }

  final int refreshKey;
  final bool pdfBusy;
  final DateTime? from;
  final DateTime? to;
  final ValueChanged<DateTime?> onFromChanged;
  final ValueChanged<DateTime?> onToChanged;
  final VoidCallback onClearDates;
  final VoidCallback onReportPdf;
  final VoidCallback onRecord;
  final VoidCallback onSetFees;
  final Future<void> Function(List<Map<String, dynamic>>) onExportTable;
  final Future<void> Function(Map<String, dynamic>) onEdit;
  final Future<void> Function(String) onDelete;
  final Future<void> Function(Map<String, dynamic>) onMarkPaid;

  @override
  Widget build(BuildContext context) {
    final style = FinanceModuleStyle.of(FinanceModuleKind.certificateFees);

    return FutureBuilder<List<Map<String, dynamic>>>(
      key: ValueKey(refreshKey),
      future: DonationsRepository().list(limit: 100),
      builder: (context, snap) {
        var rows = (snap.data ?? []).where((d) {
          final raw = (d['campaign'] ?? '').toString().trim().toLowerCase();
          return raw == 'certificate';
        }).toList();

        if (from != null || to != null) {
          rows = rows
              .where(
                (r) => RecordDateFilter.matchesValue(
                  r['created_at'],
                  from: from,
                  to: to,
                ),
              )
              .toList();
        }

        final byType = <String, double>{
          for (final t in _certificateTypes) t: 0,
        };
        var grandTotal = 0.0;
        var awaitingCount = 0;
        for (final r in rows) {
          if (FeePaymentStatus.isAwaitingPayment(r)) {
            awaitingCount++;
            continue;
          }
          final amt = (r['amount'] as num?)?.toDouble() ?? 0;
          final key = certificateTypeKey(r);
          byType[key] = (byType[key] ?? 0) + amt;
          grandTotal += amt;
        }

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _CertificateFeesTopToolbar(
              style: style,
              from: from,
              to: to,
              pdfBusy: pdfBusy,
              onFromChanged: onFromChanged,
              onToChanged: onToChanged,
              onClearDates: onClearDates,
              onReportPdf: onReportPdf,
              onRecord: onRecord,
              onSetFees: onSetFees,
            ),
            if (snap.hasData) ...[
              const SizedBox(height: 16),
              _CertificateFeesAnalyticsGrid(
                style: style,
                total: grandTotal,
                recordCount: rows.length - awaitingCount,
                awaitingCount: awaitingCount,
                byType: byType,
              ),
            ],
            const SizedBox(height: 20),
            FinanceSectionTitle(
              title: 'Certificate fee records',
              style: style,
              trailing: snap.hasData && rows.isNotEmpty
                  ? TextButton.icon(
                      onPressed: pdfBusy ? null : () => onExportTable(rows),
                      icon: pdfBusy
                          ? SizedBox(
                              width: 14,
                              height: 14,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: style.accent,
                              ),
                            )
                          : Icon(Icons.download_rounded, color: style.accent),
                      label: Text(
                        'Export',
                        style: TextStyle(color: style.accent),
                      ),
                    )
                  : null,
            ),
            if (snap.connectionState == ConnectionState.waiting)
              const Padding(
                padding: EdgeInsets.all(32),
                child: Center(child: AppLoading()),
              )
            else if (rows.isEmpty)
              FinanceEmptyState(style: style)
            else
              _CertificateFeesDataTable(
                rows: rows,
                style: style,
                onEdit: onEdit,
                onDelete: onDelete,
                onMarkPaid: onMarkPaid,
              ),
          ],
        );
      },
    );
  }
}

class _CertificateFeesTopToolbar extends StatelessWidget {
  const _CertificateFeesTopToolbar({
    required this.style,
    required this.from,
    required this.to,
    required this.pdfBusy,
    required this.onFromChanged,
    required this.onToChanged,
    required this.onClearDates,
    required this.onReportPdf,
    required this.onRecord,
    required this.onSetFees,
  });

  final FinanceModuleStyle style;
  final DateTime? from;
  final DateTime? to;
  final bool pdfBusy;
  final ValueChanged<DateTime?> onFromChanged;
  final ValueChanged<DateTime?> onToChanged;
  final VoidCallback onClearDates;
  final VoidCallback onReportPdf;
  final VoidCallback onRecord;
  final VoidCallback onSetFees;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: cs.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: cs.outlineVariant.withValues(alpha: 0.35)),
        boxShadow: [
          BoxShadow(
            color: cs.shadow.withValues(alpha: 0.05),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final stacked = constraints.maxWidth < 720;
          final filters = RecordDateRangeFilters(
            from: from,
            to: to,
            fromLabel: 'From',
            toLabel: 'To',
            onFromChanged: onFromChanged,
            onToChanged: onToChanged,
            onClear: onClearDates,
          );
          final actions = Wrap(
            spacing: 10,
            runSpacing: 8,
            alignment: WrapAlignment.end,
            children: [
              OutlinedButton.icon(
                onPressed: pdfBusy ? null : onReportPdf,
                icon: pdfBusy
                    ? SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: style.accent,
                        ),
                      )
                    : const Icon(Icons.picture_as_pdf_outlined),
                label: const Text('Report PDF'),
              ),
              OutlinedButton.icon(
                onPressed: onSetFees,
                icon: const Icon(Icons.price_change_outlined),
                label: const Text('Set fees'),
              ),
              FilledButton.icon(
                onPressed: onRecord,
                icon: const Icon(Icons.verified_outlined),
                label: const Text('Record fee'),
                style: FilledButton.styleFrom(
                  backgroundColor: style.accent,
                  foregroundColor: style.onAccent,
                ),
              ),
            ],
          );

          if (stacked) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [filters, const SizedBox(height: 12), actions],
            );
          }
          return Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(child: filters),
              const SizedBox(width: 16),
              actions,
            ],
          );
        },
      ),
    );
  }
}

class _CertificateFeesAnalyticsGrid extends StatelessWidget {
  const _CertificateFeesAnalyticsGrid({
    required this.style,
    required this.total,
    required this.recordCount,
    this.awaitingCount = 0,
    required this.byType,
  });

  final FinanceModuleStyle style;
  final double total;
  final int recordCount;
  final int awaitingCount;
  final Map<String, double> byType;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;

    final typeEntries = <MapEntry<String, double>>[];
    for (final t in _CertificateFeesPanel._certificateTypes) {
      typeEntries.add(MapEntry(t, byType[t] ?? 0));
    }
    for (final e in byType.entries) {
      if (e.key == 'Parish Certification') continue;
      if (!_CertificateFeesPanel._certificateTypes.contains(e.key)) {
        typeEntries.add(e);
      }
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [style.accent.withValues(alpha: 0.12), style.accentSoft],
            ),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: style.accent.withValues(alpha: 0.2)),
          ),
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: style.accent.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(
                  Icons.verified_outlined,
                  color: style.accent,
                  size: 22,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Total collected',
                      style: theme.textTheme.labelLarge?.copyWith(
                        color: cs.onSurface.withValues(alpha: 0.7),
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Text(
                      '₱${total.toStringAsFixed(2)}',
                      style: theme.textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.w800,
                        color: style.accent,
                      ),
                    ),
                    Text(
                      '$recordCount paid record${recordCount == 1 ? '' : 's'} in view'
                      '${awaitingCount > 0 ? ' · $awaitingCount pending for payment' : ''}',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: cs.onSurface.withValues(alpha: 0.55),
                        fontSize: 11,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        LayoutBuilder(
          builder: (context, constraints) {
            final w = constraints.maxWidth;
            final cols = w > 720 ? 4 : (w > 400 ? 2 : 1);
            return GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: cols,
                mainAxisSpacing: 8,
                crossAxisSpacing: 8,
                childAspectRatio: cols == 1 ? 3.4 : 2.35,
              ),
              itemCount: typeEntries.length,
              itemBuilder: (context, i) {
                final e = typeEntries[i];
                return _CertificateTypeCard(
                  label: CertificateFeeRepository.getDisplayName(e.key),
                  amount: e.value,
                  color: CertificateFeeRepository.getColor(e.key),
                  icon: CertificateFeeRepository.getIcon(e.key),
                );
              },
            );
          },
        ),
      ],
    );
  }
}

class _CertificateTypeCard extends StatelessWidget {
  const _CertificateTypeCard({
    required this.label,
    required this.amount,
    required this.color,
    required this.icon,
  });

  final String label;
  final double amount;
  final Color color;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withValues(alpha: 0.22)),
        boxShadow: [
          BoxShadow(
            color: color.withValues(alpha: 0.06),
            blurRadius: 6,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(6),
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Icon(icon, size: 16, color: color),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: Colors.grey.shade800,
                  ),
                ),
                Text(
                  '₱${amount.toStringAsFixed(2)}',
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w800,
                    color: color,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _CertificateFeesDataTable extends StatelessWidget {
  const _CertificateFeesDataTable({
    required this.rows,
    required this.style,
    required this.onEdit,
    required this.onDelete,
    required this.onMarkPaid,
  });

  final List<Map<String, dynamic>> rows;
  final FinanceModuleStyle style;
  final Future<void> Function(Map<String, dynamic>) onEdit;
  final Future<void> Function(String) onDelete;
  final Future<void> Function(Map<String, dynamic>) onMarkPaid;

  static String certificateLabel(Map<String, dynamic> d) {
    final key = _CertificateFeesPanel.certificateTypeKey(d);
    return CertificateFeeRepository.getDisplayName(key);
  }

  static String _payerName(Map<String, dynamic> d) {
    if (d['anonymous'] == true) return 'Anonymous';
    final name = d['donor_name']?.toString().trim() ?? '';
    return name.isNotEmpty ? name : '—';
  }

  static double _amount(Map<String, dynamic> d) =>
      (d['amount'] as num?)?.toDouble() ?? 0;

  static String _methodLabel(Map<String, dynamic> d) =>
      formatPaymentMethod((d['method'] ?? 'cash').toString());

  static String _dateLabel(Map<String, dynamic> d) {
    final dt = parseFirestoreDate(d['created_at']);
    return dt != null ? DateFormat('MMM d, yyyy').format(dt) : '—';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;

    return LayoutBuilder(
      builder: (context, constraints) {
        final tableWidth = constraints.maxWidth > 0
            ? constraints.maxWidth
            : MediaQuery.sizeOf(context).width;

        return Container(
          margin: const EdgeInsets.only(top: 8),
          width: double.infinity,
          decoration: BoxDecoration(
            color: cs.surface,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: cs.outlineVariant.withValues(alpha: 0.45),
            ),
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(16),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: ConstrainedBox(
                constraints: BoxConstraints(minWidth: tableWidth),
                child: DataTable(
                  headingRowColor: WidgetStatePropertyAll(
                    style.accent.withValues(alpha: 0.14),
                  ),
                  headingTextStyle: theme.textTheme.labelLarge?.copyWith(
                    fontWeight: FontWeight.bold,
                    color: style.accent,
                  ),
                  dataRowMinHeight: 52,
                  dataRowMaxHeight: 72,
                  columnSpacing: 28,
                  horizontalMargin: 20,
                  columns: const [
                    DataColumn(label: Text('Date')),
                    DataColumn(label: Text('Payer')),
                    DataColumn(label: Text('Certificate For')),
                    DataColumn(label: Text('Certificate')),
                    DataColumn(label: Text('Status')),
                    DataColumn(label: Text('Payment'), numeric: true),
                    DataColumn(label: Text('Actions')),
                  ],
                  rows: rows.map((d) {
                    final id = (d['donation_id'] ?? d['id'] ?? '').toString();
                    final typeKey = _CertificateFeesPanel.certificateTypeKey(d);
                    final typeColor = CertificateFeeRepository.getColor(
                      typeKey,
                    );
                    final amt = _amount(d);
                    return DataRow(
                      cells: [
                        DataCell(
                          SizedBox(
                            width: 110,
                            child: Text(
                              _dateLabel(d),
                              style: theme.textTheme.bodyMedium,
                            ),
                          ),
                        ),
                        DataCell(
                          SizedBox(
                            width: 160,
                            child: Text(
                              _payerName(d),
                              style: theme.textTheme.bodyMedium?.copyWith(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ),
                        DataCell(
                          SizedBox(
                            width: 160,
                            child: Text(
                              CertificateFeeRepository.certificateForLabel(d),
                              style: theme.textTheme.bodyMedium,
                            ),
                          ),
                        ),
                        DataCell(
                          FinanceCategoryBadge(
                            label: certificateLabel(d),
                            color: typeColor,
                          ),
                        ),
                        DataCell(CertificatePaymentStatusChip(fee: d)),
                        DataCell(
                          Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              Text(
                                '₱${amt.toStringAsFixed(2)}',
                                style: theme.textTheme.titleSmall?.copyWith(
                                  fontWeight: FontWeight.w800,
                                  color: style.accent,
                                ),
                              ),
                              Text(
                                _methodLabel(d),
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: cs.onSurface.withValues(alpha: 0.55),
                                ),
                              ),
                            ],
                          ),
                        ),
                        DataCell(
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (FeePaymentStatus.isAwaitingPayment(d))
                                Padding(
                                  padding: const EdgeInsets.only(right: 4),
                                  child: FilledButton.tonalIcon(
                                    onPressed: () => onMarkPaid(d),
                                    icon: const Icon(
                                      Icons.payments_outlined,
                                      size: 18,
                                    ),
                                    label: const Text('Mark Paid'),
                                  ),
                                ),
                              IconButton(
                                tooltip: 'Edit',
                                icon: Icon(
                                  Icons.edit_outlined,
                                  color: style.accent,
                                ),
                                onPressed: () => onEdit(d),
                              ),
                              IconButton(
                                tooltip: 'Delete',
                                icon: Icon(
                                  Icons.delete_outline,
                                  color: Colors.red.shade400,
                                ),
                                onPressed: () => onDelete(id),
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
          ),
        );
      },
    );
  }
}

class RecordCertificateFeeForm extends StatefulWidget {
  const RecordCertificateFeeForm({super.key});
  @override
  State<RecordCertificateFeeForm> createState() =>
      _RecordCertificateFeeFormState();
}

class _RecordCertificateFeeFormState extends State<RecordCertificateFeeForm> {
  final _formKey = GlobalKey<FormState>();
  final _payerCtrl = TextEditingController();
  final _certForCtrl = TextEditingController();
  // Fee per certificate type, set by the admin (settings/certificate_fees).
  // null while loading.
  Map<String, double>? _fees;
  // Certificate fees are paid in cash at the parish office for now.
  static const _methods = ['cash'];
  String _method = 'cash';
  String _certificateType = _CertificateFeesPanel._certificateTypes.first;
  DateTime _selectedDate = DateTime.now();
  bool _anonymous = false;

  @override
  void initState() {
    super.initState();
    CertificateFeeRepository().getFees().then((fees) {
      if (mounted) setState(() => _fees = fees);
    });
  }

  @override
  void dispose() {
    _payerCtrl.dispose();
    _certForCtrl.dispose();
    super.dispose();
  }

  /// The admin-set fee for the selected type, or null if none is set.
  double? get _selectedFee {
    final fee = _fees?[_certificateType];
    return (fee != null && fee > 0) ? fee : null;
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _selectedDate,
      firstDate: DateTime(2020),
      lastDate: DateTime.now(),
    );
    if (picked != null) {
      setState(() => _selectedDate = picked);
    }
  }

  void _submit() {
    final fee = _selectedFee;
    if (fee == null || !_formKey.currentState!.validate()) return;
    final name = _payerCtrl.text.trim();
    final certFor = _certForCtrl.text.trim();
    Navigator.pop(context, {
      'payerName': name.isEmpty ? null : name,
      'certificateForName': certFor.isEmpty ? null : certFor,
      'amount': fee,
      'method': _method,
      'certificateType': _certificateType,
      'anonymous': _anonymous || name.isEmpty,
      'date': _selectedDate,
    });
  }

  @override
  Widget build(BuildContext context) {
    final accent = FinanceModuleStyle.of(
      FinanceModuleKind.certificateFees,
    ).accent;

    return Form(
      key: _formKey,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          DropdownButtonFormField<String>(
            value: _certificateType,
            isExpanded: true,
            decoration: const InputDecoration(
              labelText: 'Certificate type *',
              prefixIcon: Icon(Icons.verified_outlined),
              border: OutlineInputBorder(),
            ),
            items: _CertificateFeesPanel._certificateTypes
                .map(
                  (t) => DropdownMenuItem(
                    value: t,
                    child: Text(
                      CertificateFeeRepository.getDisplayName(t),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                )
                .toList(),
            onChanged: (v) =>
                setState(() => _certificateType = v ?? _certificateType),
          ),
          const SizedBox(height: 14),
          InkWell(
            onTap: _pickDate,
            borderRadius: BorderRadius.circular(12),
            child: InputDecorator(
              decoration: const InputDecoration(
                labelText: 'Payment date',
                prefixIcon: Icon(Icons.calendar_today_rounded),
                border: OutlineInputBorder(),
              ),
              child: Text(DateFormat('MMMM d, yyyy').format(_selectedDate)),
            ),
          ),
          const SizedBox(height: 14),
          TextFormField(
            controller: _payerCtrl,
            decoration: const InputDecoration(
              labelText: 'Payer name',
              prefixIcon: Icon(Icons.person_outline_rounded),
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 14),
          TextFormField(
            controller: _certForCtrl,
            decoration: const InputDecoration(
              labelText: 'Certificate For',
              hintText: 'Person named on the certificate',
              prefixIcon: Icon(Icons.badge_outlined),
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 14),
          // Read-only: the amount is the fee the admin set for this type.
          InputDecorator(
            decoration: InputDecoration(
              labelText: 'Fee amount',
              prefixIcon: const Icon(Icons.payments_rounded),
              border: const OutlineInputBorder(),
              helperText: _fees != null && _selectedFee != null
                  ? 'Set by the admin for this certificate type'
                  : null,
              errorText: _fees != null && _selectedFee == null
                  ? 'No fee set for this certificate. Ask the admin to set it '
                        'in Certificate Fees > Set fees.'
                  : null,
              errorMaxLines: 2,
            ),
            child: _fees == null
                ? const Text('Loading fee...')
                : Text(
                    _selectedFee == null
                        ? 'Not set'
                        : ReportPdfService.peso(_selectedFee!),
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
          ),
          const SizedBox(height: 14),
          DropdownButtonFormField<String>(
            value: _method,
            decoration: const InputDecoration(
              labelText: 'Payment method',
              prefixIcon: Icon(Icons.account_balance_wallet_outlined),
              border: OutlineInputBorder(),
            ),
            items: _methods
                .map(
                  (m) => DropdownMenuItem(
                    value: m,
                    child: Text(formatPaymentMethod(m)),
                  ),
                )
                .toList(),
            onChanged: (v) => setState(() => _method = v ?? 'cash'),
          ),
          CheckboxListTile(
            value: _anonymous,
            onChanged: (v) => setState(() => _anonymous = v ?? false),
            title: const Text('Anonymous payer'),
            controlAffinity: ListTileControlAffinity.leading,
            contentPadding: EdgeInsets.zero,
          ),
          const SizedBox(height: 8),
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              onPressed: _selectedFee == null ? null : _submit,
              style: FilledButton.styleFrom(
                backgroundColor: accent,
                padding: const EdgeInsets.symmetric(vertical: 14),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              child: const Text('Save certificate fee'),
            ),
          ),
        ],
      ),
    );
  }
}

/// Admin form for the fee charged per certificate type. Saved to
/// settings/certificate_fees, which the record form reads so admin and
/// finance no longer type the amount when recording a payment.
class CertificateFeeSettingsForm extends StatefulWidget {
  const CertificateFeeSettingsForm({super.key});
  @override
  State<CertificateFeeSettingsForm> createState() =>
      _CertificateFeeSettingsFormState();
}

class _CertificateFeeSettingsFormState
    extends State<CertificateFeeSettingsForm> {
  final _formKey = GlobalKey<FormState>();
  final _ctrls = {
    for (final t in _CertificateFeesPanel._certificateTypes)
      t: TextEditingController(),
  };
  bool _loading = true;
  bool _saving = false;
  List<FeeChangeEntry> _history = const [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final repo = CertificateFeeRepository();
    final fees = await repo.getFees();
    List<FeeChangeEntry> history = const [];
    try {
      history = await repo.getHistory();
    } catch (_) {}
    if (!mounted) return;
    setState(() {
      for (final e in _ctrls.entries) {
        final fee = fees[e.key];
        if (fee != null) e.value.text = fee.toStringAsFixed(2);
      }
      _history = history;
      _loading = false;
    });
  }

  @override
  void dispose() {
    for (final c in _ctrls.values) {
      c.dispose();
    }
    super.dispose();
  }

  String? _validate(String? v) {
    final text = (v ?? '').trim();
    if (text.isEmpty) return 'Enter a fee';
    final fee = double.tryParse(text);
    if (fee == null || fee <= 0) return 'Enter an amount above 0';
    return null;
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _saving = true);
    try {
      final changed = await CertificateFeeRepository().updateFees({
        for (final e in _ctrls.entries)
          e.key: double.parse(e.value.text.trim()),
      });
      if (mounted) Navigator.pop(context, changed);
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Could not save fees: $e')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final accent = FinanceModuleStyle.of(
      FinanceModuleKind.certificateFees,
    ).accent;
    if (_loading) {
      return const Padding(
        padding: EdgeInsets.all(24),
        child: Center(child: CircularProgressIndicator()),
      );
    }
    return Form(
      key: _formKey,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            'These amounts are used automatically when admin or finance '
            'records a certificate fee.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: 14),
          for (final t in _CertificateFeesPanel._certificateTypes) ...[
            TextFormField(
              controller: _ctrls[t],
              decoration: InputDecoration(
                labelText: CertificateFeeRepository.getDisplayName(t),
                prefixText: '₱ ',
                prefixIcon: Icon(CertificateFeeRepository.getIcon(t)),
                border: const OutlineInputBorder(),
              ),
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              validator: _validate,
            ),
            const SizedBox(height: 12),
          ],
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              onPressed: _saving ? null : _save,
              style: FilledButton.styleFrom(
                backgroundColor: accent,
                padding: const EdgeInsets.symmetric(vertical: 14),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              child: Text(_saving ? 'Saving...' : 'Save fees'),
            ),
          ),
          const SizedBox(height: 20),
          _FeeHistoryList(history: _history),
        ],
      ),
    );
  }
}

/// Past fee changes, newest first, so the parish can tell what a
/// certificate cost on any given day.
class _FeeHistoryList extends StatelessWidget {
  const _FeeHistoryList({required this.history});

  final List<FeeChangeEntry> history;

  static String _typeLabel(String key) => key == 'Death' ? 'Funeral' : key;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Icon(Icons.history_rounded, size: 18, color: cs.onSurfaceVariant),
            const SizedBox(width: 6),
            Text(
              'Fee history',
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        if (history.isEmpty)
          Text(
            'No fee changes recorded yet. Changes saved from now on will '
            'appear here.',
            style: theme.textTheme.bodySmall?.copyWith(
              color: cs.onSurfaceVariant,
            ),
          )
        else
          for (final entry in history)
            Container(
              margin: const EdgeInsets.only(bottom: 8),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: cs.outline.withValues(alpha: 0.2)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${DateFormat('MMM d, yyyy  h:mm a').format(entry.changedAt)}'
                    '  ·  ${entry.changedBy}',
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: cs.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 6),
                  for (final c in entry.changes.entries)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text(
                        c.value.from == null
                            ? '${_typeLabel(c.key)}: set to '
                                  '${ReportPdfService.peso(c.value.to)}'
                            : '${_typeLabel(c.key)}: '
                                  '${ReportPdfService.peso(c.value.from!)} → '
                                  '${ReportPdfService.peso(c.value.to)}',
                        style: theme.textTheme.bodyMedium,
                      ),
                    ),
                ],
              ),
            ),
      ],
    );
  }
}
