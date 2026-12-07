// ignore_for_file: curly_braces_in_flow_control_structures

import 'dart:async';
import 'dart:convert';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import '../models/household.dart';
import '../utils/verification.dart';
import 'name_match.dart';
import 'notifications_repository.dart';

/// Result of server-side sacrament record auto-linking.
class SacramentAutoLinkResult {
  const SacramentAutoLinkResult({
    required this.linkedCount,
    this.linked = const {},
  });

  final int linkedCount;
  final Map<String, String> linked;
}

class _Candidate {
  final String fullName;
  final DateTime? dateOfBirth;

  const _Candidate({required this.fullName, required this.dateOfBirth});
}

class _Match {
  final String recordId;
  final int score;
  final String matchedName;

  const _Match({
    required this.recordId,
    required this.score,
    required this.matchedName,
  });

  Map<String, dynamic> toJson() {
    return {'recordId': recordId, 'score': score, 'matchedName': matchedName};
  }
}

/// Repository for Household and HouseholdMember CRUD operations
/// A parish register entry that may be this member's record, shown in the
/// "Find parish record" picker so the parishioner can choose it.
class SacramentRecordCandidate {
  const SacramentRecordCandidate({
    required this.type,
    required this.collection,
    required this.recordId,
    required this.name,
    required this.score,
    this.recordDate,
  });

  /// baptism / confirmation / marriage / death
  final String type;
  final String collection;
  final String recordId;
  final String name;
  final int score;
  final DateTime? recordDate;
}

class HouseholdRepository {
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;

  String _memberDisplayName(HouseholdMember member) {
    final full = member.fullName.trim();
    if (full.isNotEmpty) return full;
    return [
      member.firstName,
      member.middleName,
      member.lastName,
    ].where((p) => p.trim().isNotEmpty).join(' ').trim();
  }

  bool _sameYmd(DateTime a, DateTime b) {
    return a.year == b.year && a.month == b.month && a.day == b.day;
  }

  int _nameMatchScore(String memberName, String recordName) =>
      nameMatchScore(memberName, recordName);

  void _collectNamesFromMap(Map<String, dynamic> map, List<String> out) {
    final full = map['fullName']?.toString().trim();
    if (full != null && full.isNotEmpty) out.add(full);

    final name = map['name']?.toString().trim();
    if (name != null && name.isNotEmpty) out.add(name);

    final first = map['firstName']?.toString().trim() ?? '';
    final middle = map['middleName']?.toString().trim() ?? '';
    final last = map['lastName']?.toString().trim() ?? '';
    final combined = [
      first,
      middle,
      last,
    ].where((p) => p.isNotEmpty).join(' ').trim();
    if (combined.isNotEmpty) out.add(combined);

    for (final key in [
      'child',
      'confirmand',
      'groom',
      'bride',
      'deceased',
      'person',
    ]) {
      final nested = map[key];
      if (nested is Map<String, dynamic>) {
        _collectNamesFromMap(nested, out);
      } else if (nested is String && nested.trim().isNotEmpty) {
        out.add(nested.trim());
      }
    }
  }

  void _addCoupleNameParts(String text, List<String> names) {
    final t = text.trim();
    if (t.isEmpty) return;
    names.add(t);
    for (final sep in [' & ', ' and ', ' AND ']) {
      if (t.contains(sep)) {
        for (final part in t.split(sep)) {
          final p = part.trim();
          if (p.length >= 2) names.add(p);
        }
        break;
      }
    }
  }

  List<_Candidate> _candidatesFromRecordData(Map<String, dynamic> data) {
    final names = <String>[];
    final text = (data['text'] ?? data['name'] ?? '').toString().trim();
    if (text.isNotEmpty) _addCoupleNameParts(text, names);

    final notes = data['notes'];
    if (notes is String && notes.trim().isNotEmpty) {
      try {
        final decoded = json.decode(notes);
        if (decoded is Map<String, dynamic>) {
          _collectNamesFromMap(decoded, names);
        }
      } catch (_) {
        if (notes.trim().length >= 2) names.add(notes.trim());
      }
    } else if (notes is Map<String, dynamic>) {
      _collectNamesFromMap(notes, names);
    }

    DateTime? dob;
    if (notes is String && notes.trim().isNotEmpty) {
      try {
        final decoded = json.decode(notes);
        if (decoded is Map<String, dynamic>) {
          for (final key in ['child', 'confirmand', 'deceased', 'person']) {
            final nested = decoded[key];
            if (nested is Map<String, dynamic>) {
              dob ??= _tryParseIsoDate(nested['dateOfBirth']);
            }
          }
        }
      } catch (_) {}
    }

    final unique = <String>{};
    final candidates = <_Candidate>[];
    for (final n in names) {
      final t = n.trim();
      if (t.length < 2 || unique.contains(t)) continue;
      unique.add(t);
      candidates.add(_Candidate(fullName: t, dateOfBirth: dob));
    }
    if (candidates.isEmpty && text.isNotEmpty) {
      candidates.add(_Candidate(fullName: text, dateOfBirth: dob));
    }
    return candidates;
  }

  DateTime? _tryParseIsoDate(dynamic raw) {
    if (raw == null) return null;
    if (raw is DateTime) return raw;
    if (raw is Timestamp) return raw.toDate();
    if (raw is String) return DateTime.tryParse(raw);
    return null;
  }

