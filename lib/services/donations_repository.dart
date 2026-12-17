import 'dart:async';
import 'dart:developer' as developer;

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:intl/intl.dart';

import '../config/parish_payment_config.dart';
import '../utils/donation_display.dart';
import '../utils/firestore_date.dart';
import 'notifications_repository.dart';

/// Outcome of recording a donation from the finance/admin form.
class RecordedDonation {
  const RecordedDonation({
    required this.id,
    this.parishionerNotifyFailed = false,
  });

  final String id;

  /// True when the donation was saved and linked, but the parishioner's
  /// notification could not be written.
  final bool parishionerNotifyFailed;
}

class DonationsRepository {
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  final NotificationsRepository _notifications = NotificationsRepository();

  static const Duration _timeout = Duration(seconds: 20);

  String _requireUid() {
    final uid = FirebaseAuth.instance.currentUser?.uid;

    if (uid == null || uid.isEmpty) {
      throw Exception('Not authenticated');
    }

    return uid;
  }

  /// Fields that tie a finance-recorded donation to a parishioner account.
  static Map<String, dynamic> parishionerLinkFields(
    String? parishionerId,
    String? parishionerName,
  ) {
    final id = (parishionerId ?? '').trim();
    if (id.isEmpty) return const {};
    return {
      'parishioner_id': id,
      'parishioner_name': (parishionerName ?? '').trim(),
    };
  }

  /// Title/body of the in-app notice a parishioner gets for a linked donation.
  static ({String title, String body}) parishionerDonationNotice({
    required double amount,
    String? campaign,
    required DateTime date,
  }) {
    final amountLabel = donationAmountLabel({'amount': amount});
    final c = (campaign ?? '').trim();
    final forPart = c.isEmpty ? '' : ' for $c';
    final day = DateFormat('MMM d, yyyy').format(date);
    return (
      title: 'Donation recorded',
      body: '$amountLabel$forPart on $day. Thank you for your generosity!',
    );
  }

  /// Orders donation rows by `created_at` (a [DateTime]), newest first.
  /// Rows without a date are kept.
  static List<Map<String, dynamic>> sortNewestFirst(
    List<Map<String, dynamic>> rows,
  ) {
    final sorted = [...rows];
    sorted.sort((a, b) {
      final da = a['created_at'];
      final db = b['created_at'];
      if (da is DateTime && db is DateTime) return db.compareTo(da);
      if (da is DateTime) return -1;
      if (db is DateTime) return 1;
      return 0;
    });
    return sorted;
  }

  Query<Map<String, dynamic>> _mineQuery(String uid, int limit) => _firestore
      .collection('donations')
      .where('parishioner_id', isEqualTo: uid)
      .limit(limit);

  static List<Map<String, dynamic>> _mineRows(
    QuerySnapshot<Map<String, dynamic>> snap,
  ) {
    final rows = snap.docs.map((doc) {
      final data = doc.data();
      data['donation_id'] = doc.id;
      final created = parseFirestoreDate(data['created_at']);
      if (created != null) {
        data['created_at'] = created;
      }
      return data;
    }).toList();
    return sortNewestFirst(rows);
  }

  /// Donations finance/admin recorded and linked to the signed-in
  /// parishioner, newest first.
  Future<List<Map<String, dynamic>>> listMine({int limit = 100}) async {
    final uid = _requireUid();

    final snap = await _mineQuery(uid, limit).get().timeout(
          _timeout,
          onTimeout: () =>
              throw TimeoutException('Donations request timed out'),
        );
    return _mineRows(snap);
  }

  /// Live version of [listMine]: emits again whenever finance/admin records,
  /// edits or removes a donation linked to the signed-in parishioner.
  Stream<List<Map<String, dynamic>>> watchMine({int limit = 100}) {
    final uid = _requireUid();
    return _mineQuery(uid, limit).snapshots().map(_mineRows);
  }

  Future<List<Map<String, dynamic>>> list({int limit = 200}) async {
    _requireUid();

    final snap = await _firestore
        .collection('donations')
        .orderBy('created_at', descending: true)
        .limit(limit)
        .get()
        .timeout(
          _timeout,

          onTimeout: () =>
              throw TimeoutException('Donations request timed out'),
        );

    return _mapDonationDocs(snap.docs);
  }

