/// Chapel President verification of parishioner-added households/members.
///
/// Records a parishioner adds start as [pending]; the Chapel President of the
/// household's barangay verifies or returns them. Admin and staff only see
/// [verified] records. Records saved before this existed have no status and
/// count as verified.
class VerificationStatus {
  static const pending = 'pending';
  static const verified = 'verified';
  static const returned = 'returned';

  /// Firestore field names.
  static const field = 'verification_status';
  static const noteField = 'verification_note';
  static const byField = 'verified_by';
  static const atField = 'verified_at';

  static String parse(dynamic raw) {
    final s = (raw ?? '').toString().trim().toLowerCase();
    if (s == pending || s == returned) return s;
    return verified;
  }

  static String label(String status) {
    switch (status) {
      case pending:
        return 'Pending verification';
      case returned:
        return 'Returned by Chapel President';
      default:
        return 'Verified';
    }
  }
}

/// Role id of the Chapel President account.
const String kChapelPresidentRole = 'chapel_president';
