import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../../app/app_colors.dart';
import '../../../providers/auth_provider.dart';
import '../../../providers/chapel_dashboard_provider.dart';
import '../../../providers/user_providers.dart' show currentUidProvider;
import '../../../utils/verification.dart';
import '../../../utils/when_label.dart';
import '../../../widgets/page_header.dart';

const _verifiedColor = Color(0xFF16A34A);
const _pendingColor = Color(0xFFF59E0B);
const _returnedColor = Color(0xFFDC2626);
const _membersColor = Color(0xFF8B5CF6);

/// Chapel President home: what is waiting, and how the barangay looks.
class ChapelDashboardPage extends ConsumerWidget {
  const ChapelDashboardPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(chapelDashboardProvider);
    final uid = ref.watch(currentUidProvider) ?? '';
    final name = (ref.watch(authProvider).user?.displayName ?? '').trim();

    return async.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, _) => Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text('Could not load the dashboard: $e'),
        ),
      ),
      data: (data) {
        final barangay = data.barangays.join(', ');
        final header = PageHeader(
          icon: Icons.church_outlined,
          title: name.isEmpty ? 'Dashboard' : 'Welcome, $name',
          subtitle: barangay.isEmpty
              ? 'Chapel President'
              : 'Chapel President of Barangay $barangay',
        );
        if (data.barangays.isEmpty) {
          return ListView(
            children: [
              header,
              const SizedBox(height: 24),
              const _EmptyNote(
                icon: Icons.location_off_outlined,
                text:
                    'No barangay is assigned to you yet. Ask the parish '
                    'office to assign your barangay.',
              ),
            ],
          );
        }
        final s = ChapelStats.from(data, uid: uid);
        return LayoutBuilder(
          builder: (context, c) {
            final wide = c.maxWidth >= 900;
            Widget pair(Widget a, Widget b) => wide
                ? IntrinsicHeight(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Expanded(child: a),
                        const SizedBox(width: 16),
                        Expanded(child: b),
                      ],
                    ),
                  )
                : Column(children: [a, const SizedBox(height: 16), b]);

            return ListView(
              padding: const EdgeInsets.only(bottom: 24),
              children: [
                header,
                const SizedBox(height: 16),
                _AttentionBanner(stats: s),
                const SizedBox(height: 16),
                _KpiGrid(stats: s, columns: c.maxWidth >= 900 ? 4 : 2),
                const SizedBox(height: 16),
                pair(
                  _HouseholdStatusCard(stats: s),
                  _MonthlyCard(stats: s),
                ),
                const SizedBox(height: 16),
                pair(_PeopleCard(stats: s), _RequestsCard(stats: s)),
                const SizedBox(height: 16),
                pair(_RecentCard(stats: s), _MyWorkCard(stats: s)),
              ],
            );
          },
        );
      },
    );
  }
}

// ---------------------------------------------------------------------------
// Attention banner

class _AttentionBanner extends StatelessWidget {
  const _AttentionBanner({required this.stats});
  final ChapelStats stats;

