import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../models/household.dart';
import '../../../providers/household_provider.dart';
import '../../../providers/requests_provider.dart';
import '../../../services/requests_repository.dart';
import '../../../utils/when_label.dart';
import '../../../widgets/app_empty_state.dart';
import '../../../widgets/app_loading.dart';
import '../../../widgets/page_header.dart';

/// The Chapel President's queue: households and members parishioners added
/// in their barangay(s). Admin and staff only see them once verified here.
class ChapelPendingPage extends ConsumerWidget {
  const ChapelPendingPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final barangaysAsync = ref.watch(chapelBarangaysProvider);
    final barangays = barangaysAsync.value ?? const <String>[];

    if (barangaysAsync.isLoading && barangays.isEmpty) {
      return const Center(child: AppLoading(message: 'Loading...'));
    }
    if (barangays.isEmpty) {
      return const Center(
        child: AppEmptyState(
          icon: Icons.location_off_outlined,
          title: 'No barangay assigned',
          message:
              'Ask the parish administrator to assign your barangay. New '
              'households there will then show up here for verification.',
        ),
      );
    }

    final householdsAsync = ref.watch(chapelPendingHouseholdsProvider);
    final membersAsync = ref.watch(chapelPendingMembersProvider);
    final requestsAsync = ref.watch(chapelPendingRequestsProvider);
    final error =
        householdsAsync.error ?? membersAsync.error ?? requestsAsync.error;
    if (error != null) {
      return Center(
        child: AppEmptyState(
          icon: Icons.error_outline,
          title: 'Could not load the pending list',
          message: '$error',
        ),
      );
    }
    if (!householdsAsync.hasValue ||
        !membersAsync.hasValue ||
        !requestsAsync.hasValue) {
      return const Center(child: AppLoading(message: 'Loading pending list...'));
    }

    final households = [...householdsAsync.value!]
      ..sort((a, b) => a.registeredAt.compareTo(b.registeredAt));
    final members = membersAsync.value!;
    final pendingIds = {for (final h in households) h.id};
    final membersByHousehold = <String, List<HouseholdMember>>{};
    final loneMembers = <HouseholdMember>[];
    for (final m in members) {
      if (pendingIds.contains(m.householdId)) {
        membersByHousehold.putIfAbsent(m.householdId, () => []).add(m);
      } else {
        loneMembers.add(m);
      }
    }
    final requests = requestsAsync.value!;
    final total = households.length + loneMembers.length + requests.length;

    return ListView(
      padding: const EdgeInsets.only(bottom: 24),
      children: [
        PageHeader(
          icon: Icons.fact_check_outlined,
          title: 'Pending verification',
          subtitle:
              '${barangays.length == 1 ? 'Barangay' : 'Barangays'} '
              '${barangays.join(', ')} · '
              '${total == 0 ? 'nothing waiting' : '$total waiting'}',
        ),
        const SizedBox(height: 12),
        if (total == 0)
          const Padding(
            padding: EdgeInsets.only(top: 32),
            child: AppEmptyState(
              icon: Icons.task_alt,
              title: 'All caught up',
              message:
                  'New households, members and certificate requests from '
                  'your barangay will appear here.',
            ),
          ),
        if (requests.isNotEmpty) ...[
          _SectionLabel('Certificate requests (${requests.length})'),
          for (final r in requests)
            _PendingRequestCard(
              key: ValueKey(r['request_id']),
              request: r,
            ),
        ],
        if (households.isNotEmpty) ...[
          _SectionLabel('New households (${households.length})'),
          for (final h in households)
            _PendingHouseholdCard(
              household: h,
              members: membersByHousehold[h.id] ?? const [],
            ),
        ],
        if (loneMembers.isNotEmpty) ...[
          _SectionLabel(
            'New members in verified households (${loneMembers.length})',
          ),
          for (final m in loneMembers) _PendingMemberCard(member: m),
        ],
      ],
    );
  }
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 16, 4, 8),
      child: Text(
        text,
        style: Theme.of(
          context,
        ).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
      ),
    );
  }
}

