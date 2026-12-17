import 'dart:async';
import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

/// Repository for managing certificate fees configuration
class CertificateFeeRepository {
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  static const Duration _timeout = Duration(seconds: 20);
  static const String _settingsDoc = 'certificate_fees';
  static const Set<String> _metaKeys = {'updated_at', 'reset_at', 'history'};

  String _requireUid() {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null || uid.isEmpty) {
      throw Exception('Not authenticated');
    }
    return uid;
  }

  Future<bool> _isAdmin() async {
    final uid = _requireUid();
    try {
      final snap = await _firestore
          .collection('users')
          .doc(uid)
          .get()
          .timeout(_timeout);
      final role = (snap.data()?['role'] ?? '').toString().trim().toLowerCase();
      return role == 'admin';
    } catch (e) {
      return false;
    }
  }

  /// Get all certificate fees
  /// Returns a map of certificate type to fee amount
  Future<Map<String, double>> getFees() async {
    try {
      final doc = await _firestore
          .collection('settings')
          .doc(_settingsDoc)
          .get()
          .timeout(_timeout);

      if (!doc.exists) {
        return {};
      }

      final data = doc.data() ?? {};
      final fees = <String, double>{};

      for (final entry in data.entries) {
        if (_metaKeys.contains(entry.key)) continue;
        if (entry.value is num) {
          fees[entry.key] = (entry.value as num).toDouble();
        }
      }
      return fees;
    } catch (e) {
      return {};
    }
  }

  /// Update fee for a specific certificate type
  Future<void> updateFee(String certificateType, double fee) async {
    if (!await _isAdmin()) {
      throw Exception('Admin access required');
    }

    await _firestore
        .collection('settings')
        .doc(_settingsDoc)
        .set({
          certificateType: fee,
          'updated_at': FieldValue.serverTimestamp(),
        }, SetOptions(merge: true))
        .timeout(_timeout);
  }

  /// Update multiple fees at once.
  ///
  /// Every save that changes at least one amount appends an entry to the
  /// `history` list on the same document (when, who, and old -> new per
  /// type), so the parish can see what each fee was on any given day.
  /// Entries are only ever appended, never rewritten.
  /// Returns false when nothing changed (no write, no history entry).
  Future<bool> updateFees(Map<String, double> fees) async {
    if (!await _isAdmin()) {
      throw Exception('Admin access required');
    }

    final current = await getFees();
    final changes = <String, dynamic>{};
    for (final e in fees.entries) {
      final before = current[e.key];
      if (before != e.value) {
        changes[e.key] = {'from': before, 'to': e.value};
      }
    }
    if (changes.isEmpty) return false;

    final user = FirebaseAuth.instance.currentUser;
    final data = <String, dynamic>{
      ...fees,
      'updated_at': FieldValue.serverTimestamp(),
      // serverTimestamp() is not allowed inside arrays, so use the client
      // time for the entry itself.
      'history': FieldValue.arrayUnion([
        {
          'changed_at': Timestamp.now(),
          'changed_by_uid': user?.uid,
          'changed_by': (user?.displayName?.trim().isNotEmpty ?? false)
              ? user!.displayName!.trim()
              : (user?.email ?? 'Admin'),
          'changes': changes,
        },
      ]),
    };

    await _firestore
        .collection('settings')
        .doc(_settingsDoc)
        .set(data, SetOptions(merge: true))
        .timeout(_timeout);
    return true;
  }

  /// Fee changes, newest first.
  Future<List<FeeChangeEntry>> getHistory() async {
    final doc = await _firestore
        .collection('settings')
        .doc(_settingsDoc)
        .get()
        .timeout(_timeout);
    final raw = doc.data()?['history'];
    if (raw is! List) return [];
    final entries = <FeeChangeEntry>[];
    for (final item in raw) {
      if (item is! Map) continue;
      final at = item['changed_at'];
      final changesRaw = item['changes'];
      if (at is! Timestamp || changesRaw is! Map) continue;
      entries.add(
        FeeChangeEntry(
          changedAt: at.toDate(),
          changedBy: (item['changed_by'] ?? 'Admin').toString(),
          changes: {
            for (final c in changesRaw.entries)
              if (c.value is Map)
                c.key.toString(): (
                  from: ((c.value as Map)['from'] as num?)?.toDouble(),
                  to: ((c.value as Map)['to'] as num?)?.toDouble() ?? 0,
                ),
          },
        ),
      );
    }
    entries.sort((a, b) => b.changedAt.compareTo(a.changedAt));
    return entries;
  }

  /// Reset all fees to defaults (logged in the history like any change).
  Future<bool> resetToDefaults() => updateFees(_defaultFees());

  /// Stream of fee updates
  Stream<Map<String, double>> watchFees() {
    return _firestore.collection('settings').doc(_settingsDoc).snapshots().map((
      doc,
    ) {
      if (!doc.exists) {
        return <String, double>{};
      }

      final data = doc.data() ?? {};
      final fees = <String, double>{};

      for (final entry in data.entries) {
        if (_metaKeys.contains(entry.key)) continue;
        if (entry.value is num) {
          fees[entry.key] = (entry.value as num).toDouble();
        }
      }
      return fees;
    });
  }

  /// Get default certificate fees
  Map<String, double> _defaultFees() {
    return {
      'Baptism': 100.0,
      'Marriage': 500.0,
      'Confirmation': 150.0,
      'Death': 200.0,
      'Parish Certification': 50.0,
    };
  }

  /// The person named on the certificate a fee entry is for, or "—" when
  /// the entry has none (older or hand-entered fees).
  static String certificateForLabel(Map<String, dynamic> fee) {
    final name = fee['certificate_for_name']?.toString().trim() ?? '';
    return name.isNotEmpty ? name : '—';
  }

  /// Get display name for certificate type
  static String getDisplayName(String type) {
    final names = {
      'Baptism': 'Baptism Certificate',
      'Marriage': 'Marriage Certificate',
      'Confirmation': 'Confirmation Certificate',
      'Death': 'Death/FUNeral Certificate',
      'Parish Certification': 'Parish Certification',
      'Good Moral': 'Certificate of Good Moral Character',
      'No Record': 'Certificate of No Record',
    };
    return names[type] ?? type;
  }

  /// Get icon for certificate type
  static IconData getIcon(String type) {
    switch (type) {
      case 'Baptism':
        return Icons.water_drop;
      case 'Marriage':
        return Icons.favorite;
      case 'Confirmation':
        return Icons.church;
      case 'Death':
        return Icons.sentiment_very_dissatisfied;
      case 'Parish Certification':
        return Icons.description;
      case 'Good Moral':
        return Icons.workspace_premium_outlined;
      case 'No Record':
        return Icons.search_off_outlined;
      default:
        return Icons.article;
    }
  }

  /// Get color for certificate type
  static Color getColor(String type) {
    switch (type) {
      case 'Baptism':
        return Colors.blue;
      case 'Marriage':
        return Colors.pink;
      case 'Confirmation':
        return Colors.purple;
      case 'Death':
        return Colors.grey;
      case 'Parish Certification':
        return Colors.teal;
      case 'Good Moral':
        return Colors.amber.shade800;
      case 'No Record':
        return Colors.cyan.shade700;
      default:
        return Colors.blueGrey;
    }
  }
}

/// One saved change to the certificate fees.
class FeeChangeEntry {
  const FeeChangeEntry({
    required this.changedAt,
    required this.changedBy,
    required this.changes,
  });

  final DateTime changedAt;
  final String changedBy;

  /// Certificate type -> old and new amount. `from` is null when the type
  /// had no fee before.
  final Map<String, ({double? from, double to})> changes;
}
