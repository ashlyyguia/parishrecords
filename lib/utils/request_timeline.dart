import 'package:cloud_firestore/cloud_firestore.dart';

import 'request_workflow.dart';

enum TimelineState { done, current, stopped }

class TimelineEntry {
  const TimelineEntry({
    required this.key,
    required this.label,
    this.at,
    this.note,
    this.state = TimelineState.done,
  });

  final String key;
  final String label;

  /// When the step happened, or null when it was not recorded (requests
  /// from before the step saved its date).
  final DateTime? at;
  final String? note;
  final TimelineState state;
}

class RequestTimeline {
  const RequestTimeline({required this.entries, this.nextStep});

  /// Newest step first; the first entry is where the request is now.
  final List<TimelineEntry> entries;

  /// What happens next, for an active request.
  final String? nextStep;

  /// Builds the timeline from the dates each step saves on the request.
  static RequestTimeline fromRequest(Map<String, dynamic> r) {
    final status = RequestStatus.normalize(r['status']);
    final stopped =
        status == RequestStatus.rejected || status == RequestStatus.cancelled;
    final rank = _rank[status] ?? 0;
    final steps = <TimelineEntry>[];

    void step(
      String key,
      String label,
      Object? at, {
      int? reachedAt,
      String? note,
    }) {
      final when = parseDate(at);
      final reached = !stopped && reachedAt != null && rank >= reachedAt;
      if (when == null && !reached) return;
      steps.add(TimelineEntry(key: key, label: label, at: when, note: note));
    }

    step('submitted', 'Request submitted', r['requested_at'] ?? r['created_at'],
        reachedAt: 0);

    final chapel = (r['chapel_status'] ?? '').toString().trim().toLowerCase();
    final chapelNote = _text(r['chapel_note']);
    if (chapel == 'verified') {
      step('chapel', 'Confirmed by your Chapel President',
          r['chapel_verified_at'], reachedAt: 0);
    } else if (chapel == 'returned') {
      steps.add(TimelineEntry(
        key: 'chapel_returned',
        label: 'Returned by your Chapel President',
        at: parseDate(r['chapel_verified_at']),
        note: chapelNote,
        state: TimelineState.stopped,
      ));
    }

    final verification = r['verification'];
    final v = verification is Map ? verification : const {};
    final verifiedBy = _text(v['verified_by_name']);
    step(
      'verified',
      'Verified against the parish register',
      v['verified_at'],
      reachedAt: 1,
      note: verifiedBy != null ? 'Verified by $verifiedBy' : null,
    );

    final fee = (r['fee_amount'] as num?)?.toDouble();
    final hasFee = (fee != null && fee > 0) ||
        status == RequestStatus.pendingPayment ||
        r['paid_at'] != null;
    final feeText = fee != null && fee > 0 ? _peso(fee) : null;
    step(
      'approved',
      hasFee ? 'Approved – pending for payment' : 'Approved',
      r['approved_at'],
      reachedAt: 2,
      note: hasFee && feeText != null
          ? 'Certificate fee: $feeText, payable at the parish office'
          : null,
    );
    if (hasFee) {
      step('paid', 'Payment received', r['paid_at'],
          reachedAt: 3, note: feeText != null ? '$feeText paid' : null);
    }
    step('printing', 'Certificate printing', r['printed_at'], reachedAt: 4);
    step('ready', 'Ready for release', r['ready_at'],
        reachedAt: 5, note: 'Pick it up at the parish office');
    step('completed', 'Released – request completed', r['released_at'],
        reachedAt: 6);

    if (status == RequestStatus.rejected) {
      steps.add(TimelineEntry(
        key: 'rejected',
        label: 'Request not approved',
        at: parseDate(r['rejected_at'] ?? r['processed_at']),
        note: _text(r['status_note']),
        state: TimelineState.stopped,
      ));
    } else if (status == RequestStatus.cancelled) {
      steps.add(TimelineEntry(
        key: 'cancelled',
        label: 'Cancelled by you',
        at: parseDate(r['cancelled_at']),
        state: TimelineState.stopped,
      ));
    }

    final entries = <TimelineEntry>[];
    for (var i = steps.length - 1; i >= 0; i--) {
      final e = steps[i];
      final isNewest = i == steps.length - 1;
      entries.add(TimelineEntry(
        key: e.key,
        label: e.label,
        at: e.at,
        note: e.note,
        state: e.state == TimelineState.stopped
            ? TimelineState.stopped
            : isNewest && status != RequestStatus.completed
            ? TimelineState.current
            : TimelineState.done,
      ));
    }

    return RequestTimeline(
      entries: entries,
      nextStep: stopped || chapel == 'returned'
          ? null
          : _nextStep(status, chapelPending: chapel == 'pending'),
    );
  }

  /// How far along the workflow each status is.
  static const _rank = {
    RequestStatus.pending: 0,
    RequestStatus.verified: 1,
    RequestStatus.pendingPayment: 2,
    RequestStatus.approved: 3,
    RequestStatus.paid: 3,
    RequestStatus.printing: 4,
    RequestStatus.ready: 5,
    RequestStatus.completed: 6,
  };

  static String? _nextStep(String status, {required bool chapelPending}) {
    switch (status) {
      case RequestStatus.pending:
        return chapelPending
            ? 'Confirmation by your Chapel President'
            : 'Verification against the parish register';
      case RequestStatus.verified:
        return 'Approval by the parish office';
      case RequestStatus.pendingPayment:
        return 'Payment at the parish office';
      case RequestStatus.paid:
      case RequestStatus.approved:
        return 'Certificate printing';
      case RequestStatus.printing:
        return 'Ready for release';
      case RequestStatus.ready:
        return 'Pick up your certificate at the parish office';
      default:
        return null;
    }
  }

  static DateTime? parseDate(Object? raw) {
    if (raw == null) return null;
    if (raw is Timestamp) return raw.toDate();
    if (raw is DateTime) return raw;
    if (raw is String && raw.trim().isNotEmpty) {
      return DateTime.tryParse(raw.trim())?.toLocal();
    }
    return null;
  }

  static String? _text(Object? raw) {
    final s = (raw ?? '').toString().trim();
    return s.isEmpty ? null : s;
  }

  static String _peso(double v) =>
      '₱${v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(2)}';
}