class _PendingHouseholdCard extends ConsumerStatefulWidget {
  const _PendingHouseholdCard({required this.household, required this.members});

  final Household household;
  final List<HouseholdMember> members;

  @override
  ConsumerState<_PendingHouseholdCard> createState() =>
      _PendingHouseholdCardState();
}

class _PendingHouseholdCardState extends ConsumerState<_PendingHouseholdCard> {
  bool _busy = false;

  Future<void> _verify() async {
    final h = widget.household;
    final n = widget.members.length;
    final ok = await _confirm(
      context,
      title: 'Verify household?',
      message:
          'Verify "${h.familyName}"'
          '${n == 0 ? '' : ' and its $n member${n == 1 ? '' : 's'}'}? '
          'They will then appear in the parish office lists.',
      action: 'Verify',
    );
    if (!ok) return;
    await _run(
      () => ref
          .read(householdRepositoryProvider)
          .verifyHousehold(h, widget.members),
      done: '"${h.familyName}" verified.',
    );
  }

  Future<void> _return() async {
    final h = widget.household;
    final reason = await _askReason(context, what: '"${h.familyName}"');
    if (reason == null) return;
    await _run(
      () => ref.read(householdRepositoryProvider).returnHousehold(h, reason),
      done: '"${h.familyName}" returned to the parishioner.',
    );
  }

  Future<void> _run(Future<void> Function() action, {required String done}) async {
    setState(() => _busy = true);
    try {
      await action();
      if (mounted) _snack(context, done);
    } catch (e) {
      if (mounted) _snack(context, 'Failed: $e', error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final h = widget.household;
    final head = (h.metadata['headOfFamilyName'] ?? '').toString().trim();
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                CircleAvatar(
                  backgroundColor: cs.primaryContainer,
                  child: Icon(Icons.home_outlined, color: cs.primary),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        h.familyName.isEmpty ? 'Unnamed household' : h.familyName,
                        style: Theme.of(context).textTheme.titleMedium
                            ?.copyWith(fontWeight: FontWeight.w700),
                      ),
                      Text(
                        'Added ${whenLabel(h.registeredAt)}',
                        style: TextStyle(fontSize: 12, color: cs.outline),
                      ),
                    ],
                  ),
                ),
                _BarangayChip(h.barangay),
              ],
            ),
            const SizedBox(height: 12),
            if (head.isNotEmpty) _Detail(Icons.person_outline, 'Head: $head'),
            _Detail(
              Icons.place_outlined,
              [
                h.address,
                'Brgy. ${h.barangay}',
                h.city,
              ].where((e) => e.trim().isNotEmpty).join(', '),
            ),
            if (h.contactNumber.isNotEmpty)
              _Detail(Icons.phone_outlined, h.contactNumber),
            if (h.email.isNotEmpty) _Detail(Icons.email_outlined, h.email),
            const SizedBox(height: 8),
            Text(
              widget.members.isEmpty
                  ? 'No members added yet'
                  : 'Members (${widget.members.length})',
              style: TextStyle(fontWeight: FontWeight.w600, color: cs.onSurface),
            ),
            for (final m in widget.members) _MemberLine(member: m),
            const SizedBox(height: 12),
            _Actions(
              busy: _busy,
              verifyLabel: widget.members.isEmpty
                  ? 'Verify household'
                  : 'Verify household + ${widget.members.length}',
              onVerify: _verify,
              onReturn: _return,
            ),
          ],
        ),
      ),
    );
  }
}

class _PendingMemberCard extends ConsumerStatefulWidget {
  const _PendingMemberCard({required this.member});
  final HouseholdMember member;

  @override
  ConsumerState<_PendingMemberCard> createState() => _PendingMemberCardState();
}

class _PendingMemberCardState extends ConsumerState<_PendingMemberCard> {
  bool _busy = false;