  @override
  Widget build(BuildContext context) {
    final n = stats.waitingForYou;
    final clear = n == 0;
    final color = clear ? _verifiedColor : _pendingColor;
    final parts = [
      if (stats.householdsPending > 0)
        _plural(stats.householdsPending, 'household'),
      if (stats.membersPending > 0) _plural(stats.membersPending, 'member'),
      if (stats.requestsPending > 0)
        _plural(stats.requestsPending, 'certificate request'),
    ];
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Row(
        children: [
          CircleAvatar(
            backgroundColor: color.withValues(alpha: 0.15),
            child: Icon(
              clear ? Icons.check_circle_outline : Icons.pending_actions,
              color: color,
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  clear
                      ? 'You are all caught up'
                      : '${_plural(n, 'item')} waiting for your verification',
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 15,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  clear
                      ? 'New households, members and certificate requests '
                            'from your barangay will show up here.'
                      : parts.join(' · '),
                  style: const TextStyle(
                    fontSize: 13,
                    color: AppColors.slate600,
                  ),
                ),
              ],
            ),
          ),
          if (!clear) ...[
            const SizedBox(width: 12),
            FilledButton.icon(
              onPressed: () => context.go('/chapel/pending'),
              icon: const Icon(Icons.fact_check_outlined, size: 18),
              label: const Text('Review'),
            ),
          ],
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// KPI tiles

class _KpiGrid extends StatelessWidget {
  const _KpiGrid({required this.stats, required this.columns});
  final ChapelStats stats;
  final int columns;

  @override
  Widget build(BuildContext context) {
    final tiles = [
      _Kpi(
        icon: Icons.pending_actions,
        color: _pendingColor,
        label: 'Waiting for you',
        value: stats.waitingForYou,
        note: 'To verify or return',
        onTap: () => context.go('/chapel/pending'),
      ),
      _Kpi(
        icon: Icons.home_work_outlined,
        color: AppColors.primary,
        label: 'Households',
        value: stats.householdsVerified,
        note: 'Verified in your barangay',
      ),
      _Kpi(
        icon: Icons.groups_outlined,
        color: _membersColor,
        label: 'Parishioners',
        value: stats.membersVerified,
        note: 'Verified household members',
      ),
      _Kpi(
        icon: Icons.description_outlined,
        color: _verifiedColor,
        label: 'Requests sent',
        value: stats.requestsSentToOffice,
        note: '${stats.requestsCompleted} completed by the office',
      ),
    ];
    return LayoutBuilder(
      builder: (context, c) {
        const gap = 12.0;
        final w = (c.maxWidth - gap * (columns - 1)) / columns;
        return Wrap(
          spacing: gap,
          runSpacing: gap,
          children: [for (final t in tiles) SizedBox(width: w, child: t)],
        );
      },
    );
  }
}

class _Kpi extends StatelessWidget {
  const _Kpi({
    required this.icon,
    required this.color,
    required this.label,
    required this.value,
    required this.note,
    this.onTap,
  });

  final IconData icon;
  final Color color;
  final String label;
  final int value;
  final String note;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: color.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(icon, color: color, size: 20),
                  ),
                  const Spacer(),
                  if (onTap != null)
                    const Icon(
                      Icons.chevron_right,
                      color: AppColors.slate400,
                    ),
                ],
              ),
              const SizedBox(height: 12),
              Text(
                NumberFormat.decimalPattern().format(value),
                style: const TextStyle(
                  fontSize: 26,
                  fontWeight: FontWeight.w800,
                  color: AppColors.ink,
                ),
              ),
              Text(
                label,
                style: const TextStyle(
                  fontWeight: FontWeight.w600,
                  color: AppColors.slate800,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                note,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 12, color: AppColors.slate500),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Household verification donut

class _HouseholdStatusCard extends StatelessWidget {
  const _HouseholdStatusCard({required this.stats});
  final ChapelStats stats;

  @override
  Widget build(BuildContext context) {
    final slices = [
      ('Verified', stats.householdsVerified, _verifiedColor),
      ('Pending', stats.householdsPending, _pendingColor),
      ('Returned', stats.householdsReturned, _returnedColor),
    ];
    final total = stats.householdsTotal;
    return _Panel(
      title: 'Household verification',
      subtitle: '${_plural(total, 'household')} in your barangay',
      child: total == 0
          ? const _EmptyNote(
              icon: Icons.home_work_outlined,
              text: 'No households in your barangay yet.',
            )
          : Row(
              children: [
                SizedBox(
                  width: 150,
                  height: 150,
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      PieChart(
                        PieChartData(
                          sectionsSpace: 2,
                          centerSpaceRadius: 46,
                          sections: [
                            for (final (_, n, color) in slices)
                              if (n > 0)
                                PieChartSectionData(
                                  value: n.toDouble(),
                                  color: color,
                                  radius: 22,
                                  showTitle: false,
                                ),
                          ],
                        ),
                      ),
                      Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            '${(stats.householdsVerified * 100 / total).round()}%',
                            style: const TextStyle(
                              fontSize: 20,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          const Text(
                            'verified',
                            style: TextStyle(
                              fontSize: 11,
                              color: AppColors.slate500,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 20),
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (final (label, n, color) in slices)
                        _LegendRow(color: color, label: label, value: n),
                      const Divider(height: 20),
                      _LegendRow(
                        color: _membersColor,
                        label: 'Members waiting',
                        value: stats.membersPending,
                      ),
                    ],
                  ),
                ),
              ],
            ),
    );
  }
}

// ---------------------------------------------------------------------------
// New submissions per month

class _MonthlyCard extends StatelessWidget {
  const _MonthlyCard({required this.stats});
  final ChapelStats stats;

  @override
  Widget build(BuildContext context) {
    final months = stats.monthly;
    var maxY = 0;
    for (final m in months) {
      for (final v in [m.households, m.members, m.requests]) {
        if (v > maxY) maxY = v;
      }
    }
    final top = maxY < 4 ? 4.0 : (maxY * 1.2).ceilToDouble();
    final fmt = DateFormat('MMM');
    return _Panel(
      title: 'New submissions',
      subtitle: 'Last 6 months',
      child: Column(
        children: [
          SizedBox(
            height: 170,
            child: BarChart(
              BarChartData(
                maxY: top,
                alignment: BarChartAlignment.spaceAround,
                borderData: FlBorderData(show: false),
                gridData: FlGridData(
                  drawVerticalLine: false,
                  horizontalInterval: top / 4,
                  getDrawingHorizontalLine: (_) => const FlLine(
                    color: AppColors.slate200,
                    strokeWidth: 1,
                  ),
                ),
                titlesData: FlTitlesData(
                  topTitles: const AxisTitles(),
                  rightTitles: const AxisTitles(),
                  leftTitles: AxisTitles(
                    sideTitles: SideTitles(
                      showTitles: true,
                      reservedSize: 28,
                      interval: top / 4,
                      getTitlesWidget: (v, meta) => SideTitleWidget(
                        meta: meta,
                        child: Text(
                          v.round().toString(),
                          style: const TextStyle(
                            fontSize: 10,
                            color: AppColors.slate500,
                          ),
                        ),
                      ),
                    ),
                  ),
                  bottomTitles: AxisTitles(
                    sideTitles: SideTitles(
                      showTitles: true,
                      getTitlesWidget: (v, meta) {
                        final i = v.toInt();
                        if (i < 0 || i >= months.length) {
                          return const SizedBox.shrink();
                        }
                        return SideTitleWidget(
                          meta: meta,
                          child: Text(
                            fmt.format(months[i].month),
                            style: const TextStyle(fontSize: 11),
                          ),
                        );
                      },
                    ),
                  ),
                ),
                barTouchData: BarTouchData(
                  touchTooltipData: BarTouchTooltipData(
                    getTooltipItem: (group, _, rod, rodIndex) =>
                        BarTooltipItem(
                          '${const ['Households', 'Members', 'Requests'][rodIndex]}: '
                          '${rod.toY.round()}',
                          const TextStyle(color: Colors.white, fontSize: 12),
                        ),
                  ),
                ),
                barGroups: [
                  for (var i = 0; i < months.length; i++)
                    BarChartGroupData(
                      x: i,
                      barsSpace: 3,
                      barRods: [
                        _rod(months[i].households, AppColors.primary),
                        _rod(months[i].members, _membersColor),
                        _rod(months[i].requests, _verifiedColor),
                      ],
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 10),
          const Wrap(
            spacing: 16,
            runSpacing: 4,
            children: [
              _Dot(color: AppColors.primary, label: 'Households'),
              _Dot(color: _membersColor, label: 'Members'),
              _Dot(color: _verifiedColor, label: 'Requests'),
            ],
          ),
        ],
      ),
    );
  }

  BarChartRodData _rod(int v, Color color) => BarChartRodData(
    toY: v.toDouble(),
    color: color,
    width: 8,
    borderRadius: const BorderRadius.vertical(top: Radius.circular(3)),
  );
}

// ---------------------------------------------------------------------------
// Parishioners by age and gender

class _PeopleCard extends StatelessWidget {
  const _PeopleCard({required this.stats});
  final ChapelStats stats;

  @override
  Widget build(BuildContext context) {
    final total = stats.membersVerified;
    final groups = stats.ageGroups.entries
        .where((e) => e.key != 'Age not given' || e.value > 0)
        .toList();
    final known = stats.male + stats.female;
    return _Panel(
      title: 'Parishioners',
      subtitle: '${_plural(total, 'verified member')} by age group',
      child: total == 0
          ? const _EmptyNote(
              icon: Icons.groups_outlined,
              text: 'No verified members yet.',
            )
          : Column(
              children: [
                for (final e in groups)
                  _BarRow(
                    label: e.key,
                    value: e.value,
                    total: total,
                    color: _membersColor,
                  ),
                if (known > 0) ...[
                  const SizedBox(height: 12),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(6),
                    child: SizedBox(
                      height: 10,
                      child: Row(
                        children: [
                          if (stats.male > 0)
                            Expanded(
                              flex: stats.male,
                              child: Container(color: AppColors.primary),
                            ),
                          if (stats.female > 0)
                            Expanded(
                              flex: stats.female,
                              child: Container(color: const Color(0xFFEC4899)),
                            ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      _Dot(
                        color: AppColors.primary,
                        label: 'Male ${stats.male}',
                      ),
                      const Spacer(),
                      _Dot(
                        color: const Color(0xFFEC4899),
                        label: 'Female ${stats.female}',
                      ),
                    ],
                  ),
                ],
              ],
            ),
    );
  }
}

// ---------------------------------------------------------------------------
// Certificate requests

class _RequestsCard extends StatelessWidget {
  const _RequestsCard({required this.stats});
  final ChapelStats stats;

  @override
  Widget build(BuildContext context) {
    final byType = stats.requestsByType.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final total = byType.fold<int>(0, (sum, e) => sum + e.value);
    return _Panel(
      title: 'Certificate requests',
      subtitle: '${_plural(total, 'request')} from your barangay',
      child: total == 0
          ? const _EmptyNote(
              icon: Icons.description_outlined,
              text: 'No certificate requests yet.',
            )
          : Column(
              children: [
                Row(
                  children: [
                    _MiniStat(
                      label: 'Waiting',
                      value: stats.requestsPending,
                      color: _pendingColor,
                    ),
                    _MiniStat(
                      label: 'Sent',
                      value: stats.requestsSentToOffice,
                      color: _verifiedColor,
                    ),
                    _MiniStat(
                      label: 'Returned',
                      value: stats.requestsReturned,
                      color: _returnedColor,
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                for (final e in byType)
                  _BarRow(
                    label: ChapelStats.typeLabel(e.key),
                    value: e.value,
                    total: total,
                    color: _verifiedColor,
                  ),
              ],
            ),
    );
  }
}

// ---------------------------------------------------------------------------
// Recent activity

class _RecentCard extends StatelessWidget {
  const _RecentCard({required this.stats});
  final ChapelStats stats;

  @override
  Widget build(BuildContext context) {
    return _Panel(
      title: 'Recent activity',
      subtitle: 'Latest submissions from your barangay',
      child: stats.recent.isEmpty
          ? const _EmptyNote(
              icon: Icons.history,
              text: 'Nothing submitted yet.',
            )
          : Column(
              children: [
                for (final a in stats.recent)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Row(
                      children: [
                        CircleAvatar(
                          radius: 16,
                          backgroundColor: AppColors.tint,
                          child: Icon(
                            switch (a.kind) {
                              'household' => Icons.home_work_outlined,
                              'member' => Icons.person_add_alt_outlined,
                              _ => Icons.description_outlined,
                            },
                            size: 16,
                            color: AppColors.primary,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                a.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              Text(
                                whenLabel(a.at),
                                style: const TextStyle(
                                  fontSize: 12,
                                  color: AppColors.slate500,
                                ),
                              ),
                            ],
                          ),
                        ),
                        _StatusChip(a.status),
                      ],
                    ),
                  ),
              ],
            ),
    );
  }
}

// ---------------------------------------------------------------------------
// The Chapel President's own work

class _MyWorkCard extends StatelessWidget {
  const _MyWorkCard({required this.stats});
  final ChapelStats stats;

  @override
  Widget build(BuildContext context) {
    final verifiedShare = stats.householdsTotal == 0
        ? 0.0
        : stats.householdsVerified / stats.householdsTotal;
    return _Panel(
      title: 'Your work',
      subtitle: 'Verifications and returns you made',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              _MiniStat(
                label: 'This month',
                value: stats.myDecisionsThisMonth,
                color: AppColors.primary,
              ),
              _MiniStat(
                label: 'All time',
                value: stats.myDecisions,
                color: AppColors.primaryDark,
              ),
            ],
          ),
          const SizedBox(height: 16),
          const Text(
            'Households verified',
            style: TextStyle(fontSize: 13, color: AppColors.slate600),
          ),
          const SizedBox(height: 6),
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: LinearProgressIndicator(
              value: verifiedShare,
              minHeight: 10,
              backgroundColor: AppColors.slate200,
              color: _verifiedColor,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            '${stats.householdsVerified} of ${stats.householdsTotal}',
            style: const TextStyle(fontSize: 12, color: AppColors.slate500),
          ),
          const SizedBox(height: 16),
          OutlinedButton.icon(
            onPressed: () => context.go('/chapel/pending'),
            icon: const Icon(Icons.fact_check_outlined, size: 18),
            label: const Text('Open pending list'),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Small building blocks

class _Panel extends StatelessWidget {
  const _Panel({required this.title, this.subtitle, required this.child});
  final String title;
  final String? subtitle;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
            ),
            if (subtitle != null)
              Text(
                subtitle!,
                style: const TextStyle(fontSize: 12, color: AppColors.slate500),
              ),
            const SizedBox(height: 14),
            child,
          ],
        ),
      ),
    );
  }
}

class _LegendRow extends StatelessWidget {
  const _LegendRow({
    required this.color,
    required this.label,
    required this.value,
  });
  final Color color;
  final String label;
  final int value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          _Dot(color: color, label: label),
          const Spacer(),
          Text('$value', style: const TextStyle(fontWeight: FontWeight.w700)),
        ],
      ),
    );
  }
}