  Future<bool> reconcile(String donationId, {bool? reconciled}) async {
    _requireUid();

    final data = <String, dynamic>{'updated_at': FieldValue.serverTimestamp()};

    if (reconciled != null) {
      data['reconciled'] = reconciled;
    }

    await _firestore
        .collection('donations')
        .doc(donationId)
        .update(data)
        .timeout(
          _timeout,

          onTimeout: () =>
              throw TimeoutException('Reconcile request timed out'),
        );

    return reconciled ?? true;
  }

  Future<String> create({
    required double amount,

    String method = 'cash',

    String? campaign,

    String? certificateType,

    String? certificateForName,

    String? donorName,

    bool anonymous = false,

    DateTime? createdAt,

    String? source,

    String? parishionerId,

    String? parishionerName,
  }) async {
    final uid = _requireUid();

    final data = {
      'amount': amount,

      'method': method,

      'campaign': campaign,

      if (certificateType != null && certificateType.isNotEmpty)
        'certificate_type': certificateType,

      if (certificateForName != null && certificateForName.trim().isNotEmpty)
        'certificate_for_name': certificateForName.trim(),

      'donor_name': donorName,

      'anonymous': anonymous,

      'donor_id': uid,

      'reconciled': false,

      'online': false,

      if (source != null && source.isNotEmpty) 'source': source,

      ...parishionerLinkFields(parishionerId, parishionerName),

      'created_at': createdAt != null
          ? Timestamp.fromDate(createdAt)
          : FieldValue.serverTimestamp(),
    };

    final docRef = await _firestore
        .collection('donations')
        .add(data)
        .timeout(
          _timeout,

          onTimeout: () => throw TimeoutException('Donation create timed out'),
        );

    await _notifyAfterAdminRecord(
      donationId: docRef.id,
      amount: amount,
      method: method,
      campaign: campaign,
      certificateType: certificateType,
      donorName: donorName,
      anonymous: anonymous,
      source: source,
    );

    return docRef.id;
  }

  /// Admin/finance: manual in-person cash donation (not landing GCash).
  /// When [parishionerId] is given, the donation is linked to that account
  /// and the parishioner is notified (failure to notify never blocks saving).
  Future<RecordedDonation> createManualCashDonation({
    required double amount,
    String? campaign,
    String? donorName,
    bool anonymous = false,
    DateTime? createdAt,
    String? parishionerId,
    String? parishionerName,
  }) async {
    final id = await create(
      amount: amount,
      method: 'cash',
      campaign: campaign,
      donorName: donorName,
      anonymous: anonymous,
      createdAt: createdAt,
      source: 'manual_cash',
      parishionerId: parishionerId,
      parishionerName: parishionerName,
    );

    final linkedId = (parishionerId ?? '').trim();
    if (linkedId.isEmpty) return RecordedDonation(id: id);

    try {
      final notice = parishionerDonationNotice(
        amount: amount,
        campaign: campaign,
        date: createdAt ?? DateTime.now(),
      );
      await _notifications.notifyUser(
        userId: linkedId,
        title: notice.title,
        body: notice.body,
        type: 'donation',
        route: '/user/donations',
        resourceId: id,
      );
      return RecordedDonation(id: id);
    } catch (e, st) {
      developer.log(
        'Parishioner donation notification failed: $e',
        name: 'DonationsRepository',
        stackTrace: st,
      );
      return RecordedDonation(id: id, parishionerNotifyFailed: true);
    }
  }

