import 'package:cloud_firestore/cloud_firestore.dart';

/// The parish's official list of barangays, kept by the admin in
/// `settings/barangays` (`{names: [...], updated_at}`) and offered as the
/// choices for every household "Barangay" field.
class BarangayRepository {
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  static const Duration _timeout = Duration(seconds: 20);

  DocumentReference<Map<String, dynamic>> get _doc =>
      _firestore.collection('settings').doc('barangays');

  static List<String> _parse(Map<String, dynamic>? data) {
    final raw = data?['names'];
    if (raw is! List) return const [];
    final names = <String>{
      for (final n in raw)
        if (n is String && n.trim().isNotEmpty) n.trim(),
    }.toList();
    names.sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    return names;
  }

  /// Live list, sorted A-Z. Empty when the admin hasn't set one yet.
  Stream<List<String>> watchBarangays() =>
      _doc.snapshots().map((s) => _parse(s.data()));

  Future<List<String>> getBarangays() async {
    final snap = await _doc.get().timeout(_timeout);
    return _parse(snap.data());
  }

  /// Replaces the whole list (admin only; enforced by Firestore rules).
  Future<void> saveBarangays(List<String> names) async {
    final clean = _parse({'names': names});
    await _doc.set({
      'names': clean,
      'updated_at': FieldValue.serverTimestamp(),
    }).timeout(_timeout);
  }
}