  Future<void> _autoLinkSacramentRecordsForMember({
    required String memberId,
    required HouseholdMember member,
  }) async {
    const limit = 400;
    final memberName = _memberDisplayName(member);
    if (memberName.isEmpty) return;

    final memberDob = member.birthDate;

    _Match? scoreCandidates(
      Iterable<_Candidate> candidates,
      String recordId,
      _Match? currentBest,
    ) {
      _Match? best = currentBest;
      for (final c in candidates) {
        // Linking without a person choosing needs more than one shared word:
        // a lone first name ("john") matched strangers' records.
        if (!isConfidentAutoLinkMatch(memberName, c.fullName)) continue;
        final baseScore = _nameMatchScore(memberName, c.fullName);
        if (baseScore == 0) continue;

        var score = baseScore;
        final cDob = c.dateOfBirth;
        if (memberDob != null && cDob != null) {
          if (_sameYmd(memberDob, cDob)) {
            score += 15;
          } else {
            score -= 15;
          }
        }

        if (best == null || score > best.score) {
          best = _Match(
            recordId: recordId,
            score: score,
            matchedName: c.fullName,
          );
        }
      }
      return best;
    }

    Future<_Match?> findBestMatchForCollection(String collection) async {
      QuerySnapshot<Map<String, dynamic>> snap;
      try {
        try {
          snap = await _firestore
              .collection(collection)
              .orderBy('created_at', descending: true)
              .limit(limit)
              .get();
        } catch (_) {
          snap = await _firestore.collection(collection).limit(limit).get();
        }
      } catch (_) {
        return null;
      }

      _Match? best;
      for (final doc in snap.docs) {
        final candidates = _candidatesFromRecordData(doc.data());
        best = scoreCandidates(candidates, doc.id, best);
      }
      return best;
    }

    Future<_Match?> findBestInLegacyRecords(String type) async {
      QuerySnapshot<Map<String, dynamic>> snap;
      try {
        snap = await _firestore
            .collection('records')
            .where('type', isEqualTo: type)
            .limit(limit)
            .get();
      } catch (_) {
        try {
          snap = await _firestore.collection('records').limit(limit).get();
        } catch (_) {
          return null;
        }
      }

      _Match? best;
      for (final doc in snap.docs) {
        final data = doc.data();
        final docType = (data['type'] ?? '').toString().toLowerCase();
        if (docType.isNotEmpty && docType != type) continue;
        final candidates = _candidatesFromRecordData(data);
        best = scoreCandidates(candidates, doc.id, best);
      }
      return best;
    }

    Future<_Match?> bestForSacrament(
      String typedCollection,
      String legacyType,
    ) async {
      final results = await Future.wait([
        findBestMatchForCollection(typedCollection),
        findBestInLegacyRecords(legacyType),
      ]);
      final typed = results[0];
      final legacy = results[1];
      if (typed == null) return legacy;
      if (legacy == null) return typed;
      return typed.score >= legacy.score ? typed : legacy;
    }

    // All register lookups at once: run one after another they were nine
    // sequential round-trips, which made saving a member feel stuck.
    final matches = await Future.wait([
      bestForSacrament('baptism_records', 'baptism'),
      bestForSacrament('confirmation_records', 'confirmation'),
      bestForSacrament('marriage_records', 'marriage'),
      bestForSacrament('funeral_records', 'funeral'),
      findBestInLegacyRecords('death'),
    ]);
    final baptismMatch = matches[0];
    final confirmationMatch = matches[1];
    final marriageMatch = matches[2];
    final funeralTyped = matches[3];
    final funeralDeath = matches[4];
    _Match? funeralMatch = funeralTyped;
    if (funeralDeath != null) {
      if (funeralMatch == null || funeralDeath.score > funeralMatch.score) {
        funeralMatch = funeralDeath;
      }
    }

    final updates = <String, dynamic>{
      'updatedAt': FieldValue.serverTimestamp(),
    };

    const minScore = 58;
    if (baptismMatch != null && baptismMatch.score >= minScore) {
      updates['baptismRecordId'] = baptismMatch.recordId;
    }
    if (confirmationMatch != null && confirmationMatch.score >= minScore) {
      updates['confirmationRecordId'] = confirmationMatch.recordId;
    }
    if (marriageMatch != null && marriageMatch.score >= minScore) {
      updates['marriageRecordId'] = marriageMatch.recordId;
    }
    if (funeralMatch != null && funeralMatch.score >= minScore) {
      updates['deathRecordId'] = funeralMatch.recordId;
    }

    Future<Map<String, dynamic>?> summaryFor(
      String type,
      String collection,
      _Match? match,
    ) async {
      if (match == null || match.score < minScore) return null;
      var title = match.matchedName;
      String? dateIso;
      try {
        final rec = await _firestore
            .collection(collection)
            .doc(match.recordId)
            .get();
        final data = rec.data();
        if (data != null) {
          title = (data['text'] ?? data['name'] ?? title).toString();
          final raw = data['created_at'] ?? data['createdAt'];
          final dt = _tryParseIsoDate(raw);
          if (dt != null) dateIso = dt.toIso8601String();
        }
      } catch (_) {}
      return {
        'type': type,
        'recordId': match.recordId,
        'title': title,
        'date': dateIso,
        'memberName': memberName,
      };
    }

    final summaries = await Future.wait([
      summaryFor('baptism', 'baptism_records', baptismMatch),
      summaryFor('confirmation', 'confirmation_records', confirmationMatch),
      summaryFor('marriage', 'marriage_records', marriageMatch),
      summaryFor('death', 'funeral_records', funeralMatch),
    ]);
    updates['linkedSacraments'] = summaries
        .whereType<Map<String, dynamic>>()
        .toList();

    // Always store what we detected, even if not linked (for troubleshooting).
    final autoLinkMeta = <String, dynamic>{
      'ranAt': DateTime.now().toIso8601String(),
      'threshold': minScore,
      'baptism': baptismMatch?.toJson(),
      'confirmation': confirmationMatch?.toJson(),
      'marriage': marriageMatch?.toJson(),
      'funeral': funeralMatch?.toJson(),
    };
    updates['metadata'] = {
      ...member.metadata,
      'autoLinkedSacraments': autoLinkMeta,
    };

    await _firestore
        .collection('household_members')
        .doc(memberId)
        .update(updates);

    // Tell the parishioner about records that were not linked before.
    final newlyLinked = <String>[
      if (updates['baptismRecordId'] != null &&
          updates['baptismRecordId'] != member.baptismRecordId)
        'Baptism',
      if (updates['confirmationRecordId'] != null &&
          updates['confirmationRecordId'] != member.confirmationRecordId)
        'Confirmation',
      if (updates['marriageRecordId'] != null &&
          updates['marriageRecordId'] != member.marriageRecordId)
        'Marriage',
      if (updates['deathRecordId'] != null &&
          updates['deathRecordId'] != member.deathRecordId)
        'Funeral',
    ];
    if (newlyLinked.isNotEmpty) {
      await _notifyRecordsLinked(memberName, newlyLinked);
    }
  }