  /// Online e-wallet donation — stored in `donations` for Admin & Finance.
  Future<String> createOnlineDonation({
    required double amount,
    required String donationType,
    required String paymentMethod,
    required String donorName,
    required String email,
    required String phone,
    String? message,
    bool anonymous = false,
    bool gcashAmountPending = false,
  }) async {
    final uid = _requireUid();
    if (!gcashAmountPending && !(amount > 0)) {
      throw Exception('Invalid donation amount');
    }

    final methodId = paymentMethod.trim().toLowerCase();
    final configured = ParishPaymentMethod.byId(methodId);
    final channelLabel = configured?.label ?? methodId;

    final data = {
      'amount': amount.toDouble(),
      'method': methodId,
      'campaign': donationType,
      'donation_type': donationType,
      'payment_method': methodId,
      'payment_channel': channelLabel,
      'donor_name': donorName.trim(),
      'donor_email': email.trim(),
      'donor_phone': phone.trim(),
      if (message != null && message.trim().isNotEmpty)
        'donor_message': message.trim(),
      'anonymous': anonymous,
      'donor_id': uid,
      'reconciled': false,
      'source': 'online',
      'online': true,
      'amount_pending': gcashAmountPending,
      'status': gcashAmountPending
          ? 'awaiting_gcash_amount'
          : 'pending_verification',
      'qr_transfer_confirmed': true,
      'qr_transfer_confirmed_at': FieldValue.serverTimestamp(),
      'created_at': FieldValue.serverTimestamp(),
      'updated_at': FieldValue.serverTimestamp(),
    };

    final docRef = await _firestore
        .collection('donations')
        .add(data)
        .timeout(
          _timeout,
          onTimeout: () => throw TimeoutException('Donation create timed out'),
        );

    await _notifyOnlineDonation(
      donationId: docRef.id,
      donorName: donorName,
      donationType: donationType,
      paymentMethod: methodId,
      amount: amount,
      amountPending: gcashAmountPending,
    );

    return docRef.id;
  }

  /// Landing page GCash donation — works signed-in or as guest (no account).
  Future<String> saveLandingGcashDonation({
    required String donorName,
    required String donationType,
    String? email,
    String? phone,
  }) async {
    final user = FirebaseAuth.instance.currentUser;
    final name = donorName.trim();
    if (name.isEmpty) {
      throw Exception('Donor name is required');
    }

    final methodId = 'gcash';
    final configured = ParishPaymentMethod.byId(methodId);
    final channelLabel = configured?.label ?? 'GCash';

    final data = <String, dynamic>{
      'amount': 0,
      'method': methodId,
      'campaign': donationType,
      'donation_type': donationType,
      'payment_method': methodId,
      'payment_channel': channelLabel,
      'donor_name': name,
      'donor_email': (email ?? '').trim(),
      'donor_phone': (phone ?? '').trim().isEmpty ? '—' : phone!.trim(),
      'anonymous': false,
      'reconciled': false,
      'source': 'online',
      'online': true,
      'amount_pending': true,
      'status': 'awaiting_gcash_amount',
      'qr_transfer_confirmed': true,
      'qr_transfer_confirmed_at': FieldValue.serverTimestamp(),
      'created_at': FieldValue.serverTimestamp(),
      'updated_at': FieldValue.serverTimestamp(),
    };

    if (user != null) {
      data['donor_id'] = user.uid;
      data['guest_donation'] = false;
    } else {
      data['donor_id'] = 'guest';
      data['guest_donation'] = true;
    }

    final docRef = await _firestore
        .collection('donations')
        .add(data)
        .timeout(
          _timeout,
          onTimeout: () => throw TimeoutException('Donation create timed out'),
        );

    await _notifyOnlineDonation(
      donationId: docRef.id,
      donorName: name,
      donationType: donationType,
      paymentMethod: methodId,
      amount: 0,
      amountPending: true,
    );

    return docRef.id;
  }

  Future<void> _notifyAfterAdminRecord({
    required String donationId,
    required double amount,
    required String method,
    String? campaign,
    String? certificateType,
    String? donorName,
    bool anonymous = false,
    String? source,
  }) async {
    final name = anonymous
        ? 'Anonymous'
        : ((donorName ?? '').trim().isNotEmpty
            ? donorName!.trim()
            : 'Donor');
    final campaignNorm = (campaign ?? '').trim().toLowerCase();
    final sourceNorm = (source ?? '').trim().toLowerCase();

    if (campaignNorm == 'certificate') {
      await _notifyFinanceSafe(
        donationId: donationId,
        notify: () => _notifications.notifyFinanceOnCertificateFee(
          donationId: donationId,
          payerName: name,
          amount: amount,
          certificateType: certificateType,
          method: method,
        ),
      );
    } else if (sourceNorm == 'manual_cash') {
      await _notifyFinanceSafe(
        donationId: donationId,
        notify: () => _notifications.notifyFinanceOnCashDonation(
          donationId: donationId,
          donorName: name,
          amount: amount,
          campaign: campaign,
          method: method,
        ),
      );
    }
  }

