import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:parishrecord/providers/chapel_dashboard_provider.dart';

void main() {
  final now = DateTime(2026, 12, 7);
  Timestamp ts(DateTime d) => Timestamp.fromDate(d);

  test('ChapelStats counts statuses, people, requests and my decisions', () {
    final data = ChapelDashboardData(
      barangays: const ['Poblacion'],
      households: [
        {'id': 'h1', 'familyName': 'Cruz', 'registeredAt': ts(DateTime(2026, 12, 1)), 'verified_by': 'me', 'verified_at': ts(DateTime(2026, 12, 2))},
        {'id': 'h2', 'familyName': 'Reyes', 'verification_status': 'pending', 'registeredAt': ts(DateTime(2026, 11, 5))},
        {'id': 'h3', 'verification_status': 'returned', 'verified_by': 'me', 'verified_at': ts(DateTime(2026, 10, 1))},
        {'id': 'h4', 'isArchived': true},
      ],
      members: [
        {'id': 'm1', 'gender': 'Female', 'birthDate': ts(DateTime(2020, 1, 1)), 'dateAdded': ts(DateTime(2026, 12, 3))},
        {'id': 'm2', 'gender': 'Male', 'birthDate': ts(DateTime(1950, 1, 1))},
        {'id': 'm3', 'verification_status': 'pending'},
      ],
      requests: [
        {'id': 'r1', 'request_type': 'baptism', 'status': 'pending', 'chapel_status': 'pending', 'requested_at': ts(DateTime(2026, 12, 4))},
        {'id': 'r2', 'request_type': 'baptism', 'status': 'completed', 'chapel_status': 'verified', 'chapel_verified_by': 'me', 'chapel_verified_at': ts(DateTime(2026, 12, 5))},
        {'id': 'r3', 'request_type': 'marriage', 'status': 'pending', 'chapel_status': 'returned'},
        {'id': 'r4', 'request_type': 'marriage', 'status': 'cancelled', 'chapel_status': 'pending'},
      ],
    );
    final s = ChapelStats.from(data, uid: 'me', now: now);

    expect([s.householdsVerified, s.householdsPending, s.householdsReturned], [1, 1, 1]);
    expect([s.membersVerified, s.membersPending], [2, 1]);
    expect([s.male, s.female], [1, 1]);
    expect(s.ageGroups['Children (0-12)'], 1);
    expect(s.ageGroups['Seniors (60+)'], 1);
    expect(s.requestsPending, 1);
    expect(s.requestsSentToOffice, 1);
    expect(s.requestsCompleted, 1);
    expect(s.requestsReturned, 1);
    expect(s.requestsByType, {'baptism': 2, 'marriage': 1});
    expect(s.waitingForYou, 3);
    expect(s.myDecisions, 3);
    expect(s.myDecisionsThisMonth, 2);
    expect(s.monthly.length, 6);
    expect(s.monthly.last.month, DateTime(2026, 12));
    expect([s.monthly.last.households, s.monthly.last.members, s.monthly.last.requests], [1, 1, 1]);
    expect(s.recent.first.title, 'Baptism certificate request');
  });
}
