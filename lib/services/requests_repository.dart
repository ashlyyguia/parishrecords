import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:rxdart/rxdart.dart';

import '../utils/date_bounds.dart';
import '../utils/request_workflow.dart';
import '../utils/verification.dart';
import 'certificate_fee_repository.dart';
import 'notifications_repository.dart';

export '../utils/date_bounds.dart' show requestDateBounds;
export '../utils/request_workflow.dart';

/// One page of admin/staff requests from [RequestsRepository.listPage].
class RequestsPage {
  const RequestsPage({
    required this.rows,
    required this.cursor,
    required this.hasMore,
  });

  final List<Map<String, dynamic>> rows;

  /// Pass back to `listPage(cursor:)` for the next page. Opaque.
  final Object? cursor;

  /// Firestore returned a full page, so there may be more.
  final bool hasMore;
}

class _RequestsCursor {
  const _RequestsCursor(this.field, this.last);
  final String field;
  final DocumentSnapshot<Map<String, dynamic>> last;
}

class RequestsRepository {
  final NotificationsRepository _notifications = NotificationsRepository();
  static const Duration _timeout = Duration(seconds: 12);

  FirebaseFirestore get _db => FirebaseFirestore.instance;

  String _requireUid() {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null || uid.isEmpty) {
      throw Exception('Not authenticated');
    }
    return uid;
  }

  Future<bool> _canManageRequests() async {
    final uid = _requireUid();
    final snap = await _db
        .collection('users')
        .doc(uid)
        .get()
        .timeout(
          _timeout,
          onTimeout: () => throw TimeoutException('Role lookup timed out'),
        );
    final role = (snap.data()?['role'] ?? '').toString().trim().toLowerCase();
    return role == 'admin' || role == 'staff';
  }

  Future<List<Map<String, dynamic>>> list({int limit = 50}) async {
    return _listFromFirestore(limit: limit);
  }

  Future<List<Map<String, dynamic>>> _listFromFirestore({
    int limit = 50,
  }) async {
    QuerySnapshot<Map<String, dynamic>> snap;
    try {
      snap = await FirebaseFirestore.instance
          .collection('requests')
          .orderBy('requested_at', descending: true)
          .limit(limit)
          .get()
          .timeout(
            _timeout,
            onTimeout: () => throw TimeoutException('Requests list timed out'),
          );
    } catch (_) {
      snap = await FirebaseFirestore.instance
          .collection('requests')
          .orderBy('created_at', descending: true)
          .limit(limit)
          .get()
          .timeout(
            _timeout,
            onTimeout: () => throw TimeoutException('Requests list timed out'),
          );
    }

    return _mapRequestDocs(snap.docs);
  }

  static String _toIso(dynamic val) {
    if (val == null) return '';
    if (val is Timestamp) return val.toDate().toIso8601String();
    if (val is DateTime) return val.toIso8601String();
    return val.toString();
  }

  // Admin/staff only see requests the Chapel President verified (requests
  // made before Chapel President verification have no chapel_status).
  List<Map<String, dynamic>> _mapRequestDocs(
    List<QueryDocumentSnapshot<Map<String, dynamic>>> docs,
  ) {
    return docs
        .where((doc) => chapelStatus(doc.data()) == VerificationStatus.verified)
        .map((doc) {
      final d = doc.data();
      return <String, dynamic>{
        'request_id': doc.id,
        'record_id': d['record_id'],
        'parish_id': d['parish_id'],
        'request_type': d['request_type'],
        'requester_name': d['requester_name'],
        'certificate_for_name':
            d['certificate_for_name'] ?? d['requester_name'],
        'submitted_by_name': d['submitted_by_name'],
        'status': d['status'] ?? 'pending',
        'requested_at': _toIso(
          d['requested_at'] ?? d['created_at'] ?? d['createdAt'],
        ),
        'processed_at': _toIso(d['processed_at']),
        'processed_by': d['processed_by'],
        'notification_sent': d['notification_sent'] == true,
        'created_by_uid': d['created_by_uid'],
      };
    }).toList();
  }

  /// One page of requests for the admin/staff Requests pages, newest first.
  /// With [from]/[to], Firestore returns only that `requested_at` range. Range
  /// and order use the same field, so no composite index is needed.
  /// `hasMore` counts fetched documents, not returned rows, because
  /// [_mapRequestDocs] drops requests the Chapel President hasn't verified.
  Future<RequestsPage> listPage({
    int limit = 100,
    DateTime? from,
    DateTime? to,
    Object? cursor,
  }) async {
    final c = cursor is _RequestsCursor ? cursor : null;
    final bounds = requestDateBounds(from, to);

    Future<QuerySnapshot<Map<String, dynamic>>> run(String field) {
      Query<Map<String, dynamic>> q =
          FirebaseFirestore.instance.collection('requests');
      final start = bounds.start;
      final end = bounds.endExclusive;
      if (start != null) {
        q = q.where(field, isGreaterThanOrEqualTo: Timestamp.fromDate(start));
      }
      if (end != null) {
        q = q.where(field, isLessThan: Timestamp.fromDate(end));
      }
      q = q.orderBy(field, descending: true);
      if (c != null) q = q.startAfterDocument(c.last);
      return q.limit(limit).get().timeout(
            _timeout,
            onTimeout: () => throw TimeoutException('Requests list timed out'),
          );
    }

    var field = c?.field ?? 'requested_at';
    QuerySnapshot<Map<String, dynamic>> snap;
    try {
      snap = await run(field);
    } catch (_) {
      // Same fallback as list(): older data may only sort by created_at.
      if (c != null || field == 'created_at') rethrow;
      field = 'created_at';
      snap = await run(field);
    }

    return RequestsPage(
      rows: _mapRequestDocs(snap.docs),
      cursor: snap.docs.isEmpty ? null : _RequestsCursor(field, snap.docs.last),
      hasMore: snap.docs.length == limit,
    );
  }

  Future<void> create({
    required String requestType,
    required String requesterName,
    String? submittedByName,
    String? recordId,
    String? parishId,
    Map<String, dynamic>? details,
  }) async {
    final uid = _requireUid();
    final submitted = submittedByName?.trim() ?? '';
    final hasRecord = (recordId ?? '').trim().isNotEmpty;
    final cleanDetails = <String, dynamic>{
      for (final e in (details ?? const <String, dynamic>{}).entries)
        if (e.value != null && e.value.toString().trim().isNotEmpty)
          e.key: e.value is String ? (e.value as String).trim() : e.value,
    };
    final barangay = await _requesterBarangay(uid);
    // The Chapel President of the requester's barangay confirms the
    // parishioner first; without a barangay there is no one to ask.
    final chapel = barangay.isEmpty
        ? VerificationStatus.verified
        : VerificationStatus.pending;
    final docRef = await _db
        .collection('requests')
        .add({
          'request_type': requestType,
          'barangay': barangay,
          chapelStatusField: chapel,
          'requester_name': requesterName,
          'certificate_for_name': requesterName,
          if (submitted.isNotEmpty) 'submitted_by_name': submitted,
          'record_id': recordId,
          // false = the parishioner typed the details (no linked register
          // record); staff must find the record before approving.
          'record_verified': hasRecord,
          if (cleanDetails.isNotEmpty) 'request_details': cleanDetails,
          'parish_id': parishId,
          'status': 'pending',
          'requested_at': FieldValue.serverTimestamp(),
          'created_at': FieldValue.serverTimestamp(),
          'created_by_uid': uid,
          'notification_sent': false,
        })
        .timeout(
          _timeout,
          onTimeout: () => throw TimeoutException('Create request timed out'),
        );

    try {
      if (chapel == VerificationStatus.pending) {
        final who = submitted.isNotEmpty ? submitted : requesterName;
        await _notifications.notifyChapelPresidents(
          barangay: barangay,
          title: 'New certificate request to verify',
          body:
              '$who requested a ${certificateTypeLabel(requestType)} '
              'certificate${submitted.isNotEmpty ? ' for $requesterName' : ''}. '
              'Please confirm they are from Barangay $barangay.',
          resourceType: 'request',
          resourceId: docRef.id,
        );
      } else {
        await _notifications.notifyStaffOnNewRequest(
          requestId: docRef.id,
          requesterName: requesterName,
          requestType: requestType,
          createdByUid: uid,
        );
      }
    } catch (_) {}
  }

  // ==================== CHAPEL PRESIDENT VERIFICATION ====================

  static const chapelStatusField = 'chapel_status';
  static const chapelNoteField = 'chapel_note';

  /// The Chapel President's decision on a request ([VerificationStatus]).
  static String chapelStatus(Map<String, dynamic> request) =>
      VerificationStatus.parse(request[chapelStatusField]);

  static String chapelNote(Map<String, dynamic> request) =>
      (request[chapelNoteField] ?? '').toString().trim();

  /// Parishioner-facing status label, taking the Chapel President step
  /// into account.
  static String? chapelStatusLabel(Map<String, dynamic> request) {
    switch (chapelStatus(request)) {
      case VerificationStatus.pending:
        return 'Waiting for Chapel President';
      case VerificationStatus.returned:
        return 'Returned by Chapel President';
      default:
        return null;
    }
  }

  static String? chapelStatusHint(Map<String, dynamic> request) {
    final status = (request['status'] ?? '').toString().toLowerCase();
    if (status == 'cancelled' || status == 'canceled') return null;
    switch (chapelStatus(request)) {
      case VerificationStatus.pending:
        return 'The Chapel President of your barangay first confirms your '
            'request. It then goes to the parish office, and you will be '
            'notified at each step.';
      case VerificationStatus.returned:
        final note = chapelNote(request);
        return 'The Chapel President returned this request'
            '${note.isEmpty ? '.' : ': $note'} Please contact your Chapel '
            'President, or submit a new request.';
      default:
        return null;
    }
  }

  /// The requester's barangay: from their profile, else their household.
  Future<String> _requesterBarangay(String uid) async {
    try {
      final user = await _db.collection('users').doc(uid).get();
      final data = user.data() ?? const {};
      final fromProfile = (data['barangay'] ?? '').toString().trim();
      if (fromProfile.isNotEmpty) return fromProfile;
      final householdId = (data['linkedHouseholdId'] ?? '').toString();
      if (householdId.isNotEmpty) {
        final h = await _db.collection('households').doc(householdId).get();
        return (h.data()?['barangay'] ?? '').toString().trim();
      }
    } catch (_) {}
    return '';
  }

  /// Live requests waiting for the Chapel President in [barangays].
  Stream<List<Map<String, dynamic>>> watchChapelPending(
    List<String> barangays,
  ) {
    if (barangays.isEmpty) return Stream.value(const []);
    final streams = [
      for (final b in barangays)
        _db
            .collection('requests')
            .where('barangay', isEqualTo: b)
            .where(chapelStatusField, isEqualTo: VerificationStatus.pending)
            .snapshots(),
    ];
    return Rx.combineLatestList(streams).map((snaps) {
      final rows = <Map<String, dynamic>>[
        for (final snap in snaps)
          for (final doc in snap.docs)
            if ((doc.data()['status'] ?? 'pending') == 'pending')
              {...doc.data(), 'request_id': doc.id},
      ];
      DateTime at(Map<String, dynamic> r) {
        final v = r['requested_at'] ?? r['created_at'];
        return v is Timestamp ? v.toDate() : DateTime(2100);
      }

      rows.sort((a, b) => at(a).compareTo(at(b)));
      return rows;
    });
  }

  Map<String, dynamic> _chapelDecision(String status, String? note) => {
    chapelStatusField: status,
    chapelNoteField: (note ?? '').trim().isEmpty
        ? FieldValue.delete()
        : note!.trim(),
    'chapel_verified_by': _requireUid(),
    'chapel_verified_at': FieldValue.serverTimestamp(),
  };

  /// Chapel President confirms the requester; the parish office then
  /// sees the request and is notified.
  Future<void> chapelVerify(Map<String, dynamic> request) async {
    final id = request['request_id'].toString();
    await _db
        .collection('requests')
        .doc(id)
        .update(_chapelDecision(VerificationStatus.verified, null));
    final type = (request['request_type'] ?? '').toString();
    final name = personOnCertificate(request);
    try {
      await _notifications.notifyStaffOnNewRequest(
        requestId: id,
        requesterName: name,
        requestType: type,
      );
    } catch (_) {}
    await _notifyRequesterOfChapel(
      request,
      title: 'Request confirmed by your Chapel President',
      body:
          'Your Chapel President confirmed your '
          '${certificateTypeLabel(type)} certificate request. It is now with '
          'the parish office.',
    );
  }

  /// Chapel President returns the request with a [reason].
  Future<void> chapelReturn(Map<String, dynamic> request, String reason) async {
    final id = request['request_id'].toString();
    await _db
        .collection('requests')
        .doc(id)
        .update(_chapelDecision(VerificationStatus.returned, reason));
    final type = (request['request_type'] ?? '').toString();
    await _notifyRequesterOfChapel(
      request,
      title: 'Request returned by your Chapel President',
      body:
          'Your Chapel President returned your ${certificateTypeLabel(type)} '
          'certificate request: ${reason.trim()}',
    );
  }

  Future<void> _notifyRequesterOfChapel(
    Map<String, dynamic> request, {
    required String title,
    required String body,
  }) async {
    final owner = (request['created_by_uid'] ?? '').toString();
    if (owner.isEmpty) return;
    final id = request['request_id'].toString();
    try {
      await _notifications.notifyUser(
        userId: owner,
        title: title,
        body: body,
        type: 'household_verification_result',
        route: '/user/requests/$id',
        resourceId: id,
      );
    } catch (_) {}
  }

  static String personOnCertificate(Map<String, dynamic> request) {
    return (request['certificate_for_name'] ?? request['requester_name'] ?? '')
        .toString()
        .trim();
  }

  /// True when the request was typed in by hand (no linked register record).
  static bool needsRecordCheck(Map<String, dynamic> request) {
    if (request['record_verified'] == false) return true;
    final id = (request['record_id'] ?? '').toString().trim();
    return id.isEmpty && request['request_details'] != null;
  }

  /// Human labels for the typed-in details, in display order.
  static List<MapEntry<String, String>> detailLines(Map<String, dynamic> request) {
    final d = request['request_details'];
    if (d is! Map) return const [];
    const labels = {
      'full_name': 'Full name',
      'sacrament_date': 'Date of sacrament',
      'birth_date': 'Date of birth',
      'father_name': "Father's name",
      'mother_name': "Mother's maiden name",
      'parish': 'Parish / church',
      'notes': 'Notes',
    };
    return [
      for (final k in labels.keys)
        if ((d[k] ?? '').toString().trim().isNotEmpty)
          MapEntry(labels[k]!, d[k].toString().trim()),
    ];
  }

  /// Message staff wrote when changing the status (e.g. rejection reason).
  static String statusNote(Map<String, dynamic> request) {
    return (request['status_note'] ?? '').toString().trim();
  }

  static String submittedByName(Map<String, dynamic> request) {
    return (request['submitted_by_name'] ?? '').toString().trim();
  }

  static String certificateTypeLabel(String requestType) {
    switch (requestType.trim().toLowerCase()) {
      case 'baptism':
        return 'Baptism';
      case 'marriage':
        return 'Marriage';
      case 'confirmation':
        return 'Confirmation';
      case 'death':
      case 'funeral':
        return 'Death / Funeral';
      default:
        if (requestType.trim().isEmpty) return 'Certificate';
        return requestType[0].toUpperCase() +
            requestType.substring(1).toLowerCase();
    }
  }

  static ({String title, String body}) notificationForStatus({
    required String status,
    required String typeLabel,
    String requesterName = '',
    String note = '',
    double? amount,
  }) {
    final name = requesterName.trim();
    final message = note.trim();
    final greeting = name.isNotEmpty ? 'Hi $name, ' : '';

    final fee = (amount != null && amount > 0)
        ? '₱${amount == amount.roundToDouble() ? amount.toStringAsFixed(0) : amount.toStringAsFixed(2)} '
        : '';

    switch (status.trim().toLowerCase()) {
      case 'pending_payment':
        return (
          title: 'Ready for payment',
          body:
              '${greeting}your $typeLabel certificate request has been approved '
              'and is ready for payment. Please pay the ${fee}certificate fee '
              'at the parish office. We will prepare your certificate once '
              'payment is received.',
        );
      case 'paid':
        return (
          title: 'Payment received',
          body: fee.isNotEmpty
              ? '${greeting}we received your ${fee}payment for your $typeLabel '
                    'certificate. Your certificate is now being prepared for '
                    'printing.'
              : '${greeting}your $typeLabel certificate request has been '
                    'approved. Your certificate is now being prepared for '
                    'printing.',
        );
      case 'printing':
        return (
          title: 'Certificate being printed',
          body:
              '${greeting}your $typeLabel certificate is being printed. We will '
              'notify you when it is ready for release.',
        );
      case 'approved':
        return (
          title: 'Certificate request approved',
          body:
              '${greeting}your $typeLabel certificate request has been approved. '
              'Open My Requests in the app for details.',
        );
      case 'verified':
        return (
          title: 'Certificate request verified',
          body:
              '${greeting}the parish office has verified your $typeLabel '
              'certificate request against the parish register. It is now '
              'awaiting approval; we will notify you again once it is approved.',
        );
      case 'rejected':
        return (
          title: 'Certificate request update',
          body:
              '${greeting}your $typeLabel certificate request was not approved. '
              '${message.isNotEmpty ? 'Message from the parish office: "$message". ' : ''}'
              'Please contact the parish office for assistance.',
        );
      case 'ready':
        return (
          title: 'Your certificate is ready for release',
          body:
              '${greeting}your $typeLabel certificate is ready for pickup. '
              'Please visit the parish office during office hours.',
        );
      case 'completed':
        return (
          title: 'Certificate released',
          body:
              '${greeting}your $typeLabel certificate has been released. '
              'Your request is now completed. Thank you!',
        );
      default:
        return (
          title: 'Certificate request updated',
          body:
              '${greeting}your $typeLabel certificate request status is now: $status.',
        );
    }
  }

  Future<void> _notifyRequestStatusChange({
    required String userId,
    required String requestId,
    required String status,
    required String requestType,
    required String certificateForName,
    String? submittedByName,
    String note = '',
    double? amount,
  }) async {
    final typeLabel = certificateTypeLabel(requestType);
    final greetName = (submittedByName != null && submittedByName.isNotEmpty)
        ? submittedByName
        : certificateForName;
    final copy = notificationForStatus(
      status: status,
      typeLabel: typeLabel,
      requesterName: greetName,
      note: note,
      amount: amount,
    );
    try {
      await _notifications.createSystemNotification(
        title: copy.title,
        body: copy.body,
        userId: userId,
        type: 'request',
        route: '/user/requests/$requestId',
        resourceId: requestId,
      );
    } catch (_) {}
  }

  /// Staff/admin status change. Approval (`approved`) needs a verified
  /// request and lands on `pending_payment` (the fee goes to Finance as
  /// Pending for Payment), or straight on `paid` when the certificate type
  /// has no fee. After payment, staff move it through printing → ready →
  /// completed ([RequestStatus.canStaffMove]).
  Future<void> updateStatus(
    String requestId, {
    required String status,
    bool? notificationSent,
    String? parishId,
    String? note,
  }) async {
    final canManage = await _canManageRequests();
    if (!canManage) {
      throw Exception('Staff access required');
    }

    final docRef = _db.collection('requests').doc(requestId);
    final before = await docRef.get().timeout(
      _timeout,
      onTimeout: () => throw TimeoutException('Load request timed out'),
    );
    final beforeData = before.data() ?? {};
    final previousStatus = RequestStatus.normalize(beforeData['status']);
    var newStatus = RequestStatus.normalize(status);
    final ownerUid = (beforeData['created_by_uid'] ?? '').toString();
    final approving = newStatus == RequestStatus.approved;
    if (approving && previousStatus != RequestStatus.verified) {
      throw Exception(
        'Verify the request against the parish register before approving it.',
      );
    }
    const workflowSteps = {
      RequestStatus.printing,
      RequestStatus.ready,
      RequestStatus.completed,
    };
    if (workflowSteps.contains(newStatus) &&
        !RequestStatus.canStaffMove(previousStatus, newStatus)) {
      throw Exception(_blockedStepMessage(previousStatus, newStatus));
    }
    if (newStatus == RequestStatus.paid ||
        newStatus == RequestStatus.pendingPayment) {
      throw Exception('Payment is recorded by Finance on Certificate Fees.');
    }

    // Approval puts the certificate fee in Finance (Certificate Fees) as
    // Pending for Payment, written together with the status so neither can
    // land without the other. `fee_donation_id` on the request stops a
    // second entry if the request is ever approved again.
    Map<String, dynamic>? feeEntry;
    DocumentReference<Map<String, dynamic>>? feeRef;
    double? feeAmount;
    if (approving) {
      final existingFee = (beforeData['fee_donation_id'] ?? '').toString();
      if (existingFee.isEmpty) {
        final fees = await CertificateFeeRepository().getFees();
        feeEntry = certificateFeeEntry(
          requestId: requestId,
          request: beforeData,
          fees: fees,
          recordedByUid: _requireUid(),
        );
      }
      if (feeEntry != null) {
        feeRef = _db.collection('donations').doc();
        feeAmount = (feeEntry['amount'] as num).toDouble();
        newStatus = RequestStatus.pendingPayment;
      } else if (existingFee.isNotEmpty) {
        newStatus = RequestStatus.pendingPayment;
      } else {
        // No fee for this certificate type: nothing to pay.
        newStatus = RequestStatus.paid;
      }
    }

    final patch = <String, dynamic>{
      'status': newStatus,
      'processed_at': FieldValue.serverTimestamp(),
      'processed_by': _requireUid(),
      'updated_at': FieldValue.serverTimestamp(),
      if (approving) 'approved_at': FieldValue.serverTimestamp(),
      if (newStatus == RequestStatus.printing)
        'printed_at': FieldValue.serverTimestamp(),
      if (newStatus == RequestStatus.ready)
        'ready_at': FieldValue.serverTimestamp(),
      if (newStatus == RequestStatus.completed)
        'released_at': FieldValue.serverTimestamp(),
      if (newStatus == RequestStatus.rejected && previousStatus != newStatus)
        'rejected_at': FieldValue.serverTimestamp(),
    };
    if (feeRef != null) {
      patch['fee_donation_id'] = feeRef.id;
      patch['fee_amount'] = feeAmount;
    }
    if (parishId != null) {
      patch['parish_id'] = parishId;
    }
    final cleanNote = (note ?? '').trim();
    if (cleanNote.isNotEmpty) {
      patch['status_note'] = cleanNote;
    } else if (newStatus != previousStatus) {
      // A note belongs to the status it was written for.
      patch['status_note'] = FieldValue.delete();
    }

    final shouldNotify = ownerUid.isNotEmpty &&
        newStatus != previousStatus &&
        notifiesParishioner(newStatus);
    if (shouldNotify) {
      patch['notification_sent'] = true;
    } else if (notificationSent != null) {
      patch['notification_sent'] = notificationSent;
    }

    final batch = _db.batch();
    batch.set(docRef, patch, SetOptions(merge: true));
    if (feeRef != null) batch.set(feeRef, feeEntry!);
    await batch.commit().timeout(
      _timeout,
      onTimeout: () => throw TimeoutException('Update request timed out'),
    );

    if (feeRef != null) {
      try {
        await _notifications.notifyFinanceOnCertificateFee(
          donationId: feeRef.id,
          payerName: (feeEntry!['donor_name'] ?? 'Requester').toString(),
          amount: feeAmount!,
          certificateType: feeEntry['certificate_type']?.toString(),
          awaitingPayment: true,
        );
      } catch (_) {}
    }

    if (shouldNotify) {
      final submitted = RequestsRepository.submittedByName(beforeData);
      await _notifyRequestStatusChange(
        userId: ownerUid,
        requestId: requestId,
        status: newStatus,
        requestType: (beforeData['request_type'] ?? 'certificate').toString(),
        certificateForName: personOnCertificate(beforeData),
        submittedByName: submitted.isNotEmpty ? submitted : null,
        note: cleanNote,
        amount: feeAmount ?? (beforeData['fee_amount'] as num?)?.toDouble(),
      );
    }
  }

  /// Guidance shown to the parishioner on My Requests for the request's
  /// current status, or null when there is nothing to add.
  static String? parishionerGuidance(Map<String, dynamic> request) {
    final s = RequestStatus.normalize(request['status']);
    if (s == RequestStatus.pending) {
      return 'Your request is being checked against the parish register. '
          'You will be notified when it is verified, and again when it is '
          'approved or if the parish needs more information.';
    }
    const explained = {
      RequestStatus.verified,
      RequestStatus.approved,
      RequestStatus.pendingPayment,
      RequestStatus.paid,
      RequestStatus.printing,
      RequestStatus.ready,
      RequestStatus.completed,
      RequestStatus.rejected,
    };
    if (!explained.contains(s)) return null;
    final submitted = submittedByName(request);
    return notificationForStatus(
      status: s,
      typeLabel: certificateTypeLabel(
        (request['request_type'] ?? 'certificate').toString(),
      ),
      requesterName: submitted.isNotEmpty
          ? submitted
          : (request['requester_name'] ?? '').toString(),
      amount: (request['fee_amount'] as num?)?.toDouble(),
    ).body;
  }

  /// Statuses the parishioner hears about. Printing is an office step.
  static bool notifiesParishioner(String status) =>
      RequestStatus.normalize(status) != RequestStatus.printing;

  static String _blockedStepMessage(String from, String to) {
    switch (from) {
      case RequestStatus.pendingPayment:
        return 'This request is still waiting for payment. Finance marks it '
            'as Payment Received on Certificate Fees.';
      case RequestStatus.pending:
      case RequestStatus.verified:
        return 'Approve the request first.';
      default:
        final label = to == RequestStatus.printing
            ? 'printed'
            : to == RequestStatus.ready
            ? 'marked ready for release'
            : 'marked released';
        return 'This request can\'t be $label from its current status.';
    }
  }

  /// Finance: the parishioner paid this certificate fee at the counter.
  /// Marks the fee Payment Received (from now on it counts as collected,
  /// dated today), moves the request to `paid` (ready for printing), and
  /// notifies the parishioner.
  Future<void> recordCertificatePayment(
    String donationId, {
    String method = 'cash',
  }) async {
    final uid = _requireUid();
    final feeRef = _db.collection('donations').doc(donationId);
    final feeSnap = await feeRef.get().timeout(
      _timeout,
      onTimeout: () => throw TimeoutException('Load fee timed out'),
    );
    final fee = feeSnap.data();
    if (fee == null) throw Exception('Certificate fee not found.');
    if (!FeePaymentStatus.isAwaitingPayment(fee)) {
      throw Exception('This fee is already marked as Payment Received.');
    }

    final batch = _db.batch();
    batch.update(feeRef, paymentReceivedPatch(fee, method: method, byUid: uid));
    final requestId = (fee['request_id'] ?? '').toString();
    if (requestId.isNotEmpty) {
      batch.update(_db.collection('requests').doc(requestId), {
        'status': RequestStatus.paid,
        'paid_at': FieldValue.serverTimestamp(),
        'payment_received_by': uid,
        'updated_at': FieldValue.serverTimestamp(),
      });
    }
    await batch.commit().timeout(
      _timeout,
      onTimeout: () => throw TimeoutException('Record payment timed out'),
    );

    final ownerUid = (fee['requester_uid'] ?? '').toString();
    if (requestId.isNotEmpty && ownerUid.isNotEmpty) {
      final payer = (fee['donor_name'] ?? '').toString().trim();
      await _notifyRequestStatusChange(
        userId: ownerUid,
        requestId: requestId,
        status: RequestStatus.paid,
        requestType: (fee['request_type'] ?? fee['certificate_type'] ?? '')
            .toString(),
        certificateForName: (fee['certificate_for_name'] ?? '').toString(),
        submittedByName: payer.isNotEmpty ? payer : null,
        amount: (fee['amount'] as num?)?.toDouble(),
      );
    }
  }

  /// Fields written to a certificate fee when Finance receives the payment.
  /// `created_at` becomes the payment time so date filters and reports put
  /// the fee on the day it was collected; the approval time is kept in
  /// `approved_at`.
  static Map<String, dynamic> paymentReceivedPatch(
    Map<String, dynamic> fee, {
    required String method,
    required String byUid,
  }) {
    final cleanMethod = method.trim().isEmpty ? 'cash' : method.trim();
    return {
      FeePaymentStatus.field: FeePaymentStatus.paid,
      'method': cleanMethod,
      'paid_at': FieldValue.serverTimestamp(),
      'payment_received_by': byUid,
      if (fee['approved_at'] == null && fee['created_at'] != null)
        'approved_at': fee['created_at'],
      'created_at': FieldValue.serverTimestamp(),
      'updated_at': FieldValue.serverTimestamp(),
    };
  }

  /// Key in `settings/certificate_fees` for a request type, or null when
  /// that type has no fee.
  static String? feeKeyForRequestType(String requestType) {
    switch (requestType.trim().toLowerCase()) {
      case 'baptism':
        return 'Baptism';
      case 'marriage':
        return 'Marriage';
      case 'confirmation':
        return 'Confirmation';
      case 'death':
      case 'funeral':
        return 'Death';
      case 'good_moral':
        return 'Good Moral';
      case 'no_record':
        return 'No Record';
      default:
        return null;
    }
  }

  /// The `donations` entry Finance sees for an approved request's fee, or
  /// null when the certificate type has no fee set. It starts Pending for
  /// Payment (not counted as collected until Finance marks it received) and
  /// keeps the request id and requester so it can be traced back.
  static Map<String, dynamic>? certificateFeeEntry({
    required String requestId,
    required Map<String, dynamic> request,
    required Map<String, double> fees,
    required String recordedByUid,
  }) {
    final key = feeKeyForRequestType((request['request_type'] ?? '').toString());
    if (key == null) return null;
    final amount = fees[key];
    if (amount == null || amount <= 0) return null;
    final submitted = submittedByName(request);
    final payer = submitted.isNotEmpty
        ? submitted
        : (request['requester_name'] ?? '').toString().trim();
    final certificateFor = personOnCertificate(request);
    return {
      'amount': amount,
      'method': 'cash',
      'campaign': 'certificate',
      'certificate_type': key,
      'donor_name': payer.isNotEmpty ? payer : null,
      'certificate_for_name': certificateFor.isNotEmpty ? certificateFor : null,
      'anonymous': false,
      'donor_id': recordedByUid,
      'reconciled': false,
      'online': false,
      'source': 'certificate_request',
      'request_id': requestId,
      'request_type': (request['request_type'] ?? '').toString(),
      'requester_uid': (request['created_by_uid'] ?? '').toString(),
      FeePaymentStatus.field: FeePaymentStatus.pendingPayment,
      'created_at': FieldValue.serverTimestamp(),
      'approved_at': FieldValue.serverTimestamp(),
    };
  }

  /// Staff/admin: marks a pending request as checked against the parish
  /// register. Approval is only possible after this step.
  Future<void> verify(
    String requestId, {
    required String recordId,
    required String recordName,
    DateTime? recordDate,
    required Map<String, bool> checks,
    String? note,
  }) async {
    final canManage = await _canManageRequests();
    if (!canManage) {
      throw Exception('Staff access required');
    }
    if (recordId.trim().isEmpty) {
      throw Exception('Link the parish register record first.');
    }
    if (checks.values.any((v) => v != true)) {
      throw Exception('Complete every check before verifying.');
    }

    final docRef = _db.collection('requests').doc(requestId);
    final before = await docRef.get().timeout(
      _timeout,
      onTimeout: () => throw TimeoutException('Load request timed out'),
    );
    final beforeData = before.data() ?? {};
    final previousStatus =
        (beforeData['status'] ?? 'pending').toString().trim().toLowerCase();
    if (previousStatus != 'pending') {
      throw Exception('Only pending requests can be verified.');
    }

    final user = FirebaseAuth.instance.currentUser;
    final verifierName = (user?.displayName ?? '').trim().isNotEmpty
        ? user!.displayName!.trim()
        : (user?.email ?? 'Parish office');
    final cleanNote = (note ?? '').trim();

    await docRef.set({
      'status': 'verified',
      'record_id': recordId,
      'record_verified': true,
      'verification': {
        'verified_by': _requireUid(),
        'verified_by_name': verifierName,
        'verified_at': FieldValue.serverTimestamp(),
        'checks': checks,
        'record_id': recordId,
        'record_name': recordName,
        if (recordDate != null) 'record_date': Timestamp.fromDate(recordDate),
        if (cleanNote.isNotEmpty) 'note': cleanNote,
      },
      'updated_at': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true)).timeout(
      _timeout,
      onTimeout: () => throw TimeoutException('Verify request timed out'),
    );

    final ownerUid = (beforeData['created_by_uid'] ?? '').toString();
    if (ownerUid.isNotEmpty) {
      final submitted = submittedByName(beforeData);
      await _notifyRequestStatusChange(
        userId: ownerUid,
        requestId: requestId,
        status: 'verified',
        requestType: (beforeData['request_type'] ?? 'certificate').toString(),
        certificateForName: personOnCertificate(beforeData),
        submittedByName: submitted.isNotEmpty ? submitted : null,
      );
    }
  }

  /// Who verified the request and when, for display ("Verified by Ana · Oct 12").
  static String verificationSummary(Map<String, dynamic> request) {
    final v = request['verification'];
    if (v is! Map) return '';
    final by = (v['verified_by_name'] ?? '').toString().trim();
    final at = v['verified_at'];
    DateTime? when;
    if (at is Timestamp) when = at.toDate();
    if (at is DateTime) when = at;
    if (at is String) when = DateTime.tryParse(at);
    final date = when == null
        ? ''
        : '${_monthAbbr[when.month - 1]} ${when.day}, ${when.year}';
    final parts = [
      if (by.isNotEmpty) 'Verified by $by' else 'Verified',
      if (date.isNotEmpty) date,
    ];
    return parts.join(' · ');
  }

  static const _monthAbbr = [
    'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
    'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
  ];

  Future<void> delete(String requestId) async {
    final canManage = await _canManageRequests();
    if (!canManage) {
      throw Exception('Staff access required');
    }

    await _db
        .collection('requests')
        .doc(requestId)
        .delete()
        .timeout(
          _timeout,
          onTimeout: () => throw TimeoutException('Delete request timed out'),
        );
  }
}
