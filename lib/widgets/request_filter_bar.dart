import 'package:flutter/material.dart';

import '../utils/request_filter.dart';
import 'app_search_bar.dart';
import 'record_date_range_filters.dart';

/// Search, status, certificate type and date range for the admin and staff
/// Requests pages.
class RequestFilterBar extends StatelessWidget {
  const RequestFilterBar({
    super.key,
    required this.filter,
    required this.onChanged,
    required this.searchController,
  });

  final RequestFilter filter;
  final ValueChanged<RequestFilter> onChanged;
  final TextEditingController searchController;

  static const _statuses = [
    ('all', 'All'),
    ('pending', 'Pending'),
    ('verified', 'Verified'),
    ('pending_payment', 'Pending for Payment'),
    ('paid', 'Payment Received'),
    ('printing', 'Printing'),
    ('ready', 'Ready for Release'),
    ('completed', 'Completed'),
    ('rejected', 'Rejected'),
  ];

  static const _types = [
    ('all', 'All types'),
    ('baptism', 'Baptism'),
    ('confirmation', 'Confirmation'),
    ('marriage', 'Marriage'),
    ('death', 'Death / Funeral'),
  ];

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final narrow = constraints.maxWidth < 720;
        if (narrow) return _buildNarrow();
        return Wrap(
          spacing: 12,
          runSpacing: 12,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            SizedBox(
              width: 340,
              child: AppSearchBar(
                controller: searchController,
                hintText: 'Search name, requester, or certificate type',
                // AppSearchBar's clear button already calls onChanged('').
                onChanged: (v) => onChanged(filter.copyWith(query: v)),
              ),
            ),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final s in _statuses)
                  AppFilterChip(
                    label: s.$2,
                    selected: filter.status == s.$1,
                    onTap: () => onChanged(filter.copyWith(status: s.$1)),
                  ),
              ],
            ),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final t in _types)
                  AppFilterChip(
                    label: t.$2,
                    selected: filter.type == t.$1,
                    onTap: () => onChanged(filter.copyWith(type: t.$1)),
                  ),
              ],
            ),
            RecordDateRangeFilters(
              from: filter.from,
              to: filter.to,
              onFromChanged: (d) => onChanged(
                d == null
                    ? filter.copyWith(clearFrom: true)
                    : filter.copyWith(from: d),
              ),
              onToChanged: (d) => onChanged(
                d == null
                    ? filter.copyWith(clearTo: true)
                    : filter.copyWith(to: d),
              ),
              onClear: () =>
                  onChanged(filter.copyWith(clearFrom: true, clearTo: true)),
            ),
            if (filter.isActive)
              TextButton.icon(
                onPressed: () {
                  searchController.clear();
                  onChanged(const RequestFilter());
                },
                icon: const Icon(Icons.filter_alt_off_outlined, size: 18),
                label: const Text('Clear filters'),
              ),
          ],
        );
      },
    );
  }

  Widget _buildNarrow() {
    Widget chipLine(List<Widget> chips) => SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (var i = 0; i < chips.length; i++) ...[
                if (i > 0) const SizedBox(width: 8),
                chips[i],
              ],
            ],
          ),
        );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AppSearchBar(
          controller: searchController,
          hintText: 'Search name, requester, or certificate type',
          onChanged: (v) => onChanged(filter.copyWith(query: v)),
        ),
        const SizedBox(height: 10),
        chipLine([
          for (final s in _statuses)
            AppFilterChip(
              label: s.$2,
              selected: filter.status == s.$1,
              onTap: () => onChanged(filter.copyWith(status: s.$1)),
            ),
        ]),
        const SizedBox(height: 8),
        chipLine([
          for (final t in _types)
            AppFilterChip(
              label: t.$2,
              selected: filter.type == t.$1,
              onTap: () => onChanged(filter.copyWith(type: t.$1)),
            ),
        ]),
        const SizedBox(height: 10),
        RecordDateRangeFilters(
          layout: RecordDateFilterLayout.row,
          from: filter.from,
          to: filter.to,
          onFromChanged: (d) => onChanged(
            d == null
                ? filter.copyWith(clearFrom: true)
                : filter.copyWith(from: d),
          ),
          onToChanged: (d) => onChanged(
            d == null ? filter.copyWith(clearTo: true) : filter.copyWith(to: d),
          ),
          onClear: () =>
              onChanged(filter.copyWith(clearFrom: true, clearTo: true)),
        ),
        if (filter.isActive)
          TextButton.icon(
            onPressed: () {
              searchController.clear();
              onChanged(const RequestFilter());
            },
            icon: const Icon(Icons.filter_alt_off_outlined, size: 18),
            label: const Text('Clear filters'),
          ),
      ],
    );
  }
}