  Future<void> _run(Future<void> Function() action, {required String done}) async {
    setState(() => _busy = true);
    try {
      await action();
      if (mounted) _snack(context, done);
    } catch (e) {
      if (mounted) _snack(context, 'Failed: $e', error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final m = widget.member;
    final householdAsync = ref.watch(householdProvider(m.householdId));
    final household = householdAsync.value;
    // Members of a household that is itself waiting or returned are reviewed
    // with that household instead.
    if (household != null && !household.isVerified) {
      return const SizedBox.shrink();
    }
    final family = household?.familyName ?? '';
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                CircleAvatar(
                  backgroundColor: cs.secondaryContainer,
                  child: Text(m.initials),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        m.fullName,
                        style: Theme.of(context).textTheme.titleMedium
                            ?.copyWith(fontWeight: FontWeight.w700),
                      ),
                      Text(
                        [
                          if (family.isNotEmpty) 'Joining the $family household',
                          if (m.dateAdded != null)
                            'added ${whenLabel(m.dateAdded!)}',
                        ].join(' · '),
                        style: TextStyle(fontSize: 12, color: cs.outline),
                      ),
                    ],
                  ),
                ),
                _BarangayChip(household?.barangay ?? ''),
              ],
            ),
            const SizedBox(height: 8),
            _MemberLine(member: m),
            const SizedBox(height: 12),
            _Actions(
              busy: _busy,
              verifyLabel: 'Verify member',
              onVerify: () async {
                final ok = await _confirm(
                  context,
                  title: 'Verify member?',
                  message:
                      'Verify ${m.fullName}? They will then appear in the '
                      'parish office lists.',
                  action: 'Verify',
                );
                if (!ok) return;
                await _run(
                  () => ref.read(householdRepositoryProvider).verifyMember(m),
                  done: '${m.fullName} verified.',
                );
              },
              onReturn: () async {
                final reason = await _askReason(context, what: m.fullName);
                if (reason == null) return;
                await _run(
                  () => ref
                      .read(householdRepositoryProvider)
                      .returnMember(m, reason),
                  done: '${m.fullName} returned to the parishioner.',
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _PendingRequestCard extends ConsumerStatefulWidget {
  const _PendingRequestCard({super.key, required this.request});
  final Map<String, dynamic> request;

  @override
  ConsumerState<_PendingRequestCard> createState() =>
      _PendingRequestCardState();
}

class _PendingRequestCardState extends ConsumerState<_PendingRequestCard> {
  bool _busy = false;

  Future<void> _run(Future<void> Function() action, {required String done}) async {
    setState(() => _busy = true);
    try {
      await action();
      if (mounted) _snack(context, done);
    } catch (e) {
      if (mounted) _snack(context, 'Failed: $e', error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final r = widget.request;
    final type = RequestsRepository.certificateTypeLabel(
      (r['request_type'] ?? '').toString(),
    );
    final person = RequestsRepository.personOnCertificate(r);
    final by = RequestsRepository.submittedByName(r);
    final at = r['requested_at'] ?? r['created_at'];
    final details = RequestsRepository.detailLines(r);
    final repo = ref.read(requestsRepositoryProvider);
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                CircleAvatar(
                  backgroundColor: cs.secondaryContainer,
                  child: Icon(Icons.description_outlined, color: cs.secondary),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '$type certificate',
                        style: Theme.of(context).textTheme.titleMedium
                            ?.copyWith(fontWeight: FontWeight.w700),
                      ),
                      if (at is Timestamp)
                        Text(
                          'Requested ${whenLabel(at.toDate())}',
                          style: TextStyle(fontSize: 12, color: cs.outline),
                        ),
                    ],
                  ),
                ),
                _BarangayChip((r['barangay'] ?? '').toString()),
              ],
            ),
            const SizedBox(height: 12),
            _Detail(Icons.badge_outlined, 'For: $person'),
            if (by.isNotEmpty && by != person)
              _Detail(Icons.person_outline, 'Requested by: $by'),
            for (final d in details)
              _Detail(Icons.notes_outlined, '${d.key}: ${d.value}'),
            const SizedBox(height: 4),
            Text(
              'Confirm this parishioner is from your barangay. The parish '
              'office checks the register after you verify.',
              style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
            ),
            const SizedBox(height: 12),
            _Actions(
              busy: _busy,
              verifyLabel: 'Verify request',
              onVerify: () async {
                final ok = await _confirm(
                  context,
                  title: 'Verify request?',
                  message:
                      'Send the $type certificate request for $person to the '
                      'parish office?',
                  action: 'Verify',
                );
                if (!ok) return;
                await _run(
                  () => repo.chapelVerify(r),
                  done: 'Request sent to the parish office.',
                );
              },
              onReturn: () async {
                final reason = await _askReason(
                  context,
                  what: 'the $type certificate request for $person',
                );
                if (reason == null) return;
                await _run(
                  () => repo.chapelReturn(r, reason),
                  done: 'Request returned to the parishioner.',
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _MemberLine extends StatelessWidget {
  const _MemberLine({required this.member});
  final HouseholdMember member;

  @override
  Widget build(BuildContext context) {
    final m = member;
    final parts = <String>[
      m.role,
      m.gender,
      if (m.birthDate != null)
        'born ${DateFormat('MMM d, yyyy').format(m.birthDate!)}'
            '${m.age == null ? '' : ' (${m.age})'}',
      m.civilStatus,
      if ((m.occupation ?? '').trim().isNotEmpty) m.occupation!.trim(),
    ].where((e) => e.trim().isNotEmpty).toList();
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Padding(
            padding: EdgeInsets.only(top: 2),
            child: Icon(Icons.person, size: 16),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: m.fullName,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  TextSpan(text: '  ${parts.join(' · ')}'),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Detail extends StatelessWidget {
  const _Detail(this.icon, this.text);
  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Row(
        children: [
          Icon(icon, size: 16, color: cs.onSurfaceVariant),
          const SizedBox(width: 8),
          Expanded(child: Text(text)),
        ],
      ),
    );
  }
}

class _BarangayChip extends StatelessWidget {
  const _BarangayChip(this.barangay);
  final String barangay;

  @override
  Widget build(BuildContext context) {
    if (barangay.trim().isEmpty) return const SizedBox.shrink();
    final cs = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: cs.tertiaryContainer,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        barangay,
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w600,
          color: cs.onTertiaryContainer,
        ),
      ),
    );
  }
}

class _Actions extends StatelessWidget {
  const _Actions({
    required this.busy,
    required this.verifyLabel,
    required this.onVerify,
    required this.onReturn,
  });

  final bool busy;
  final String verifyLabel;
  final VoidCallback onVerify;
  final VoidCallback onReturn;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      alignment: WrapAlignment.end,
      spacing: 8,
      runSpacing: 8,
      children: [
        OutlinedButton.icon(
          onPressed: busy ? null : onReturn,
          icon: const Icon(Icons.undo),
          label: const Text('Return'),
        ),
        FilledButton.icon(
          onPressed: busy ? null : onVerify,
          icon: busy
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.verified_outlined),
          label: Text(verifyLabel),
        ),
      ],
    );
  }
}

