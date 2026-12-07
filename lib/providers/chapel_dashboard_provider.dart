import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:rxdart/rxdart.dart';

import '../utils/verification.dart';
import 'household_provider.dart' show chapelBarangaysProvider;

/// Everything in the Chapel President's barangay, as raw rows (each row
/// carries its document id under `id`).
class ChapelDashboardData {
  const ChapelDashboardData({
    required this.barangays,
    this.households = const [],
    this.members = const [],
    this.requests = const [],
  });

  final List<String> barangays;
  final List<Map<String, dynamic>> households;
  final List<Map<String, dynamic>> members;
  final List<Map<String, dynamic>> requests;
}

/// Live households, members and certificate requests of the barangay the
/// signed-in Chapel President covers.
final chapelDashboardProvider = StreamProvider<ChapelDashboardData>((
  ref,
) async* {
  final barangays = await ref.watch(chapelBarangaysProvider.future);
  if (barangays.isEmpty) {
    yield const ChapelDashboardData(barangays: []);
    return;
  }
  final db = FirebaseFirestore.instance;

  // One equality query per barangay, so the security rules can prove the
  // Chapel President covers every row.
  Stream<List<Map<String, dynamic>>> watch(String collection) {
    return Rx.combineLatestList([
      for (final b in barangays)
        db.collection(collection).where('barangay', isEqualTo: b).snapshots(),
    ]).map(
      (snaps) => [
        for (final snap in snaps)
          for (final doc in snap.docs) {...doc.data(), 'id': doc.id},
      ],
    );
  }

  yield* Rx.combineLatest3(
    watch('households'),
    watch('household_members'),
    watch('requests'),
    (h, m, r) => ChapelDashboardData(
      barangays: barangays,
      households: h,
      members: m,
      requests: r,
    ),
  );
});

/// One line in the dashboard's recent activity list.
class ChapelActivity {
  const ChapelActivity({
    required this.kind,
    required this.title,
    required this.at,
    required this.status,
  });

  /// household, member or request.
  final String kind;
  final String title;
  final DateTime at;

  /// pending, verified or returned (the Chapel President's decision).
  final String status;
}

/// Figures shown on the Chapel President dashboard.
class ChapelStats {
  ChapelStats._();

  // Households
  int householdsVerified = 0;
  int householdsPending = 0;
  int householdsReturned = 0;

  // Members (parishioners)
  int membersVerified = 0;
  int membersPending = 0;
  int membersReturned = 0;
  int male = 0;
  int female = 0;

  /// Verified members by age group, in display order.
  final Map<String, int> ageGroups = {
    'Children (0-12)': 0,
    'Youth (13-24)': 0,
    'Adults (25-59)': 0,
    'Seniors (60+)': 0,
    'Age not given': 0,
  };

  // Certificate requests
  int requestsPending = 0;
  int requestsSentToOffice = 0;
  int requestsReturned = 0;
  int requestsCompleted = 0;

  /// Requests by certificate type (raw request_type, lower case).
  final Map<String, int> requestsByType = {};

  /// Decisions (verify or return) the signed-in Chapel President made.
  int myDecisions = 0;
  int myDecisionsThisMonth = 0;

  /// New submissions per month, oldest first (last 6 months).
  final List<({DateTime month, int households, int members, int requests})>
  monthly = [];

  final List<ChapelActivity> recent = [];

  int get waitingForYou =>
      householdsPending + membersPending + requestsPending;

  int get householdsTotal =>
      householdsVerified + householdsPending + householdsReturned;

  static DateTime? _date(Object? v) {
    if (v is Timestamp) return v.toDate();
    if (v is DateTime) return v;
    if (v is String) return DateTime.tryParse(v);
    return null;
  }

  static String _str(Object? v) => (v ?? '').toString().trim();