class _BarRow extends StatelessWidget {
  const _BarRow({
    required this.label,
    required this.value,
    required this.total,
    required this.color,
  });
  final String label;
  final int value;
  final int total;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(label, style: const TextStyle(fontSize: 13)),
              ),
              Text(
                '$value',
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
            ],
          ),
          const SizedBox(height: 4),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: total == 0 ? 0 : value / total,
              minHeight: 6,
              backgroundColor: AppColors.slate200,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}

class _MiniStat extends StatelessWidget {
  const _MiniStat({
    required this.label,
    required this.value,
    required this.color,
  });
  final String label;
  final int value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Container(
        margin: const EdgeInsets.only(right: 8),
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 12),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '$value',
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.w800,
                color: color,
              ),
            ),
            Text(
              label,
              style: const TextStyle(fontSize: 12, color: AppColors.slate600),
            ),
          ],
        ),
      ),
    );
  }
}

class _Dot extends StatelessWidget {
  const _Dot({required this.color, required this.label});
  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 10,
          height: 10,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 6),
        Text(label, style: const TextStyle(fontSize: 12)),
      ],
    );
  }
}

class _StatusChip extends StatelessWidget {
  const _StatusChip(this.status);
  final String status;

  @override
  Widget build(BuildContext context) {
    final (label, color) = switch (status) {
      VerificationStatus.pending => ('Pending', _pendingColor),
      VerificationStatus.returned => ('Returned', _returnedColor),
      _ => ('Verified', _verifiedColor),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w700,
          color: color,
        ),
      ),
    );
  }
}

class _EmptyNote extends StatelessWidget {
  const _EmptyNote({required this.icon, required this.text});
  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 16),
      child: Row(
        children: [
          Icon(icon, color: AppColors.slate400),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              text,
              style: const TextStyle(color: AppColors.slate500),
            ),
          ),
        ],
      ),
    );
  }
}

String _plural(int n, String word) => '$n $word${n == 1 ? '' : 's'}';