void _snack(BuildContext context, String text, {bool error = false}) {
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(
      content: Text(text),
      backgroundColor: error ? Theme.of(context).colorScheme.error : null,
    ),
  );
}

Future<bool> _confirm(
  BuildContext context, {
  required String title,
  required String message,
  required String action,
}) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(title),
      content: Text(message),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, true),
          child: Text(action),
        ),
      ],
    ),
  );
  return ok == true;
}

/// Asks why [what] is being returned; null when cancelled.
Future<String?> _askReason(BuildContext context, {required String what}) {
  final ctrl = TextEditingController();
  final formKey = GlobalKey<FormState>();
  return showDialog<String>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('Return to parishioner'),
      content: SizedBox(
        width: 420,
        child: Form(
          key: formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Tell the parishioner why you are returning $what.',
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: ctrl,
                autofocus: true,
                maxLines: 3,
                decoration: const InputDecoration(
                  labelText: 'Reason *',
                  hintText: 'e.g. Not a resident of this barangay',
                  border: OutlineInputBorder(),
                ),
                validator: (v) => (v ?? '').trim().isEmpty
                    ? 'Please give a reason'
                    : null,
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () {
            if (formKey.currentState!.validate()) {
              Navigator.pop(context, ctrl.text.trim());
            }
          },
          child: const Text('Return'),
        ),
      ],
    ),
  );
}