  /// Inbox notification for the signed-in parishioner that parish records
  /// were linked to a household member. Best-effort.
  Future<void> _notifyRecordsLinked(
    String memberName,
    List<String> sacraments,
  ) async {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null || uid.isEmpty) return;
    final what = sacraments.length == 1
        ? '${sacraments.first} record'
        : '${sacraments.sublist(0, sacraments.length - 1).join(', ')} and '
              '${sacraments.last} records';
    try {
      await NotificationsRepository().createSystemNotification(
        title: 'Parish record linked',
        body:
            'We found $what for $memberName in the parish register and linked '
            'them. You can view them in My Sacraments.',
        userId: uid,
        // Rules only allow self-addressed notifications of type "system";
        // the route sends a tap to the sacraments page.
        type: 'system',
        route: '/user/sacraments',
      );
    } catch (_) {}
  }

  // Members already re-checked this app session, so opening the page again
  // doesn't repeat the register lookups.
  static final Set<String> _relinkAttempted = {};

  /// Tries automatic linking again for the user's household members that
  /// still have no records, once per member per app session. Records the
  /// office adds after a member was saved get linked (and notified) this way
  /// without the parishioner doing anything. Returns how many were checked.
  Future<int> relinkUnlinkedMembersOnce() async {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null || uid.isEmpty) return 0;
    try {
      final userSnap = await _firestore.collection('users').doc(uid).get();
      final householdId =
          userSnap.data()?['linkedHouseholdId']?.toString() ?? '';
      if (householdId.isEmpty) return 0;
      final members = await listHouseholdMembers(householdId);
      final pending = members
          .where((m) => !memberHasLinks(m) && _relinkAttempted.add(m.id))
          .toList();
      await Future.wait(
        pending.map(
          (m) => _autoLinkSacramentRecordsForMember(
            memberId: m.id,
            member: m,
          ).catchError((_) {}),
        ),
      );
      return pending.length;
    } catch (_) {
      return 0;
    }
  }

  static const Map<String, String> _linkFieldByType = {
    'baptism': 'baptismRecordId',
    'confirmation': 'confirmationRecordId',
    'marriage': 'marriageRecordId',
    'death': 'deathRecordId',
  };

  /// True when the member has at least one register record attached.
  static bool memberHasLinks(HouseholdMember m) =>
      (m.baptismRecordId ?? '').isNotEmpty ||
      (m.confirmationRecordId ?? '').isNotEmpty ||
      (m.marriageRecordId ?? '').isNotEmpty ||
      (m.deathRecordId ?? '').isNotEmpty;

  /// Runs automatic matching only for a member with no links yet, so it never
  /// replaces a record the parishioner picked by hand. Best-effort.
  Future<void> autoLinkIfUnlinked(String memberId) async {
    try {
      final m = await getHouseholdMember(memberId);
      if (m == null || memberHasLinks(m)) return;
      await autoLinkSacramentRecords(memberId);
    } catch (_) {}
  }

  /// The closest register entries for [member], best first, up to [perType]
  /// per sacrament. Unlike automatic linking there is no score threshold
  /// beyond "shares at least one name"; the parishioner decides.
  Future<List<SacramentRecordCandidate>> findRecordCandidates(
    HouseholdMember member, {
    int perType = 4,
  }) async {
    final memberName = _memberDisplayName(member);
    if (memberName.isEmpty) return const [];
    final dob = member.birthDate;
    final out = <SacramentRecordCandidate>[];

    int scoreDoc(Map<String, dynamic> data) {
      var best = 0;
      for (final c in _candidatesFromRecordData(data)) {
        var s = _nameMatchScore(memberName, c.fullName);
        if (s == 0) continue;
        if (dob != null && c.dateOfBirth != null) {
          s += _sameYmd(dob, c.dateOfBirth!) ? 15 : -15;
        }
        if (s > best) best = s;
      }
      return best;
    }

    Future<void> scan(
      String type,
      String collection, {
      String? legacyType,
    }) async {
      final found = <SacramentRecordCandidate>[];
      Future<void> fromQuery(Query<Map<String, dynamic>> q, String coll) async {
        try {
          final snap = await q.limit(1000).get();
          for (final d in snap.docs) {
            final data = d.data();
            if (legacyType != null && coll == 'records') {
              final t = (data['type'] ?? '').toString().toLowerCase();
              if (t.isNotEmpty && t != legacyType) continue;
            }
            final score = scoreDoc(data);
            if (score <= 0) continue;
            found.add(
              SacramentRecordCandidate(
                type: type,
                collection: coll,
                recordId: d.id,
                name: (data['text'] ?? data['name'] ?? '').toString(),
                score: score,
                recordDate: _tryParseIsoDate(
                  data['created_at'] ?? data['createdAt'],
                ),
              ),
            );
          }
        } catch (_) {}
      }

      await fromQuery(_firestore.collection(collection), collection);
      if (legacyType != null) {
        await fromQuery(
          _firestore.collection('records').where('type', isEqualTo: legacyType),
          'records',
        );
      }
      found.sort((a, b) => b.score.compareTo(a.score));
      out.addAll(found.take(perType));
    }

    await scan('baptism', 'baptism_records', legacyType: 'baptism');
    await scan(
      'confirmation',
      'confirmation_records',
      legacyType: 'confirmation',
    );
    await scan('marriage', 'marriage_records', legacyType: 'marriage');
    await scan('death', 'funeral_records', legacyType: 'death');
    return out;
  }

  /// Attaches one chosen register record to the member (replacing any earlier
  /// record of the same sacrament) and keeps `linkedSacraments` in step, so
  /// the certificate request form lists it.
  Future<void> linkRecordCandidate({
    required String memberId,
    required SacramentRecordCandidate record,
  }) async {
    _requireUid();
    final field = _linkFieldByType[record.type];
    if (field == null)
      throw ArgumentError('Unknown sacrament type ${record.type}');
    final ref = _firestore.collection('household_members').doc(memberId);
    final snap = await ref.get();
    final data = snap.data() ?? const <String, dynamic>{};
    final memberName = (data['fullName'] ?? data['firstName'] ?? '').toString();
    final existing = (data['linkedSacraments'] is List)
        ? List<dynamic>.from(data['linkedSacraments'] as List)
        : <dynamic>[];
    existing.removeWhere((e) => e is Map && e['type'] == record.type);
    existing.add({
      'type': record.type,
      'recordId': record.recordId,
      'title': record.name,
      'date': record.recordDate?.toIso8601String(),
      'memberName': memberName,
      'linkedBy': 'parishioner',
    });
    await ref.update({
      field: record.recordId,
      'linkedSacraments': existing,
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }

  /// Removes the link for one sacrament type from the member.
  Future<void> unlinkSacramentRecord({
    required String memberId,
    required String type,
  }) async {
    _requireUid();
    final field = _linkFieldByType[type];
    if (field == null) return;
    final ref = _firestore.collection('household_members').doc(memberId);
    final snap = await ref.get();
    final data = snap.data() ?? const <String, dynamic>{};
    final existing = (data['linkedSacraments'] is List)
        ? List<dynamic>.from(data['linkedSacraments'] as List)
        : <dynamic>[];
    existing.removeWhere((e) => e is Map && e['type'] == type);
    await ref.update({
      field: null,
      'linkedSacraments': existing,
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }

  /// Links parish sacrament records to a member (client-side; no paid Cloud Functions).
  Future<SacramentAutoLinkResult> autoLinkSacramentRecords(
    String memberId,
  ) async {
    _requireUid();
    final member = await getHouseholdMember(memberId);
    if (member == null) {
      return const SacramentAutoLinkResult(linkedCount: 0);
    }
    try {
      await _autoLinkSacramentRecordsForMember(
        memberId: memberId,
        member: member,
      );
      final refreshed = await getHouseholdMember(memberId);
      if (refreshed == null) {
        return const SacramentAutoLinkResult(linkedCount: 0);
      }
      return SacramentAutoLinkResult(
        linkedCount: _countLinkedSacraments(refreshed),
        linked: _linkedSacramentMap(refreshed),
      );
    } catch (_) {
      return const SacramentAutoLinkResult(linkedCount: 0);
    }
  }

  static int _countLinkedSacraments(HouseholdMember m) {
    var n = 0;
    if (m.baptismRecordId != null && m.baptismRecordId!.isNotEmpty) n++;
    if (m.confirmationRecordId != null && m.confirmationRecordId!.isNotEmpty) {
      n++;
    }
    if (m.marriageRecordId != null && m.marriageRecordId!.isNotEmpty) n++;
    if (m.deathRecordId != null && m.deathRecordId!.isNotEmpty) n++;
    return n;
  }

  static Map<String, String> _linkedSacramentMap(HouseholdMember m) {
    final out = <String, String>{};
    if (m.baptismRecordId != null && m.baptismRecordId!.isNotEmpty) {
      out['baptism'] = m.baptismRecordId!;
    }
    if (m.confirmationRecordId != null && m.confirmationRecordId!.isNotEmpty) {
      out['confirmation'] = m.confirmationRecordId!;
    }
    if (m.marriageRecordId != null && m.marriageRecordId!.isNotEmpty) {
      out['marriage'] = m.marriageRecordId!;
    }
    if (m.deathRecordId != null && m.deathRecordId!.isNotEmpty) {
      out['death'] = m.deathRecordId!;
    }
    return out;
  }

  DateTime? _parseDate(dynamic raw) {
    if (raw == null) return null;
    if (raw is DateTime) return raw;
    if (raw is String) return DateTime.tryParse(raw);
    if (raw is Timestamp) return raw.toDate();
    return null;
  }

  Household _householdFromFirestore(DocumentSnapshot doc) {
    final data = doc.data() as Map<String, dynamic>? ?? {};
    return Household(
      id: doc.id,
      householdId: data['householdId'] as String? ?? doc.id,
      familyName: data['familyName'] as String? ?? '',
      headOfFamilyId: data['headOfFamilyId'] as String? ?? '',
      address: data['address'] as String? ?? '',
      barangay: data['barangay'] as String? ?? '',
      city: data['city'] as String? ?? '',
      province: data['province'] as String? ?? '',
      zipCode: data['zipCode'] as String? ?? '',
      contactNumber: data['contactNumber'] as String? ?? '',
      email: data['email'] as String? ?? '',
      registeredAt: _parseDate(data['registeredAt']) ?? DateTime.now(),
      updatedAt: _parseDate(data['updatedAt']),
      isArchived: data['isArchived'] == true,
      notes: data['notes'] as String?,
      metadata: (data['metadata'] as Map?)?.cast<String, dynamic>() ?? const {},
      verificationStatus: VerificationStatus.parse(
        data[VerificationStatus.field],
      ),
      verificationNote: data[VerificationStatus.noteField] as String?,
    );
  }

  HouseholdMember _memberFromFirestore(DocumentSnapshot doc) {
    final data = doc.data() as Map<String, dynamic>? ?? {};
    return HouseholdMember(
      id: doc.id,
      householdId: data['householdId'] as String? ?? '',
      firstName: data['firstName'] as String? ?? '',
      middleName: data['middleName'] as String? ?? '',
      lastName: data['lastName'] as String? ?? '',
      suffix: data['suffix'] as String?,
      fullName: data['fullName'] as String? ?? '',
      role: data['role'] as String? ?? 'Member',
      birthDate: _parseDate(data['birthDate']),
      birthPlace: data['birthPlace'] as String?,
      gender: data['gender'] as String? ?? 'Male',
      civilStatus: data['civilStatus'] as String? ?? 'Single',
      occupation: data['occupation'] as String?,
      contactNumber: data['contactNumber'] as String?,
      email: data['email'] as String?,
      dateAdded: _parseDate(data['dateAdded']) ?? DateTime.now(),
      updatedAt: _parseDate(data['updatedAt']),
      isActive: data['isActive'] == null ? true : data['isActive'] == true,
      baptismRecordId: data['baptismRecordId'] as String?,
      confirmationRecordId: data['confirmationRecordId'] as String?,
      marriageRecordId: data['marriageRecordId'] as String?,
      deathRecordId: data['deathRecordId'] as String?,
      metadata: (data['metadata'] as Map?)?.cast<String, dynamic>() ?? const {},
      verificationStatus: VerificationStatus.parse(
        data[VerificationStatus.field],
      ),
      verificationNote: data[VerificationStatus.noteField] as String?,
    );
  }

  String _requireUid() {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null || uid.isEmpty) throw Exception('Not authenticated');
    return uid;
  }

  /// Generate unique household ID (e.g., HH-2024-001)
  Future<String> generateHouseholdId() async {
    final now = DateTime.now();
    final year = now.year;
    final random = now.millisecondsSinceEpoch % 1000;
    return 'HH-$year-${random.toString().padLeft(3, '0')}';
  }

  // ==================== HOUSEHOLD OPERATIONS ====================

  /// Create a new household.
  ///
  /// A parishioner's household starts as pending until the Chapel President
  /// of its barangay verifies it; [officeEntry] (admin/staff) saves it as
  /// verified straight away.
  Future<Household> createHousehold(
    Household household, {
    bool officeEntry = false,
  }) async {
    final uid = _requireUid();
    final status = _initialStatus(
      officeEntry: officeEntry,
      barangay: household.barangay,
    );

    final householdId = await generateHouseholdId();
    final data = {
      'householdId': householdId,
      'familyName': household.familyName,
      'headOfFamilyId': household.headOfFamilyId,
      'address': household.address,
      'barangay': household.barangay,
      'city': household.city,
      'province': household.province,
      'zipCode': household.zipCode,
      'contactNumber': household.contactNumber,
      'email': household.email,
      'notes': household.notes,
      'metadata': household.metadata,
      'isArchived': false,
      'registeredAt': FieldValue.serverTimestamp(),
      'created_at': FieldValue.serverTimestamp(),
      'created_by': uid,
      'userId': uid,
      VerificationStatus.field: status,
    };

    final docRef = await _firestore.collection('households').add(data);
    if (status == VerificationStatus.pending) {
      await _notifyChapelOfHousehold(
        householdDocId: docRef.id,
        familyName: household.familyName,
        barangay: household.barangay,
      );
    }
    // Return household with ID without re-fetching to avoid permission issues
    return household.copyWith(
      id: docRef.id,
      householdId: householdId,
      registeredAt: DateTime.now(),
      verificationStatus: status,
    );
  }

  /// Update an existing household. A parishioner fixing a household the
  /// Chapel President returned sends it back for verification.
  Future<void> updateHousehold(
    Household household, {
    bool officeEntry = false,
  }) async {
    _requireUid();
    final resubmit =
        !officeEntry &&
        household.verificationStatus == VerificationStatus.returned;

    final data = {
      'familyName': household.familyName,
      'headOfFamilyId': household.headOfFamilyId,
      'address': household.address,
      'barangay': household.barangay,
      'city': household.city,
      'province': household.province,
      'zipCode': household.zipCode,
      'contactNumber': household.contactNumber,
      'email': household.email,
      'notes': household.notes,
      'metadata': household.metadata,
      'isArchived': household.isArchived,
      'updatedAt': FieldValue.serverTimestamp(),
      'updated_by': FirebaseAuth.instance.currentUser?.uid,
      if (resubmit) VerificationStatus.field: VerificationStatus.pending,
    };

    await _firestore.collection('households').doc(household.id).update(data);
    await _syncMemberBarangays(household.id, household.barangay);
    if (resubmit) {
      await _notifyChapelOfHousehold(
        householdDocId: household.id,
        familyName: household.familyName,
        barangay: household.barangay,
        resubmitted: true,
      );
    }
  }

  /// Get a single household by ID
  Future<Household?> getHousehold(String householdId) async {
    final doc = await _firestore
        .collection('households')
        .doc(householdId)
        .get();
    if (!doc.exists) return null;
    return _householdFromFirestore(doc);
  }

  /// List all households (optionally filtered)
  Future<List<Household>> listHouseholds({
    String? search,
    bool includeArchived = false,
  }) async {
    Query<Map<String, dynamic>> query = _firestore.collection('households');

    if (!includeArchived) {
      query = query.where('isArchived', isEqualTo: false);
    }

    final snap = await query.get();
    return snap.docs.map(_householdFromFirestore).toList();
  }

  /// Delete a household by ID
  Future<void> deleteHousehold(String householdId) async {
    _requireUid();
    await _firestore.collection('households').doc(householdId).delete();
  }

  /// Archive/Unarchive a household
  Future<void> setHouseholdArchiveStatus(
    String householdId,
    bool isArchived,
  ) async {
    _requireUid();
    await _firestore.collection('households').doc(householdId).update({
      'isArchived': isArchived,
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }

  // ==================== HOUSEHOLD MEMBER OPERATIONS ====================

  /// Add a member to a household. Like households, a parishioner's new
  /// member waits for the Chapel President; [officeEntry] skips that.
  Future<HouseholdMember> addHouseholdMember(
    HouseholdMember member, {
    bool officeEntry = false,
  }) async {
    final uid = _requireUid();
    final household = await _householdForMember(member.householdId);
    final barangay = household?.barangay ?? '';
    final status = _initialStatus(officeEntry: officeEntry, barangay: barangay);

    final data = {
      'householdId': member.householdId,
      'firstName': member.firstName,
      'middleName': member.middleName,
      'lastName': member.lastName,
      'suffix': member.suffix,
      'fullName': member.fullName.isNotEmpty
          ? member.fullName
          : '${member.firstName} ${member.lastName}',
      'role': member.role,
      'birthDate': member.birthDate != null
          ? Timestamp.fromDate(member.birthDate!)
          : null,
      'birthPlace': member.birthPlace,
      'gender': member.gender,
      'civilStatus': member.civilStatus,
      'occupation': member.occupation,
      'contactNumber': member.contactNumber,
      'email': member.email,
      'isActive': member.isActive,
      'baptismRecordId': member.baptismRecordId,
      'confirmationRecordId': member.confirmationRecordId,
      'marriageRecordId': member.marriageRecordId,
      'deathRecordId': member.deathRecordId,
      'metadata': member.metadata,
      'dateAdded': FieldValue.serverTimestamp(),
      'created_by': uid,
      'userId': uid,
      'barangay': barangay,
      VerificationStatus.field: status,
    };

    final docRef = await _firestore.collection('household_members').add(data);
    final created = member.copyWith(
      id: docRef.id,
      dateAdded: DateTime.now(),
      verificationStatus: status,
    );
    // A pending household is reviewed together with its members, so only a
    // member joining an already verified household needs its own alert.
    if (status == VerificationStatus.pending && household!.isVerified) {
      await _notifyChapelOfMember(
        memberId: docRef.id,
        memberName: data['fullName'] as String,
        familyName: household.familyName,
        barangay: barangay,
      );
    }

    // Best-effort auto-link. Uses the member we just wrote instead of
    // re-reading it (autoLinkSacramentRecords reads it twice more).
    try {
      await _autoLinkSacramentRecordsForMember(
        memberId: docRef.id,
        member: created,
      );
    } catch (_) {}

    final refreshed = await getHouseholdMember(docRef.id);
    return refreshed ?? created;
  }

  /// Update a household member. A returned member goes back to pending.
  Future<void> updateHouseholdMember(
    HouseholdMember member, {
    bool officeEntry = false,
  }) async {
    _requireUid();
    final resubmit =
        !officeEntry &&
        member.verificationStatus == VerificationStatus.returned;

    final data = {
      'firstName': member.firstName,
      'middleName': member.middleName,
      'lastName': member.lastName,
      'suffix': member.suffix,
      'fullName': member.fullName.isNotEmpty
          ? member.fullName
          : '${member.firstName} ${member.lastName}',
      'role': member.role,
      'birthDate': member.birthDate != null
          ? Timestamp.fromDate(member.birthDate!)
          : null,
      'birthPlace': member.birthPlace,
      'gender': member.gender,
      'civilStatus': member.civilStatus,
      'occupation': member.occupation,
      'contactNumber': member.contactNumber,
      'email': member.email,
      'isActive': member.isActive,
      'baptismRecordId': member.baptismRecordId,
      'confirmationRecordId': member.confirmationRecordId,
      'marriageRecordId': member.marriageRecordId,
      'deathRecordId': member.deathRecordId,
      'metadata': member.metadata,
      'updatedAt': FieldValue.serverTimestamp(),
      if (resubmit) VerificationStatus.field: VerificationStatus.pending,
    };

    await _firestore
        .collection('household_members')
        .doc(member.id)
        .update(data);

    if (resubmit) {
      final household = await _householdForMember(member.householdId);
      if (household != null && household.isVerified) {
        await _notifyChapelOfMember(
          memberId: member.id,
          memberName: data['fullName'] as String,
          familyName: household.familyName,
          barangay: household.barangay,
          resubmitted: true,
        );
      }
    }

    try {
      await autoLinkSacramentRecords(member.id);
    } catch (_) {}
  }

  /// Get a single household member by ID
  Future<HouseholdMember?> getHouseholdMember(String memberId) async {
    final doc = await _firestore
        .collection('household_members')
        .doc(memberId)
        .get();
    if (!doc.exists) return null;
    return _memberFromFirestore(doc);
  }

  /// List members of a specific household
  Future<List<HouseholdMember>> listHouseholdMembers(String householdId) async {
    final snap = await _firestore
        .collection('household_members')
        .where('householdId', isEqualTo: householdId)
        .where('isActive', isEqualTo: true)
        .get();
    return snap.docs.map(_memberFromFirestore).toList();
  }

  /// Attaches members this user added before they had a household.
  ///
  /// The profile page used to allow "Add member" before the household was
  /// created, which saved members with `householdId: ''` -- and the members
  /// list only shows a household's own members, so they never appeared.
  /// Returns how many members were moved into [householdId].
  Future<int> adoptOrphanMembers(String householdId) async {
    final uid = _requireUid();
    if (householdId.isEmpty) return 0;
    final snap = await _firestore
        .collection('household_members')
        .where('userId', isEqualTo: uid)
        .where('householdId', isEqualTo: '')
        .get();
    if (snap.docs.isEmpty) return 0;
    final household = await _householdForMember(householdId);
    final barangay = household?.barangay ?? '';
    final batch = _firestore.batch();
    for (final d in snap.docs) {
      batch.update(d.reference, {
        'householdId': householdId,
        'barangay': barangay,
        if (barangay.isNotEmpty)
          VerificationStatus.field: VerificationStatus.pending,
        'updatedAt': FieldValue.serverTimestamp(),
      });
    }
    await batch.commit();
    // These members never went through matching against a household, so give
    // them that chance now (only ones still unlinked).
    for (final d in snap.docs) {
      await autoLinkIfUnlinked(d.id);
    }
    return snap.docs.length;
  }

  /// Remove a household member (soft delete by setting inactive)
  Future<void> removeHouseholdMember(String memberId) async {
    _requireUid();
    await _firestore.collection('household_members').doc(memberId).update({
      'isActive': false,
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }

  /// Permanently delete a household member
  Future<void> permanentlyDeleteHouseholdMember(String memberId) async {
    _requireUid();
    await _firestore.collection('household_members').doc(memberId).delete();
  }

  // ==================== CHAPEL PRESIDENT VERIFICATION ====================

  String _initialStatus({required bool officeEntry, required String barangay}) {
    // Without a barangay there is no Chapel President to route it to.
    if (officeEntry || barangay.trim().isEmpty) {
      return VerificationStatus.verified;
    }
    return VerificationStatus.pending;
  }

  Future<Household?> _householdForMember(String householdId) async {
    if (householdId.isEmpty) return null;
    try {
      return await getHousehold(householdId);
    } catch (_) {
      return null;
    }
  }

  /// Keeps the `barangay` copied onto members in step with their household
  /// (the Chapel President's access to a member goes by that field).
  Future<void> _syncMemberBarangays(String householdId, String barangay) async {
    if (householdId.isEmpty) return;
    try {
      final uid = FirebaseAuth.instance.currentUser?.uid;
      final snap = await _firestore
          .collection('household_members')
          .where('householdId', isEqualTo: householdId)
          .get();
      final batch = _firestore.batch();
      var n = 0;
      for (final d in snap.docs) {
        final m = d.data();
        if ((m['barangay'] ?? '') == barangay) continue;
        // Parishioners may only touch members they added.
        if (m['created_by'] != uid && m['userId'] != uid) continue;
        batch.update(d.reference, {'barangay': barangay});
        n++;
      }
      if (n > 0) await batch.commit();
    } catch (_) {}
  }

  Future<void> _notifyChapelOfHousehold({
    required String householdDocId,
    required String familyName,
    required String barangay,
    bool resubmitted = false,
  }) async {
    final name = familyName.trim().isEmpty ? 'A household' : familyName.trim();
    try {
      await NotificationsRepository().notifyChapelPresidents(
        barangay: barangay,
        title: resubmitted
            ? 'Household sent again for verification'
            : 'New household to verify',
        body: resubmitted
            ? '$name (Barangay $barangay) was updated and is waiting for '
                  'your verification again.'
            : '$name was added in Barangay $barangay and is waiting for '
                  'your verification.',
        resourceType: 'household',
        resourceId: householdDocId,
      );
    } catch (_) {}
  }

  Future<void> _notifyChapelOfMember({
    required String memberId,
    required String memberName,
    required String familyName,
    required String barangay,
    bool resubmitted = false,
  }) async {
    final family = familyName.trim().isEmpty
        ? 'a household'
        : 'the ${familyName.trim()} household';
    try {
      await NotificationsRepository().notifyChapelPresidents(
        barangay: barangay,
        title: resubmitted
            ? 'Household member sent again for verification'
            : 'New household member to verify',
        body: resubmitted
            ? '$memberName ($family, Barangay $barangay) was updated and is '
                  'waiting for your verification again.'
            : '$memberName was added to $family in Barangay $barangay and is '
                  'waiting for your verification.',
        resourceType: 'household_member',
        resourceId: memberId,
      );
    } catch (_) {}
  }

  /// Live pending households in [barangays] (one query per barangay, as the
  /// Chapel President may only read their own barangays).
  Stream<List<Household>> watchPendingHouseholds(List<String> barangays) {
    return _mergeQueries([
      for (final b in barangays)
        _firestore
            .collection('households')
            .where('barangay', isEqualTo: b)
            .where(
              VerificationStatus.field,
              isEqualTo: VerificationStatus.pending,
            ),
    ], _householdFromFirestore).map(
      (list) => list.where((h) => !h.isArchived).toList(),
    );
  }

  /// Live pending members in [barangays].
  Stream<List<HouseholdMember>> watchPendingMembers(List<String> barangays) {
    return _mergeQueries([
      for (final b in barangays)
        _firestore
            .collection('household_members')
            .where('barangay', isEqualTo: b)
            .where(
              VerificationStatus.field,
              isEqualTo: VerificationStatus.pending,
            ),
    ], _memberFromFirestore).map(
      (list) => list.where((m) => m.isActive).toList(),
    );
  }

  Stream<List<T>> _mergeQueries<T>(
    List<Query<Map<String, dynamic>>> queries,
    T Function(DocumentSnapshot) map,
  ) {
    if (queries.isEmpty) return Stream.value(<T>[]);
    late final StreamController<List<T>> controller;
    final latest = List<List<T>?>.filled(queries.length, null);
    final subs = <StreamSubscription>[];
    controller = StreamController<List<T>>(
      onListen: () {
        for (var i = 0; i < queries.length; i++) {
          subs.add(
            queries[i].snapshots().listen((snap) {
              latest[i] = snap.docs.map(map).toList();
              if (latest.every((l) => l != null)) {
                controller.add([for (final l in latest) ...l!]);
              }
            }, onError: controller.addError),
          );
        }
      },
      onCancel: () async {
        for (final s in subs) {
          await s.cancel();
        }
      },
    );
    return controller.stream;
  }

  Map<String, dynamic> _decision(String status, String? note) => {
    VerificationStatus.field: status,
    VerificationStatus.noteField: (note ?? '').trim().isEmpty
        ? FieldValue.delete()
        : note!.trim(),
    VerificationStatus.byField: _requireUid(),
    VerificationStatus.atField: FieldValue.serverTimestamp(),
  };

  /// Verifies [household] together with its pending [members].
  Future<void> verifyHousehold(
    Household household,
    List<HouseholdMember> members,
  ) async {
    final batch = _firestore.batch();
    batch.update(
      _firestore.collection('households').doc(household.id),
      _decision(VerificationStatus.verified, null),
    );
    for (final m in members) {
      batch.update(
        _firestore.collection('household_members').doc(m.id),
        _decision(VerificationStatus.verified, null),
      );
    }
    await batch.commit();
    final extra = members.isEmpty
        ? ''
        : ' together with ${members.length} '
              'member${members.length == 1 ? '' : 's'}';
    await _notifyOwner(
      collection: 'households',
      docId: household.id,
      title: 'Household verified',
      body:
          'The Chapel President verified your household '
          '"${household.familyName}"$extra. It is now part of the parish list.',
      route: '/user/households/${household.id}',
    );
  }

  /// Returns [household] to whoever added it, with the [reason].
  Future<void> returnHousehold(Household household, String reason) async {
    await _firestore
        .collection('households')
        .doc(household.id)
        .update(_decision(VerificationStatus.returned, reason));
    await _notifyOwner(
      collection: 'households',
      docId: household.id,
      title: 'Household returned',
      body:
          'The Chapel President returned your household '
          '"${household.familyName}": ${reason.trim()} '
          'Please update it to send it again.',
      route: '/user/households/${household.id}',
    );
  }

  Future<void> verifyMember(HouseholdMember member) async {
    await _firestore
        .collection('household_members')
        .doc(member.id)
        .update(_decision(VerificationStatus.verified, null));
    await _notifyOwner(
      collection: 'household_members',
      docId: member.id,
      title: 'Household member verified',
      body:
          'The Chapel President verified ${member.fullName}. They are now '
          'part of your household in the parish list.',
      route: '/user/households/${member.householdId}',
    );
  }

  Future<void> returnMember(HouseholdMember member, String reason) async {
    await _firestore
        .collection('household_members')
        .doc(member.id)
        .update(_decision(VerificationStatus.returned, reason));
    await _notifyOwner(
      collection: 'household_members',
      docId: member.id,
      title: 'Household member returned',
      body:
          'The Chapel President returned ${member.fullName}: '
          '${reason.trim()} Please update the member to send it again.',
      route: '/user/households/${member.householdId}',
    );
  }

  Future<void> _notifyOwner({
    required String collection,
    required String docId,
    required String title,
    required String body,
    required String route,
  }) async {
    try {
      final snap = await _firestore.collection(collection).doc(docId).get();
      final data = snap.data() ?? const {};
      final owner = (data['created_by'] ?? data['userId'] ?? '').toString();
      if (owner.isEmpty) return;
      await NotificationsRepository().notifyUser(
        userId: owner,
        title: title,
        body: body,
        type: 'household_verification_result',
        route: route,
        resourceId: docId,
      );
    } catch (_) {}
  }

  // ==================== STREAMS ====================

  /// Stream of households for real-time updates
  Stream<List<Household>> streamHouseholds({bool includeArchived = false}) {
    Query<Map<String, dynamic>> query = _firestore.collection('households');
    if (!includeArchived) {
      query = query.where('isArchived', isEqualTo: false);
    }
    return query.snapshots().map(
      (snap) => snap.docs.map(_householdFromFirestore).toList(),
    );
  }

  /// Stream of household members
  Stream<List<HouseholdMember>> streamHouseholdMembers(String householdId) {
    return _firestore
        .collection('household_members')
        .where('householdId', isEqualTo: householdId)
        .where('isActive', isEqualTo: true)
        .snapshots()
        .map((snap) => snap.docs.map(_memberFromFirestore).toList());
  }

  /// Search households by family name or member name
  Future<List<Household>> searchHouseholds(String query) async {
    // Firestore doesn't support full text search natively
    // This is a simple prefix search on family name
    final snap = await _firestore
        .collection('households')
        .where('familyName', isGreaterThanOrEqualTo: query)
        .where('familyName', isLessThanOrEqualTo: '$query\uf8ff')
        .get();

    return snap.docs.map(_householdFromFirestore).toList();
  }

  // ==================== ALIASES FOR API COMPATIBILITY ====================

  /// Alias for streamHouseholds with filter support
  Stream<List<Household>> watchHouseholds({
    bool includeArchived = false,
    String? barangay,
    String? searchQuery,
  }) {
    Query<Map<String, dynamic>> query = _firestore.collection('households');

    if (!includeArchived) {
      query = query.where('isArchived', isEqualTo: false);
    }

    if (barangay != null && barangay.isNotEmpty) {
      query = query.where('barangay', isEqualTo: barangay);
    }

    // Note: searchQuery filtering is done client-side as Firestore doesn't support full-text search
    return query.snapshots().map((snap) {
      var households = snap.docs.map(_householdFromFirestore).toList();
      if (searchQuery != null && searchQuery.isNotEmpty) {
        final lowerQuery = searchQuery.toLowerCase();
        households = households.where((h) {
          return h.familyName.toLowerCase().contains(lowerQuery) ||
              h.address.toLowerCase().contains(lowerQuery);
        }).toList();
      }
      return households;
    });
  }

  /// Alias for streamHouseholdMembers
  Stream<List<HouseholdMember>> watchHouseholdMembers(String householdId) {
    return streamHouseholdMembers(householdId);
  }

  /// Stream all members globally (for admin view) with optional filters
  Stream<List<HouseholdMember>> watchMembersGlobal({
    String? searchQuery,
    String? sacramentStatus,
  }) {
    Query<Map<String, dynamic>> query = _firestore
        .collection('household_members')
        .where('isActive', isEqualTo: true);

    return query.snapshots().map((snap) {
      var members = snap.docs.map(_memberFromFirestore).toList();

      // Client-side filtering for search query
      if (searchQuery != null && searchQuery.isNotEmpty) {
        final lowerQuery = searchQuery.toLowerCase();
        members = members.where((m) {
          return m.fullName.toLowerCase().contains(lowerQuery) ||
              m.firstName.toLowerCase().contains(lowerQuery) ||
              m.lastName.toLowerCase().contains(lowerQuery);
        }).toList();
      }

      // Filter by sacrament status if specified
      if (sacramentStatus != null && sacramentStatus.isNotEmpty) {
        members = members.where((m) {
          switch (sacramentStatus) {
            case 'baptized':
              return m.baptismRecordId != null;
            case 'confirmed':
              return m.confirmationRecordId != null;
            case 'married':
              return m.marriageRecordId != null;
            case 'deceased':
              return m.deathRecordId != null;
            default:
              return true;
          }
        }).toList();
      }

      return members;
    });
  }

  /// Alias for listHouseholdMembers
  Future<List<HouseholdMember>> getHouseholdMembers(String householdId) async {
    return listHouseholdMembers(householdId);
  }

  /// Alias for getHouseholdMember
  Future<HouseholdMember?> getMember(String memberId) async {
    return getHouseholdMember(memberId);
  }

  /// Alias for addHouseholdMember
  Future<HouseholdMember> addMember(
    HouseholdMember member, {
    bool officeEntry = false,
  }) async {
    return addHouseholdMember(member, officeEntry: officeEntry);
  }

  /// Alias for updateHouseholdMember
  Future<void> updateMember(
    HouseholdMember member, {
    bool officeEntry = false,
  }) async {
    return updateHouseholdMember(member, officeEntry: officeEntry);
  }

  /// Alias for removeHouseholdMember (soft delete)
  Future<void> deleteMember(String memberId) async {
    return removeHouseholdMember(memberId);
  }

  /// Set head of family for a household
  Future<void> setHeadOfFamily(
    String householdId,
    String memberId, {
    String? headName,
  }) async {
    _requireUid();
    final patch = <String, dynamic>{
      'headOfFamilyId': memberId,
      'updatedAt': FieldValue.serverTimestamp(),
    };
    if (headName != null && headName.trim().isNotEmpty) {
      final doc = await _firestore
          .collection('households')
          .doc(householdId)
          .get();
      final meta = Map<String, dynamic>.from(
        (doc.data()?['metadata'] as Map<String, dynamic>?) ?? {},
      );
      meta['headOfFamilyName'] = headName.trim();
      patch['metadata'] = meta;
    }
    await _firestore.collection('households').doc(householdId).update(patch);
  }

  /// Display name for admin/staff lists (metadata, linked member, or role).
  Future<String> resolveHeadOfFamilyDisplayName(Household household) async {
    final metaName = household.metadata['headOfFamilyName']?.toString().trim();
    if (metaName != null && metaName.isNotEmpty) return metaName;

    if (household.headOfFamilyId.isNotEmpty && household.id.isNotEmpty) {
      final member = await getHouseholdMember(household.headOfFamilyId);
      final name = member?.fullName.trim() ?? '';
      if (name.isNotEmpty) return name;
    }

    if (household.id.isEmpty) return '';

    try {
      final members = await listHouseholdMembers(household.id);
      if (members.isEmpty) return '';

      for (final m in members) {
        final role = m.role.trim().toLowerCase();
        if (role.contains('head') ||
            role == 'father' ||
            role == 'mother' ||
            role == 'parent') {
          final name = m.fullName.trim();
          if (name.isNotEmpty) return name;
        }
      }

      final first = members.first.fullName.trim();
      if (first.isNotEmpty) return first;
    } catch (_) {}

    // Parishioner-created households often use the head's name as family name.
    if (household.familyName.trim().isNotEmpty) {
      return household.familyName.trim();
    }

    return '';
  }

  /// Get households for current user
  Future<List<Household>> getMyHouseholds() async {
    final uid = _requireUid();
    final snap = await _firestore
        .collection('households')
        .where('created_by', isEqualTo: uid)
        .where('isArchived', isEqualTo: false)
        .get();
    return snap.docs.map(_householdFromFirestore).toList();
  }

  /// Get unique barangays from all households
  Future<List<String>> getBarangays() async {
    final snap = await _firestore.collection('households').get();
    final barangays = <String>{};
    for (final doc in snap.docs) {
      final data = doc.data();
      final barangay = data['barangay'] as String?;
      if (barangay != null && barangay.isNotEmpty) {
        barangays.add(barangay);
      }
    }
    return barangays.toList()..sort();
  }

  /// Get household statistics (global or specific)
  Future<Map<String, dynamic>> getHouseholdStats([String? householdId]) async {
    if (householdId != null) {
      // Stats for one household: the detail page's stat cards read
      // totalMembers / baptized / confirmed / married.
      final membersSnap = await _firestore
          .collection('household_members')
          .where('householdId', isEqualTo: householdId)
          .where('isActive', isEqualTo: true)
          .get();

      bool linked(Map<String, dynamic> m, String key) =>
          (m[key] ?? '').toString().trim().isNotEmpty;

      // Only members the Chapel President verified count (office view).
      final verified = membersSnap.docs.where(
        (d) =>
            VerificationStatus.parse(d.data()[VerificationStatus.field]) ==
            VerificationStatus.verified,
      );
      var baptized = 0, confirmed = 0, married = 0;
      for (final doc in verified) {
        final m = doc.data();
        if (linked(m, 'baptismRecordId')) baptized++;
        if (linked(m, 'confirmationRecordId')) confirmed++;
        if (linked(m, 'marriageRecordId')) married++;
      }
      final total = verified.length;

      return {
        'householdId': householdId,
        'memberCount': total,
        'totalMembers': total,
        'baptized': baptized,
        'confirmed': confirmed,
        'married': married,
      };
    } else {
      // Get global stats
      final householdsSnap = await _firestore
          .collection('households')
          .count()
          .get();
      final membersSnap = await _firestore
          .collection('household_members')
          .count()
          .get();

      return {
        'totalHouseholds': householdsSnap.count ?? 0,
        'totalMembers': membersSnap.count ?? 0,
      };
    }
  }

  /// Link sacrament record to a household member
  /// Can be called with named parameters or with just memberId for placeholder linking
  Future<void> linkSacramentRecord({
    required String memberId,
    String? recordType,
    String? recordId,
  }) async {
    _requireUid();

    final data = <String, dynamic>{'updatedAt': FieldValue.serverTimestamp()};

    if (recordType != null && recordId != null) {
      final fieldName = '${recordType}RecordId';
      data[fieldName] = recordId;
    }

    await _firestore.collection('household_members').doc(memberId).update(data);
  }
}