  Future<void> _notifyFinanceSafe({
    required String donationId,
    required Future<void> Function() notify,
  }) async {
    try {
      final doc = await _firestore.collection('donations').doc(donationId).get();
      if (doc.data()?['finance_notified'] == true) return;

      await notify();

      await _firestore.collection('donations').doc(donationId).set(
        {'finance_notified': true},
        SetOptions(merge: true),
      );
    } catch (e, st) {
      developer.log(
        'Finance notification failed: $e',
        name: 'DonationsRepository',
        stackTrace: st,
      );
    }
  }

  Future<void> _notifyOnlineDonation({
    required String donationId,
    required String donorName,
    required String donationType,
    required String paymentMethod,
    double amount = 0,
    bool amountPending = false,
  }) async {
    await _notifyFinanceSafe(
      donationId: donationId,
      notify: () => _notifications.notifyFinanceOnOnlineDonation(
        donationId: donationId,
        donorName: donorName,
        donationType: donationType,
        paymentMethod: paymentMethod,
        amount: amount,
        amountPending: amountPending,
      ),
    );
  }

  List<Map<String, dynamic>> _mapDonationDocs(
    List<QueryDocumentSnapshot<Map<String, dynamic>>> docs,
  ) {
    return docs.map((doc) {
      final data = doc.data();
      data['donation_id'] = doc.id;
      final created = parseFirestoreDate(data['created_at']);
      if (created != null) {
        data['created_at'] = created;
      }
      return data;
    }).toList();
  }

  /// Live stream for Admin Donations and Finance ledger.
  Stream<List<Map<String, dynamic>>> watchAll({int limit = 200}) async* {
    _requireUid();

    try {
      await for (final snap in _firestore
          .collection('donations')
          .orderBy('created_at', descending: true)
          .limit(limit)
          .snapshots()) {
        yield _mapDonationDocs(snap.docs);
      }
    } on FirebaseException catch (e) {
      developer.log(
        'donations watchAll: ${e.code} — $e',
        name: 'DonationsRepository',
      );
      yield <Map<String, dynamic>>[];
    }
  }

  Future<void> update(
    String donationId, {
    double? amount,
    String? method,
    String? campaign,
    String? certificateType,
    String? certificateForName,
    String? donorName,
    bool? anonymous,
  }) async {
    _requireUid();

    final data = <String, dynamic>{'updated_at': FieldValue.serverTimestamp()};

    if (amount != null) data['amount'] = amount;
    if (method != null) data['method'] = method;
    if (campaign != null) data['campaign'] = campaign;
    if (certificateType != null) data['certificate_type'] = certificateType;
    if (donorName != null) data['donor_name'] = donorName;
    if (certificateForName != null) {
      final v = certificateForName.trim();
      data['certificate_for_name'] = v.isEmpty ? FieldValue.delete() : v;
    }
    if (anonymous != null) data['anonymous'] = anonymous;

    if (data.length == 1) return; // Only updated_at, nothing to update

    await _firestore
        .collection('donations')
        .doc(donationId)
        .update(data)
        .timeout(
          _timeout,
          onTimeout: () => throw TimeoutException('Update donation timed out'),
        );
  }

  Future<void> delete(String donationId) async {
    _requireUid();

    await _firestore
        .collection('donations')
        .doc(donationId)
        .delete()
        .timeout(
          _timeout,

          onTimeout: () => throw TimeoutException('Delete donation timed out'),
        );
  }

  Stream<List<Map<String, dynamic>>> watch() => watchAll();
}
