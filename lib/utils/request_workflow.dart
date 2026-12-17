/// Certificate request workflow after approval:
///
///   verified → (approve) → pending_payment → (Finance: payment received)
///   → paid → (staff: print) → printing → ready → completed
///
/// Requests whose certificate type has no fee skip straight to `paid`.
class RequestStatus {
  RequestStatus._();

  static const pending = 'pending';
  static const verified = 'verified';

  /// Legacy: approved before the payment step existed. Treated like [paid].
  static const approved = 'approved';
  static const pendingPayment = 'pending_payment';
  static const paid = 'paid';
  static const printing = 'printing';
  static const ready = 'ready';
  static const completed = 'completed';
  static const rejected = 'rejected';
  static const cancelled = 'cancelled';

  static String normalize(Object? status) {
    final s = (status ?? '').toString().trim().toLowerCase();
    if (s.isEmpty) return pending;
    if (s == 'canceled') return cancelled;
    return s;
  }

  /// Approved, at any later step (payment, printing, release).
  static bool isApprovedOrLater(Object? status) => const {
    approved,
    pendingPayment,
    paid,
    printing,
    ready,
    completed,
  }.contains(normalize(status));

  /// Staff/admin may move a request from [from] to [to] (approval and
  /// rejection have their own checks; payment is Finance's step).
  static bool canStaffMove(String from, String to) {
    final f = normalize(from);
    switch (normalize(to)) {
      case printing:
        return f == paid || f == approved;
      case ready:
        return f == printing;
      case completed:
        return f == ready;
      default:
        return false;
    }
  }

  /// The next staff action for a request, or null when staff has nothing
  /// to do (waiting on payment, finished, etc.).
  static ({String status, String label})? nextStaffStep(Object? status) {
    switch (normalize(status)) {
      case paid:
      case approved:
        return (status: printing, label: 'Print certificate');
      case printing:
        return (status: ready, label: 'Mark ready for release');
      case ready:
        return (status: completed, label: 'Mark released');
      default:
        return null;
    }
  }
}

/// Payment state of a certificate fee (`donations` doc, campaign
/// `certificate`). Fees without the field (hand-entered or recorded before
/// the payment step existed) count as paid.
class FeePaymentStatus {
  FeePaymentStatus._();

  static const field = 'payment_status';
  static const pendingPayment = 'pending_payment';
  static const paid = 'paid';

  static bool isAwaitingPayment(Map<String, dynamic> fee) =>
      (fee[field] ?? '').toString().trim().toLowerCase() == pendingPayment;

  static String label(Map<String, dynamic> fee) =>
      isAwaitingPayment(fee) ? 'Pending for Payment' : 'Payment Received';
}