  factory ChapelStats.from(
    ChapelDashboardData data, {
    required String uid,
    DateTime? now,
  }) {
    final s = ChapelStats._();
    final today = now ?? DateTime.now();
    final monthStart = DateTime(today.year, today.month);
    final months = [
      for (var i = 5; i >= 0; i--) DateTime(today.year, today.month - i),
    ];
    final perMonth = {
      for (final m in months) m: [0, 0, 0],
    };
    void countMonth(DateTime? at, int slot) {
      if (at == null) return;
      final key = DateTime(at.year, at.month);
      final counts = perMonth[key];
      if (counts != null) counts[slot]++;
    }

    void countDecision(Object? by, Object? at) {
      if (uid.isEmpty || _str(by) != uid) return;
      s.myDecisions++;
      final when = _date(at);
      if (when != null && !when.isBefore(monthStart)) s.myDecisionsThisMonth++;
    }

    final householdNames = <String, String>{};
    for (final h in data.households) {
      if (h['isArchived'] == true) continue;
      final status = VerificationStatus.parse(h[VerificationStatus.field]);
      switch (status) {
        case VerificationStatus.pending:
          s.householdsPending++;
        case VerificationStatus.returned:
          s.householdsReturned++;
        default:
          s.householdsVerified++;
      }
      final name = _str(h['familyName']);
      householdNames[_str(h['id'])] = name;
      final at = _date(h['registeredAt']);
      countMonth(at, 0);
      countDecision(h[VerificationStatus.byField], h[VerificationStatus.atField]);
      if (at != null) {
        s.recent.add(
          ChapelActivity(
            kind: 'household',
            title: name.isEmpty ? 'Household' : '$name household',
            at: at,
            status: status,
          ),
        );
      }
    }

    for (final m in data.members) {
      if (m['isActive'] == false) continue;
      final status = VerificationStatus.parse(m[VerificationStatus.field]);
      switch (status) {
        case VerificationStatus.pending:
          s.membersPending++;
        case VerificationStatus.returned:
          s.membersReturned++;
        default:
          s.membersVerified++;
          final gender = _str(m['gender']).toLowerCase();
          if (gender == 'female') {
            s.female++;
          } else if (gender == 'male') {
            s.male++;
          }
          final birth = _date(m['birthDate']);
          s.ageGroups.update(_ageGroup(birth, today), (n) => n + 1);
      }
      final at = _date(m['dateAdded']);
      countMonth(at, 1);
      countDecision(m[VerificationStatus.byField], m[VerificationStatus.atField]);
      if (at != null) {
        var name = _str(m['fullName']);
        if (name.isEmpty) {
          name = '${_str(m['firstName'])} ${_str(m['lastName'])}'.trim();
        }
        s.recent.add(
          ChapelActivity(
            kind: 'member',
            title: name.isEmpty ? 'New member' : name,
            at: at,
            status: status,
          ),
        );
      }
    }

    for (final r in data.requests) {
      final officeStatus = _str(r['status']).toLowerCase();
      if (officeStatus == 'cancelled' || officeStatus == 'canceled') continue;
      final chapel = VerificationStatus.parse(r['chapel_status']);
      if (chapel == VerificationStatus.pending && officeStatus == 'pending') {
        s.requestsPending++;
      } else if (chapel == VerificationStatus.returned) {
        s.requestsReturned++;
      } else if (chapel == VerificationStatus.verified) {
        s.requestsSentToOffice++;
        if (officeStatus == 'completed' || officeStatus == 'released') {
          s.requestsCompleted++;
        }
      }
      final type = _str(r['request_type']).toLowerCase();
      s.requestsByType.update(
        type.isEmpty ? 'other' : type,
        (n) => n + 1,
        ifAbsent: () => 1,
      );
      final at = _date(r['requested_at'] ?? r['created_at']);
      countMonth(at, 2);
      countDecision(r['chapel_verified_by'], r['chapel_verified_at']);
      if (at != null) {
        final label = _typeLabel(type);
        s.recent.add(
          ChapelActivity(
            kind: 'request',
            title: '$label certificate request',
            at: at,
            status: chapel,
          ),
        );
      }
    }

    for (final m in months) {
      final c = perMonth[m]!;
      s.monthly.add((month: m, households: c[0], members: c[1], requests: c[2]));
    }
    s.recent.sort((a, b) => b.at.compareTo(a.at));
    if (s.recent.length > 8) s.recent.removeRange(8, s.recent.length);
    return s;
  }

  static String _ageGroup(DateTime? birth, DateTime today) {
    if (birth == null) return 'Age not given';
    var age = today.year - birth.year;
    if (today.month < birth.month ||
        (today.month == birth.month && today.day < birth.day)) {
      age--;
    }
    if (age < 0) return 'Age not given';
    if (age <= 12) return 'Children (0-12)';
    if (age <= 24) return 'Youth (13-24)';
    if (age <= 59) return 'Adults (25-59)';
    return 'Seniors (60+)';
  }

  static String _typeLabel(String type) {
    switch (type) {
      case 'baptism':
        return 'Baptism';
      case 'marriage':
        return 'Marriage';
      case 'confirmation':
        return 'Confirmation';
      case 'death':
      case 'funeral':
        return 'Death / Funeral';
      case '':
      case 'other':
        return 'Other';
      default:
        return type[0].toUpperCase() + type.substring(1);
    }
  }

  /// Display label for a request type key from [requestsByType].
  static String typeLabel(String type) => _typeLabel(type);
}
