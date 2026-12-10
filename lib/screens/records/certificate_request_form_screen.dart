import 'dart:convert';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import 'package:go_router/go_router.dart';

import '../../models/record.dart';
import '../../providers/finance_providers.dart';
import '../../providers/records_provider.dart';
import '../../providers/user_providers.dart';
import '../../services/requests_repository.dart';
import '../../services/user_sacraments_repository.dart';

/// Staff-facing certificate request form.
///
/// Creates a ParishRecord with notes JSON containing:
/// {
///   "requestType": "certificate_request",
///   "recordType": "Baptism" | "Marriage" | "Confirmation" | "Death" | "Parish Certification",
///   "requestId": "REQ-000001",
///   "request": { ... template-specific fields ... },
///   "attachmentsChecklist": { ... },
///   "signatureImagePath": "...", // optional
///   "submittedAt": "ISO8601..."
/// }
class CertificateRequestFormScreen extends ConsumerStatefulWidget {
  final String? initialRecordType;
  final bool userMode;

  const CertificateRequestFormScreen({
    super.key,
    this.initialRecordType,
    this.userMode = false,
  });

  @override
  ConsumerState<CertificateRequestFormScreen> createState() =>
      _CertificateRequestFormScreenState();
}

class _CertificateRequestFormScreenState
    extends ConsumerState<CertificateRequestFormScreen> {
  final _formKey = GlobalKey<FormState>();

  bool _isSaving = false;

  // Common
  String _recordType = 'Baptism';
  final _purposeCtrl = TextEditingController();
  final _contactCtrl = TextEditingController();
  final _emailCtrl = TextEditingController();
  DateTime? _preferredPickupDate;

  // Auto-generated request ID
  String? _requestId;

  /// Parishioner flow: who is submitting the request.
  final _userSubmittedByNameCtrl = TextEditingController();

  /// Parishioner flow: selected linked sacrament record (required).
  String? _selectedLinkedStubKey;
  Map<String, dynamic>? _selectedLinkedStub;

  // Manual request (no linked register record): the parishioner types the
  // details and staff look the record up before approving.
  bool _manualEntry = false;
  final _manualNameCtrl = TextEditingController();
  final _manualSacramentDateCtrl = TextEditingController();
  final _manualBirthDateCtrl = TextEditingController();
  final _manualFatherCtrl = TextEditingController();
  final _manualMotherCtrl = TextEditingController();
  final _manualParishCtrl = TextEditingController();
  final _manualNotesCtrl = TextEditingController();

  // Baptism fields
  final _baptismChildNameCtrl = TextEditingController();
  DateTime? _baptismDob;
  final _baptismPlaceOfBirthCtrl = TextEditingController();
  String _baptismGender = 'Male';
  final _baptismFatherCtrl = TextEditingController();
  final _baptismMotherCtrl = TextEditingController();
  final _baptismAddressCtrl = TextEditingController();
  DateTime? _baptismDateOfBaptism;
  final _baptismOfficiantCtrl = TextEditingController();

  // Marriage fields
  final _marriageGroomNameCtrl = TextEditingController();
  final _marriageBrideNameCtrl = TextEditingController();
  DateTime? _marriageDate;
  final _marriagePlaceCtrl = TextEditingController(
    text: 'Holy Rosary Parish – Oroquieta City',
  );
  final _marriageOfficiantCtrl = TextEditingController();
  final _marriageAddressCtrl = TextEditingController();

  // Confirmation fields
  final _confFullNameCtrl = TextEditingController();
  DateTime? _confDob;
  final _confAddressCtrl = TextEditingController();
  DateTime? _confDate;
  final _confPlaceCtrl = TextEditingController(
    text: 'Holy Rosary Parish – Oroquieta City',
  );
  final _confOfficiantCtrl = TextEditingController();
  final _confFatherCtrl = TextEditingController();
  final _confMotherCtrl = TextEditingController();
  final _confSponsorCtrl = TextEditingController();

  // Death / Funeral fields
  final _deathFullNameCtrl = TextEditingController();
  DateTime? _deathDob;
  DateTime? _deathDod;
  final _deathPlaceOfDeathCtrl = TextEditingController();
  final _deathCauseCtrl = TextEditingController();
  DateTime? _deathFuneralDate;
  final _deathFuneralVenueCtrl = TextEditingController(
    text: 'Holy Rosary Parish – Oroquieta City',
  );
  final _deathOfficiantCtrl = TextEditingController();
  final _deathRequestorNameCtrl = TextEditingController();
  final _deathRelationshipCtrl = TextEditingController();
  final _deathAddressCtrl = TextEditingController();

  // Parish Certification fields
  final _certFullNameCtrl = TextEditingController();
  final _certAddressCtrl = TextEditingController();
  String _certType = 'No Baptism Record';
  final _certOtherTypeCtrl = TextEditingController();

  // Attachments checklist state
  bool _attachment1 = false;
  bool _attachment2 = false;
  bool _attachment3 = false;

  // Signature image
  final ImagePicker _picker = ImagePicker();
  String? _signatureImagePath;

  @override
  void initState() {
    super.initState();
    final initial = widget.initialRecordType;
    if (initial != null && initial.isNotEmpty) {
      _recordType = initial;
    }
    if (widget.userMode) {
      const allowed = {'Baptism', 'Marriage', 'Death', 'Confirmation'};
      if (!allowed.contains(_recordType)) {
        _recordType = 'Baptism';
      }
      _preferredPickupDate = DateTime.now();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _prefillUserRequestorName();
      });
    }
    _initializeRequestId();
  }

  Future<void> _prefillUserRequestorName() async {
    if (!widget.userMode || _userSubmittedByNameCtrl.text.trim().isNotEmpty) {
      return;
    }
    final authName = FirebaseAuth.instance.currentUser?.displayName?.trim();
    if (authName != null && authName.isNotEmpty) {
      _userSubmittedByNameCtrl.text = authName;
      if (mounted) setState(() {});
      return;
    }
    try {
      final profile = await ref.read(userProfileRepositoryProvider).getMyProfile();
      final fromProfile = (profile['displayName'] ?? profile['fullName'] ?? '')
          .toString()
          .trim();
      if (fromProfile.isNotEmpty) {
        _userSubmittedByNameCtrl.text = fromProfile;
        if (mounted) setState(() {});
      }
    } catch (_) {}
  }

  Future<void> _initializeRequestId() async {
    // Simple local auto-increment based on existing certificate_request records in memory
    // We look at notes.requestId or metadata.requestId if present.
    final records = ref.read(recordsProvider);
    int maxNumeric = 0;
    final regex = RegExp(r'(?:REQ-)?(\d+)');

    for (final r in records) {
      if (r.notes == null || r.notes!.isEmpty) continue;
      try {
        final decoded = json.decode(r.notes!);
        if (decoded is! Map<String, dynamic>) continue;
        final type =
            (decoded['requestType'] as String?) ??
            (decoded['request_type'] as String?);
        if (type != 'certificate_request') continue;
        final meta = decoded['metadata'] as Map<String, dynamic>?;
        final fromRoot = decoded['requestId']?.toString();
        final fromMeta = meta?['requestId']?.toString();
        final idStr = fromMeta?.isNotEmpty == true ? fromMeta : fromRoot;
        if (idStr == null || idStr.isEmpty) continue;
        final match = regex.firstMatch(idStr);
        if (match == null) continue;
        final num = int.tryParse(match.group(1)!);
        if (num != null && num > maxNumeric) {
          maxNumeric = num;
        }
      } catch (_) {}
    }

    final next = maxNumeric + 1;
    setState(() {
      _requestId = 'REQ-${next.toString().padLeft(6, '0')}';
    });
  }

  @override
  void dispose() {
    for (final c in [
      _manualNameCtrl,
      _manualSacramentDateCtrl,
      _manualBirthDateCtrl,
      _manualFatherCtrl,
      _manualMotherCtrl,
      _manualParishCtrl,
      _manualNotesCtrl,
    ]) {
      c.dispose();
    }
    _purposeCtrl.dispose();
    _contactCtrl.dispose();
    _emailCtrl.dispose();
    _userSubmittedByNameCtrl.dispose();
    _baptismChildNameCtrl.dispose();
    _baptismPlaceOfBirthCtrl.dispose();
    _baptismFatherCtrl.dispose();
    _baptismMotherCtrl.dispose();
    _baptismAddressCtrl.dispose();
    _baptismOfficiantCtrl.dispose();
    _marriageGroomNameCtrl.dispose();
    _marriageBrideNameCtrl.dispose();
    _marriagePlaceCtrl.dispose();
    _marriageOfficiantCtrl.dispose();
    _marriageAddressCtrl.dispose();
    _confFullNameCtrl.dispose();
    _confAddressCtrl.dispose();
    _confPlaceCtrl.dispose();
    _confOfficiantCtrl.dispose();
    _confFatherCtrl.dispose();
    _confMotherCtrl.dispose();
    _confSponsorCtrl.dispose();
    _deathFullNameCtrl.dispose();
    _deathPlaceOfDeathCtrl.dispose();
    _deathCauseCtrl.dispose();
    _deathFuneralVenueCtrl.dispose();
    _deathOfficiantCtrl.dispose();
    _deathRequestorNameCtrl.dispose();
    _deathRelationshipCtrl.dispose();
    _deathAddressCtrl.dispose();
    _certFullNameCtrl.dispose();
    _certAddressCtrl.dispose();
    _certOtherTypeCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickDate(
    BuildContext context,
    void Function(DateTime) set, {
    DateTime? initial,
  }) async {
    final picked = await showDatePicker(
      context: context,
      initialDate: initial ?? DateTime.now(),
      firstDate: DateTime(1900),
      lastDate: DateTime(2100),
    );
    if (picked != null) set(picked);
  }

  Future<void> _pickSignatureImage() async {
    final file = await _picker.pickImage(source: ImageSource.gallery);
    if (file != null) {
      setState(() {
        _signatureImagePath = file.path;
      });
    }
  }

  Map<String, dynamic> _buildRequestBody() {
    final df = DateFormat('yyyy-MM-dd');
    final nowIso = DateTime.now().toIso8601String();

    Map<String, dynamic> specific = {};

    switch (_recordType) {
      case 'Baptism':
        specific = {
          'childName': _baptismChildNameCtrl.text.trim(),
          'dateOfBirth': _baptismDob == null ? null : df.format(_baptismDob!),
          'placeOfBirth': _baptismPlaceOfBirthCtrl.text.trim(),
          'gender': _baptismGender,
          'fatherName': _baptismFatherCtrl.text.trim(),
          'motherName': _baptismMotherCtrl.text.trim(),
          'address': _baptismAddressCtrl.text.trim(),
          'dateOfBaptism': _baptismDateOfBaptism == null
              ? null
              : df.format(_baptismDateOfBaptism!),
          'officiatingPriest': _baptismOfficiantCtrl.text.trim(),
        };
        break;
      case 'Marriage':
        specific = {
          'groomName': _marriageGroomNameCtrl.text.trim(),
          'brideName': _marriageBrideNameCtrl.text.trim(),
          'dateOfMarriage': _marriageDate == null
              ? null
              : df.format(_marriageDate!),
          'placeOfMarriage': _marriagePlaceCtrl.text.trim(),
          'officiatingPriest': _marriageOfficiantCtrl.text.trim(),
          'address': _marriageAddressCtrl.text.trim(),
        };
        break;
      case 'Confirmation':
        specific = {
          'fullName': _confFullNameCtrl.text.trim(),
          'dateOfBirth': _confDob == null ? null : df.format(_confDob!),
          'address': _confAddressCtrl.text.trim(),
          'dateOfConfirmation': _confDate == null
              ? null
              : df.format(_confDate!),
          'placeOfConfirmation': _confPlaceCtrl.text.trim(),
          'confirmingPriestOrBishop': _confOfficiantCtrl.text.trim(),
          'fatherName': _confFatherCtrl.text.trim(),
          'motherName': _confMotherCtrl.text.trim(),
          'sponsor': _confSponsorCtrl.text.trim(),
        };
        break;
      case 'Death':
        specific = {
          'fullNameOfDeceased': _deathFullNameCtrl.text.trim(),
          'dateOfBirth': _deathDob == null ? null : df.format(_deathDob!),
          'dateOfDeath': _deathDod == null ? null : df.format(_deathDod!),
          'placeOfDeath': _deathPlaceOfDeathCtrl.text.trim(),
          'causeOfDeath': _deathCauseCtrl.text.trim(),
          'dateOfFuneralService': _deathFuneralDate == null
              ? null
              : df.format(_deathFuneralDate!),
          'funeralMassVenue': _deathFuneralVenueCtrl.text.trim(),
          'officiatingPriest': _deathOfficiantCtrl.text.trim(),
          'requestorName': _deathRequestorNameCtrl.text.trim(),
          'relationshipToDeceased': _deathRelationshipCtrl.text.trim(),
          'address': _deathAddressCtrl.text.trim(),
        };
        break;
      case 'Parish Certification':
        specific = {
          'fullName': _certFullNameCtrl.text.trim(),
          'address': _certAddressCtrl.text.trim(),
          'certificationType': _certType,
          'otherCertificationType': _certType == 'Others'
              ? _certOtherTypeCtrl.text.trim()
              : null,
        };
        break;
    }

    Map<String, dynamic> attachmentsChecklist;
    switch (_recordType) {
      case 'Baptism':
        attachmentsChecklist = {
          'psaBirthCertificate': _attachment1,
          'parentsId': _attachment2,
        };
        break;
      case 'Marriage':
        attachmentsChecklist = {
          'groomId': _attachment1,
          'brideId': _attachment2,
        };
        break;
      case 'Confirmation':
        attachmentsChecklist = {
          'baptismCertificate': _attachment1,
          'id': _attachment2,
        };
        break;
      case 'Death':
        attachmentsChecklist = {
          'psaDeathCertificate': _attachment1,
          'requestorId': _attachment2,
        };
        break;
      case 'Parish Certification':
      default:
        attachmentsChecklist = {
          'validId': _attachment1,
          'barangayClearance': _attachment2,
          'others': _attachment3,
        };
        break;
    }

    return {
      'requestType': 'certificate_request',
      'recordType': _recordType,
      'requestId': _requestId,
      'request': specific,
      'purpose': widget.userMode ? '' : _purposeCtrl.text.trim(),
      'contactNumber': widget.userMode ? '' : _contactCtrl.text.trim(),
      'email': widget.userMode ? '' : _emailCtrl.text.trim(),
      'preferredPickupDate': _preferredPickupDate == null
          ? null
          : df.format(_preferredPickupDate!),
      'attachmentsChecklist': widget.userMode ? {} : attachmentsChecklist,
      'signatureImagePath': widget.userMode ? null : _signatureImagePath,
      if (widget.userMode) ...{
        'submittedByName': _userSubmittedByNameCtrl.text.trim(),
        'certificateForName': _resolveDisplayName(),
      },
      'submittedAt': nowIso,
      'metadata': {'requestId': _requestId, 'submittedAt': nowIso},
    };
  }

  Future<void> _save() async {
    if (_isSaving) return;

    if (widget.userMode) {
      final stubs =
          await ref.read(householdLinkedSacramentStubsProvider.future);
      final typeKey = _mapRecordTypeToRequestType();
      final matching = stubs
          .where((s) => _stubTypeKey(s) == typeKey)
          .toList();

      // No linked record of this type, or the user chose to type details:
      // a manual request, validated by the form fields below.
      if (matching.isEmpty) _manualEntry = true;

      if (!_manualEntry && (_selectedLinkedStub == null ||
          _selectedLinkedStubKey == null ||
          !matching.any(
            (s) => UserSacramentsRepository.stubKey(s) == _selectedLinkedStubKey,
          ))) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Select a linked sacrament record for this certificate.'),
          ),
        );
        return;
      }
    }

    if (!(_formKey.currentState?.validate() ?? false)) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please complete required fields.')),
      );
      return;
    }

    setState(() => _isSaving = true);

    try {
      final body = _buildRequestBody();
      final name = _resolveDisplayName();
      final now = DateTime.now();

      if (!widget.userMode) {
        // Staff/Admin flow: also store a local record item used by admin list pages.
        ref
            .read(recordsProvider.notifier)
            .addRecord(RecordType.baptism, name, now, notes: json.encode(body));
      }

      final requestsRepo = RequestsRepository();
      final requestType = _mapRecordTypeToRequestType();
      final manual = widget.userMode && _manualEntry;
      final linkedRecordId = widget.userMode && !manual
          ? (_selectedLinkedStub?['id'] ?? '').toString().trim()
          : '';
      await requestsRepo.create(
        requestType: requestType,
        requesterName: name,
        submittedByName: widget.userMode
            ? _userSubmittedByNameCtrl.text.trim()
            : null,
        recordId: linkedRecordId.isNotEmpty ? linkedRecordId : null,
        details: manual ? _manualDetails() : null,
      );
      ref.invalidate(myRequestsProvider);
      ref.invalidate(myDashboardProvider);

      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(
        SnackBar(
          content: Text(
            manual
                ? 'Request submitted. The parish staff will find the record and update you.'
                : 'Request submitted.',
          ),
        ),
      );

      // Return to the previous screen if possible.
      if (Navigator.of(context).canPop()) {
        context.pop(true);
      } else {
        context.go(
          widget.userMode ? '/user/requests' : '/records/certificates',
        );
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Failed to submit request: $e')));
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  String _resolveDisplayName() {
    if (widget.userMode && _manualEntry) {
      return _manualNameCtrl.text.trim();
    }
    if (widget.userMode && _selectedLinkedStub != null) {
      return UserSacramentsRepository.stubCertificateName(_selectedLinkedStub!);
    }
    switch (_recordType) {
      case 'Baptism':
        return _baptismChildNameCtrl.text.trim();
      case 'Marriage':
        return '${_marriageGroomNameCtrl.text.trim()} & ${_marriageBrideNameCtrl.text.trim()}';
      case 'Confirmation':
        return _confFullNameCtrl.text.trim();
      case 'Death':
        return _deathFullNameCtrl.text.trim();
      case 'Parish Certification':
      default:
        return _certFullNameCtrl.text.trim();
    }
  }

  String _mapRecordTypeToRequestType() {
    switch (_recordType) {
      case 'Baptism':
        return 'baptism';
      case 'Marriage':
        return 'marriage';
      case 'Confirmation':
        return 'confirmation';
      case 'Death':
        return 'death';
      case 'Parish Certification':
        return 'parish_certification';
      default:
        return 'baptism';
    }
  }

  @override
  Widget build(BuildContext context) {
    // Parishioners are never blocked: with a linked record the request is one
    // tap; without one they type the details for staff to verify.
    return _buildForm(context);
  }

  Widget _buildForm(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final df = DateFormat('yMMMd');

    return Scaffold(
      backgroundColor: colorScheme.surfaceContainerLow,
      appBar: AppBar(
        title: const Text('New Request'),
        backgroundColor: Colors.transparent,
        elevation: 0,
        actions: widget.userMode
            ? null
            : [
                TextButton.icon(
                  onPressed: _isSaving ? null : _save,
                  icon: const Icon(Icons.send_outlined),
                  label: const Text('Submit'),
                ),
              ],
      ),
      floatingActionButton: widget.userMode
          ? FloatingActionButton.extended(
              onPressed: _isSaving ? null : _save,
              icon: _isSaving
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : const Icon(Icons.send_rounded),
              label: Text(_isSaving ? 'Submitting...' : 'Submit Request'),
              elevation: 4,
            )
          : null,
      body: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
        child: Center(
          child: Container(
            constraints: const BoxConstraints(maxWidth: 550),
            child: Card(
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(24),
                side: BorderSide(
                  color: colorScheme.outlineVariant.withValues(alpha: 0.5),
                ),
              ),
              child: Padding(
                padding: const EdgeInsets.all(32),
                child: Form(
                  key: _formKey,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(
                            Icons.assignment_add,
                            color: colorScheme.primary,
                            size: 28,
                          ),
                          const SizedBox(width: 12),
                          Text(
                            'Certificate Request',
                            style: Theme.of(context).textTheme.headlineSmall
                                ?.copyWith(
                                  fontWeight: FontWeight.bold,
                                  color: colorScheme.onSurface,
                                ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Text(
                        widget.userMode
                            ? 'Choose the certificate type, then select the parish record linked to your family member. If it is not linked yet, enter the details and the parish staff will find it in the register.'
                            : 'Please provide the full name for the certificate and select the sacrament type.',
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          color: colorScheme.onSurfaceVariant,
                        ),
                      ),
                      const Divider(height: 48),
                      if (widget.userMode) ...[
                        ..._buildUserModeCertificateFields(colorScheme),
                      ] else ...[
                        Text(
                          'SACRAMENT TYPE',
                          style: Theme.of(context)
                              .textTheme
                              .labelLarge
                              ?.copyWith(
                                fontWeight: FontWeight.bold,
                                color: colorScheme.primary,
                                letterSpacing: 1.2,
                              ),
                        ),
                        const SizedBox(height: 12),
                        _buildSacramentTypeDropdown(colorScheme),
                        const SizedBox(height: 24),
                        Text(
                          'RECIPIENT INFORMATION',
                          style: Theme.of(context)
                              .textTheme
                              .labelLarge
                              ?.copyWith(
                                fontWeight: FontWeight.bold,
                                color: colorScheme.primary,
                                letterSpacing: 1.2,
                              ),
                        ),
                        const SizedBox(height: 12),
                        _buildTypeSpecificSection(df, colorScheme),
                      ],
                      const SizedBox(height: 24),
                      Container(
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color: colorScheme.primaryContainer.withValues(
                            alpha: 0.2,
                          ),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: colorScheme.primaryContainer.withValues(
                              alpha: 0.5,
                            ),
                          ),
                        ),
                        child: Row(
                          children: [
                            Icon(
                              Icons.info_outline,
                              color: colorScheme.primary,
                              size: 20,
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Text(
                                'Your request will be processed immediately. You can track the status in "My Requests".',
                                style: Theme.of(context).textTheme.bodySmall
                                    ?.copyWith(
                                      color: colorScheme.onSurfaceVariant,
                                    ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (!widget.userMode) ...[
                        const SizedBox(height: 16),
                        TextFormField(
                          controller: _purposeCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Purpose of request',
                          ),
                          validator: (v) => (v == null || v.trim().isEmpty)
                              ? 'Please enter purpose'
                              : null,
                        ),
                        const SizedBox(height: 8),
                        TextFormField(
                          controller: _contactCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Contact number',
                          ),
                          keyboardType: TextInputType.phone,
                          validator: (v) => (v == null || v.trim().isEmpty)
                              ? 'Please enter contact number'
                              : null,
                        ),
                        const SizedBox(height: 8),
                        TextFormField(
                          controller: _emailCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Email address (optional)',
                          ),
                          keyboardType: TextInputType.emailAddress,
                          validator: (v) {
                            if (v == null || v.trim().isEmpty) return null;
                            final value = v.trim();
                            return value.contains('@')
                                ? null
                                : 'Enter a valid email address';
                          },
                        ),
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                'Preferred pick-up date: '
                                '${_preferredPickupDate == null ? 'Not set' : df.format(_preferredPickupDate!)}',
                              ),
                            ),
                            TextButton(
                              onPressed: () => _pickDate(
                                context,
                                (d) => setState(() => _preferredPickupDate = d),
                                initial: _preferredPickupDate ?? DateTime.now(),
                              ),
                              child: const Text('Pick date'),
                            ),
                          ],
                        ),
                        const SizedBox(height: 16),
                        Text(
                          'Attached Requirements',
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        const SizedBox(height: 8),
                        ..._buildAttachmentCheckboxes(),
                        const SizedBox(height: 16),
                        Text(
                          'Signature of Requestor',
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                _signatureImagePath == null
                                    ? 'No signature image selected'
                                    : _signatureImagePath!,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            const SizedBox(width: 8),
                            OutlinedButton.icon(
                              onPressed: _pickSignatureImage,
                              icon: const Icon(Icons.image_outlined),
                              label: const Text('Attach'),
                            ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _buildUserModeCertificateFields(ColorScheme colorScheme) {
    final stubsAsync = ref.watch(householdLinkedSacramentStubsProvider);

    return [
      Text(
        'NAME OF REQUESTOR',
        style: Theme.of(context).textTheme.labelLarge?.copyWith(
          fontWeight: FontWeight.bold,
          color: colorScheme.primary,
          letterSpacing: 1.2,
        ),
      ),
      const SizedBox(height: 8),
      Text(
        'Your name (the person submitting this request)',
        style: Theme.of(context).textTheme.bodySmall?.copyWith(
          color: colorScheme.onSurfaceVariant,
        ),
      ),
      const SizedBox(height: 12),
      TextFormField(
        controller: _userSubmittedByNameCtrl,
        decoration: InputDecoration(
          labelText: 'Name of requestor',
          hintText: 'e.g. Juan Dela Cruz',
          prefixIcon: const Icon(Icons.person_outline),
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
          filled: true,
          fillColor: colorScheme.surfaceContainerHighest.withValues(alpha: 0.3),
        ),
        textInputAction: TextInputAction.next,
        validator: (v) => (v == null || v.trim().isEmpty)
            ? 'Please enter your name'
            : null,
      ),
      const SizedBox(height: 24),
      Text(
        'TYPE OF CERTIFICATE REQUESTED',
        style: Theme.of(context).textTheme.labelLarge?.copyWith(
          fontWeight: FontWeight.bold,
          color: colorScheme.primary,
          letterSpacing: 1.2,
        ),
      ),
      const SizedBox(height: 12),
      _buildSacramentTypeDropdown(colorScheme),
      const SizedBox(height: 24),
      Text(
        'LINKED SACRAMENT RECORD',
        style: Theme.of(context).textTheme.labelLarge?.copyWith(
          fontWeight: FontWeight.bold,
          color: colorScheme.primary,
          letterSpacing: 1.2,
        ),
      ),
      const SizedBox(height: 8),
      Text(
        _manualEntry
            ? 'Enter the details as they appear on the certificate'
            : 'Select the parish record linked to your family member',
        style: Theme.of(context).textTheme.bodySmall?.copyWith(
          color: colorScheme.onSurfaceVariant,
        ),
      ),
      const SizedBox(height: 12),
      stubsAsync.when(
        data: (stubs) => _buildLinkedRecordPicker(stubs, colorScheme),
        loading: () => const Center(child: Padding(
          padding: EdgeInsets.all(16),
          child: CircularProgressIndicator(),
        )),
        error: (_, _) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _infoBanner(
              colorScheme,
              Icons.cloud_off_outlined,
              "Couldn't load your linked records right now. You can still enter "
              'the details below; staff will find the record in the register.',
            ),
            const SizedBox(height: 16),
            ..._buildManualFields(colorScheme),
          ],
        ),
      ),
    ];
  }

  /// Stub type normalised to the request type keys (funeral/burial → death).
  static String _stubTypeKey(Map<String, dynamic> stub) {
    final t = (stub['type'] ?? '').toString().toLowerCase();
    return (t == 'funeral' || t == 'burial') ? 'death' : t;
  }

  List<Map<String, dynamic>> _linkedStubsForCurrentType(
    List<Map<String, dynamic>> stubs,
  ) {
    final typeKey = _mapRecordTypeToRequestType();
    return stubs
        .where((s) => _stubTypeKey(s) == typeKey)
        .toList();
  }

  Widget _buildLinkedRecordPicker(
    List<Map<String, dynamic>> stubs,
    ColorScheme colorScheme,
  ) {
    final matching = _linkedStubsForCurrentType(stubs);
    if (matching.isEmpty || _manualEntry) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _infoBanner(
            colorScheme,
            Icons.edit_note_outlined,
            matching.isEmpty
                ? 'No ${_recordType.toLowerCase()} record is linked to your family '
                    'profile yet. Enter the details below and the parish staff '
                    'will find the record in the register before approving.'
                : 'Enter the details below; the parish staff will find the '
                    'record in the register before approving.',
          ),
          const SizedBox(height: 16),
          ..._buildManualFields(colorScheme),
          if (matching.isNotEmpty) ...[
            const SizedBox(height: 4),
            TextButton.icon(
              onPressed: () => setState(() => _manualEntry = false),
              icon: const Icon(Icons.link),
              label: const Text('Use a linked record instead'),
            ),
          ],
          if (matching.isEmpty) ...[
            const SizedBox(height: 4),
            TextButton.icon(
              onPressed: () => context.go('/user/profile'),
              icon: const Icon(Icons.person_search_outlined),
              label: const Text('Or link the record in My Profile'),
            ),
          ],
        ],
      );
    }

    final items = matching
        .map(
          (stub) => DropdownMenuItem<String>(
            value: UserSacramentsRepository.stubKey(stub),
            child: Text(
              UserSacramentsRepository.stubDisplayLabel(stub),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        )
        .toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _linkedDropdown(matching, items, colorScheme),
        const SizedBox(height: 4),
        TextButton.icon(
          key: const ValueKey('record-not-listed'),
          onPressed: () => setState(() {
            _manualEntry = true;
            _selectedLinkedStub = null;
            _selectedLinkedStubKey = null;
          }),
          icon: const Icon(Icons.edit_note_outlined),
          label: const Text("The record isn't listed — enter details instead"),
        ),
      ],
    );
  }

  Widget _linkedDropdown(
    List<Map<String, dynamic>> matching,
    List<DropdownMenuItem<String>> items,
    ColorScheme colorScheme,
  ) {
    return DropdownButtonFormField<String>(
      initialValue: _selectedLinkedStubKey != null &&
              matching.any(
                (s) =>
                    UserSacramentsRepository.stubKey(s) ==
                    _selectedLinkedStubKey,
              )
          ? _selectedLinkedStubKey
          : null,
      items: items,
      // Long couple names (marriage records) must not overflow the field.
      isExpanded: true,
      selectedItemBuilder: (context) => matching
          .map(
            (stub) => Align(
              alignment: AlignmentDirectional.centerStart,
              child: Text(
                UserSacramentsRepository.stubDisplayLabel(stub),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          )
          .toList(),
      decoration: InputDecoration(
        labelText: 'Linked record',
        hintText: 'Select a linked sacrament record',
        prefixIcon: const Icon(Icons.link),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
        filled: true,
        fillColor: colorScheme.surfaceContainerHighest.withValues(alpha: 0.3),
      ),
      onChanged: (key) {
        if (key == null) return;
        final stub = matching.firstWhere(
          (s) => UserSacramentsRepository.stubKey(s) == key,
        );
        setState(() {
          _selectedLinkedStubKey = key;
          _selectedLinkedStub = stub;
        });
      },
      validator: (v) =>
          v == null || v.isEmpty ? 'Select a linked sacrament record' : null,
    );
  }

  Widget _infoBanner(ColorScheme cs, IconData icon, String text) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: cs.primaryContainer.withValues(alpha: 0.25),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: cs.primary.withValues(alpha: 0.25)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: cs.primary, size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              text,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: cs.onSurfaceVariant,
                  ),
            ),
          ),
        ],
      ),
    );
  }

  List<Widget> _buildManualFields(ColorScheme cs) {
    InputDecoration deco(String label, IconData icon, {String? hint}) =>
        InputDecoration(
          labelText: label,
          hintText: hint,
          prefixIcon: Icon(icon),
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
          filled: true,
          fillColor: cs.surfaceContainerHighest.withValues(alpha: 0.3),
        );
    final isMarriage = _recordType == 'Marriage';
    final isFuneral = _recordType == 'Death';
    final sacrament = isFuneral ? 'funeral' : _recordType.toLowerCase();
    final nameLabel = isMarriage
        ? 'Names of the couple *'
        : isFuneral
            ? 'Full name of the deceased *'
            : 'Full name of person *';
    final nameHint = isMarriage
        ? 'Groom & bride, as written on the marriage record'
        : 'Name as written on the $sacrament record';
    final dateLabel = isFuneral
        ? 'Date of death or funeral *'
        : 'Date of $sacrament *';
    Widget gap() => const SizedBox(height: 12);
    return [
      TextFormField(
        key: const ValueKey('manual-full-name'),
        controller: _manualNameCtrl,
        decoration: deco(nameLabel, Icons.badge_outlined, hint: nameHint),
        textInputAction: TextInputAction.next,
        validator: (v) => (v == null || v.trim().isEmpty)
            ? "Please enter the person's full name"
            : null,
      ),
      gap(),
      _manualDateField(
        key: const ValueKey('manual-sacrament-date'),
        controller: _manualSacramentDateCtrl,
        decoration: deco(dateLabel, Icons.event_outlined,
            hint: 'Tap to choose the date'),
        required: true,
        requiredMessage: 'Choose the date',
      ),
      gap(),
      _manualDateField(
        key: const ValueKey('manual-birth-date'),
        controller: _manualBirthDateCtrl,
        decoration: deco('Date of birth', Icons.cake_outlined,
            hint: 'Optional — helps staff find the right record'),
      ),
      gap(),
      TextFormField(
        controller: _manualFatherCtrl,
        decoration: deco("Father's name", Icons.man_outlined),
        textInputAction: TextInputAction.next,
      ),
      gap(),
      TextFormField(
        controller: _manualMotherCtrl,
        decoration: deco("Mother's maiden name", Icons.woman_outlined),
        textInputAction: TextInputAction.next,
      ),
      gap(),
      TextFormField(
        controller: _manualParishCtrl,
        decoration: deco('Parish / church', Icons.church_outlined,
            hint: 'Holy Rosary Parish, Oroquieta City (if not, write which)'),
        textInputAction: TextInputAction.next,
      ),
      gap(),
      TextFormField(
        controller: _manualNotesCtrl,
        decoration: deco('Notes for the parish office', Icons.notes_outlined),
        maxLines: 2,
      ),
      const SizedBox(height: 8),
    ];
  }

  static final DateFormat _manualDateFormat = DateFormat('MMMM d, yyyy');

  /// Read-only field that opens a date picker; the picked date is written to
  /// [controller] as e.g. "March 12, 2005".
  Widget _manualDateField({
    required Key key,
    required TextEditingController controller,
    required InputDecoration decoration,
    bool required = false,
    String requiredMessage = 'Choose a date',
  }) {
    Future<void> pick() async {
      DateTime? current;
      try {
        current = controller.text.trim().isEmpty
            ? null
            : _manualDateFormat.parseStrict(controller.text.trim());
      } catch (_) {
        current = null;
      }
      final now = DateTime.now();
      final picked = await showDatePicker(
        context: context,
        initialDate: current ?? now,
        firstDate: DateTime(1900),
        lastDate: now,
        initialEntryMode: DatePickerEntryMode.calendar,
        helpText: decoration.labelText?.replaceAll(' *', ''),
      );
      if (picked != null) {
        setState(() => controller.text = _manualDateFormat.format(picked));
      }
    }

    return ValueListenableBuilder<TextEditingValue>(
      valueListenable: controller,
      builder: (context, value, _) => TextFormField(
        key: key,
        controller: controller,
        readOnly: true,
        onTap: pick,
        decoration: decoration.copyWith(
          suffixIcon: value.text.isEmpty
              ? const Icon(Icons.calendar_month_outlined)
              : IconButton(
                  tooltip: 'Clear date',
                  icon: const Icon(Icons.clear),
                  onPressed: () => setState(controller.clear),
                ),
        ),
        validator: required
            ? (v) => (v == null || v.trim().isEmpty) ? requiredMessage : null
            : null,
      ),
    );
  }

  Map<String, dynamic> _manualDetails() => {
        'full_name': _manualNameCtrl.text,
        'sacrament_date': _manualSacramentDateCtrl.text,
        'birth_date': _manualBirthDateCtrl.text,
        'father_name': _manualFatherCtrl.text,
        'mother_name': _manualMotherCtrl.text,
        'parish': _manualParishCtrl.text,
        'notes': _manualNotesCtrl.text,
      };

  Widget _buildSacramentTypeDropdown(ColorScheme colorScheme) {
    final fees = ref.watch(certificateFeesLiveProvider).asData?.value ?? const {};
    const types = [
      ('Baptism', Icons.water_drop_outlined, 'Baptism Certificate'),
      ('Marriage', Icons.favorite_border, 'Marriage Certificate'),
      ('Death', Icons.local_florist_outlined, 'Funeral Certificate'),
      ('Confirmation', Icons.verified_outlined, 'Confirmation Certificate'),
    ];
    return DropdownButtonFormField<String>(
      initialValue: _recordType,
      isExpanded: true,
      items: [
        for (final (value, icon, label) in types)
          DropdownMenuItem(
            value: value,
            child: Row(
              children: [
                Icon(icon, size: 20),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(label, overflow: TextOverflow.ellipsis),
                ),
                if (fees[value] != null)
                  Text(
                    '\u20b1${fees[value]!.toStringAsFixed(2)}',
                    style: TextStyle(
                      fontWeight: FontWeight.w600,
                      color: colorScheme.primary,
                    ),
                  ),
              ],
            ),
          ),
      ],
      onChanged: (v) {
        if (v == null) return;
        setState(() {
          _recordType = v;
          _manualEntry = false;
          _selectedLinkedStub = null;
          _selectedLinkedStubKey = null;
          _attachment1 = false;
          _attachment2 = false;
          _attachment3 = false;
        });
      },
      decoration: InputDecoration(
        labelText: 'Certificate type',
        prefixIcon: const Icon(Icons.category_outlined),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
        filled: true,
        fillColor: colorScheme.surfaceContainerHighest.withValues(alpha: 0.3),
      ),
    );
  }

  Widget _buildTypeSpecificSection(DateFormat df, ColorScheme colorScheme) {
    if (widget.userMode) {
      switch (_recordType) {
        case 'Confirmation':
          return TextFormField(
            controller: _confFullNameCtrl,
            decoration: InputDecoration(
              labelText: 'Full name of person',
              hintText: 'Name on confirmation certificate',
              prefixIcon: const Icon(Icons.badge_outlined),
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
              filled: true,
              fillColor: colorScheme.surfaceContainerHighest.withValues(
                alpha: 0.3,
              ),
            ),
            textInputAction: TextInputAction.done,
            validator: (v) => (v == null || v.trim().isEmpty)
                ? 'Please enter the person\'s full name'
                : null,
          );
        case 'Baptism':
        default:
          return TextFormField(
            controller: _baptismChildNameCtrl,
            decoration: InputDecoration(
              labelText: 'Full name of person',
              hintText: 'Name on baptism certificate',
              prefixIcon: const Icon(Icons.badge_outlined),
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
              filled: true,
              fillColor: colorScheme.surfaceContainerHighest.withValues(
                alpha: 0.3,
              ),
            ),
            textInputAction: TextInputAction.done,
            validator: (v) => (v == null || v.trim().isEmpty)
                ? 'Please enter the person\'s full name'
                : null,
          );
      }
    }

    switch (_recordType) {
      case 'Baptism':
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextFormField(
              controller: _baptismChildNameCtrl,
              decoration: const InputDecoration(labelText: "Child's name"),
              textInputAction: TextInputAction.search,
              onFieldSubmitted: _onNameSubmitted,
              validator: (v) => (v == null || v.trim().isEmpty)
                  ? 'Please enter child\'s name'
                  : null,
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Date of birth: '
                    '${_baptismDob == null ? 'Not set' : df.format(_baptismDob!)}',
                  ),
                ),
                TextButton(
                  onPressed: () => _pickDate(
                    context,
                    (d) => setState(() => _baptismDob = d),
                    initial: _baptismDob ?? DateTime.now(),
                  ),
                  child: const Text('Pick date'),
                ),
              ],
            ),
            const SizedBox(height: 8),
            TextFormField(
              controller: _baptismPlaceOfBirthCtrl,
              decoration: const InputDecoration(labelText: 'Place of birth'),
            ),
            const SizedBox(height: 8),
            DropdownButtonFormField<String>(
              initialValue: _baptismGender,
              items: const [
                DropdownMenuItem(value: 'Male', child: Text('Male')),
                DropdownMenuItem(value: 'Female', child: Text('Female')),
              ],
              onChanged: (v) => setState(() => _baptismGender = v ?? 'Male'),
              decoration: const InputDecoration(labelText: 'Gender'),
            ),
            const SizedBox(height: 8),
            TextFormField(
              controller: _baptismFatherCtrl,
              decoration: const InputDecoration(labelText: "Father's name"),
            ),
            const SizedBox(height: 8),
            TextFormField(
              controller: _baptismMotherCtrl,
              decoration: const InputDecoration(labelText: "Mother's name"),
            ),
            const SizedBox(height: 8),
            TextFormField(
              controller: _baptismAddressCtrl,
              decoration: const InputDecoration(labelText: "Address"),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Date of baptism: '
                    '${_baptismDateOfBaptism == null ? 'Not set' : df.format(_baptismDateOfBaptism!)}',
                  ),
                ),
                TextButton(
                  onPressed: () => _pickDate(
                    context,
                    (d) => setState(() => _baptismDateOfBaptism = d),
                    initial: _baptismDateOfBaptism ?? DateTime.now(),
                  ),
                  child: const Text('Pick date'),
                ),
              ],
            ),
            const SizedBox(height: 8),
            TextFormField(
              controller: _baptismOfficiantCtrl,
              decoration: const InputDecoration(
                labelText: 'Officiating priest (if known)',
              ),
            ),
          ],
        );
      case 'Marriage':
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextFormField(
              controller: _marriageGroomNameCtrl,
              decoration: const InputDecoration(labelText: "Groom's full name"),
              textInputAction: TextInputAction.next,
              validator: (v) => (v == null || v.trim().isEmpty)
                  ? 'Please enter groom\'s name'
                  : null,
            ),
            const SizedBox(height: 8),
            TextFormField(
              controller: _marriageBrideNameCtrl,
              decoration: const InputDecoration(labelText: "Bride's full name"),
              textInputAction: TextInputAction.search,
              onFieldSubmitted: _onNameSubmitted,
              validator: (v) => (v == null || v.trim().isEmpty)
                  ? 'Please enter bride\'s name'
                  : null,
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Date of marriage: '
                    '${_marriageDate == null ? 'Not set' : df.format(_marriageDate!)}',
                  ),
                ),
                TextButton(
                  onPressed: () => _pickDate(
                    context,
                    (d) => setState(() => _marriageDate = d),
                    initial: _marriageDate ?? DateTime.now(),
                  ),
                  child: const Text('Pick date'),
                ),
              ],
            ),
            const SizedBox(height: 8),
            TextFormField(
              controller: _marriagePlaceCtrl,
              decoration: const InputDecoration(labelText: 'Place of marriage'),
            ),
            const SizedBox(height: 8),
            TextFormField(
              controller: _marriageOfficiantCtrl,
              decoration: const InputDecoration(
                labelText: 'Officiating priest (if known)',
              ),
            ),
            const SizedBox(height: 8),
            TextFormField(
              controller: _marriageAddressCtrl,
              decoration: const InputDecoration(labelText: "Couple's address"),
            ),
          ],
        );
      case 'Confirmation':
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextFormField(
              controller: _confFullNameCtrl,
              decoration: const InputDecoration(
                labelText: 'Full name of confirmand',
              ),
              textInputAction: TextInputAction.search,
              onFieldSubmitted: _onNameSubmitted,
              validator: (v) =>
                  (v == null || v.trim().isEmpty) ? 'Please enter name' : null,
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Date of birth: '
                    '${_confDob == null ? 'Not set' : df.format(_confDob!)}',
                  ),
                ),
                TextButton(
                  onPressed: () => _pickDate(
                    context,
                    (d) => setState(() => _confDob = d),
                    initial: _confDob ?? DateTime.now(),
                  ),
                  child: const Text('Pick date'),
                ),
              ],
            ),
            const SizedBox(height: 8),
            TextFormField(
              controller: _confAddressCtrl,
              decoration: const InputDecoration(labelText: 'Address'),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Date of confirmation: '
                    '${_confDate == null ? 'Not set' : df.format(_confDate!)}',
                  ),
                ),
                TextButton(
                  onPressed: () => _pickDate(
                    context,
                    (d) => setState(() => _confDate = d),
                    initial: _confDate ?? DateTime.now(),
                  ),
                  child: const Text('Pick date'),
                ),
              ],
            ),
            const SizedBox(height: 8),
            TextFormField(
              controller: _confPlaceCtrl,
              decoration: const InputDecoration(
                labelText: 'Place of confirmation',
              ),
            ),
            const SizedBox(height: 8),
            TextFormField(
              controller: _confOfficiantCtrl,
              decoration: const InputDecoration(
                labelText: 'Confirming priest/bishop',
              ),
            ),
            const SizedBox(height: 8),
            TextFormField(
              controller: _confFatherCtrl,
              decoration: const InputDecoration(labelText: "Father's name"),
            ),
            const SizedBox(height: 8),
            TextFormField(
              controller: _confMotherCtrl,
              decoration: const InputDecoration(labelText: "Mother's name"),
            ),
            const SizedBox(height: 8),
            TextFormField(
              controller: _confSponsorCtrl,
              decoration: const InputDecoration(
                labelText: 'Sponsor / Ninong / Ninang',
              ),
            ),
          ],
        );
      case 'Death':
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextFormField(
              controller: _deathFullNameCtrl,
              decoration: const InputDecoration(
                labelText: 'Full name of deceased',
              ),
              textInputAction: TextInputAction.search,
              onFieldSubmitted: _onNameSubmitted,
              validator: (v) =>
                  (v == null || v.trim().isEmpty) ? 'Please enter name' : null,
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Date of birth: '
                    '${_deathDob == null ? 'Not set' : df.format(_deathDob!)}',
                  ),
                ),
                TextButton(
                  onPressed: () => _pickDate(
                    context,
                    (d) => setState(() => _deathDob = d),
                    initial: _deathDob ?? DateTime.now(),
                  ),
                  child: const Text('Pick date'),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Date of death: '
                    '${_deathDod == null ? 'Not set' : df.format(_deathDod!)}',
                  ),
                ),
                TextButton(
                  onPressed: () => _pickDate(
                    context,
                    (d) => setState(() => _deathDod = d),
                    initial: _deathDod ?? DateTime.now(),
                  ),
                  child: const Text('Pick date'),
                ),
              ],
            ),
            const SizedBox(height: 8),
            TextFormField(
              controller: _deathPlaceOfDeathCtrl,
              decoration: const InputDecoration(labelText: 'Place of death'),
            ),
            const SizedBox(height: 8),
            TextFormField(
              controller: _deathCauseCtrl,
              decoration: const InputDecoration(
                labelText: 'Cause of death (optional)',
              ),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Date of funeral service: '
                    '${_deathFuneralDate == null ? 'Not set' : df.format(_deathFuneralDate!)}',
                  ),
                ),
                TextButton(
                  onPressed: () => _pickDate(
                    context,
                    (d) => setState(() => _deathFuneralDate = d),
                    initial: _deathFuneralDate ?? DateTime.now(),
                  ),
                  child: const Text('Pick date'),
                ),
              ],
            ),
            const SizedBox(height: 8),
            TextFormField(
              controller: _deathFuneralVenueCtrl,
              decoration: const InputDecoration(
                labelText: 'Funeral mass venue',
              ),
            ),
            const SizedBox(height: 8),
            TextFormField(
              controller: _deathOfficiantCtrl,
              decoration: const InputDecoration(
                labelText: 'Officiating priest',
              ),
            ),
            const SizedBox(height: 8),
            TextFormField(
              controller: _deathRequestorNameCtrl,
              decoration: const InputDecoration(labelText: 'Name of requestor'),
            ),
            const SizedBox(height: 8),
            TextFormField(
              controller: _deathRelationshipCtrl,
              decoration: const InputDecoration(
                labelText: 'Relationship to deceased',
              ),
            ),
            const SizedBox(height: 8),
            TextFormField(
              controller: _deathAddressCtrl,
              decoration: const InputDecoration(labelText: 'Address'),
            ),
          ],
        );
      case 'Parish Certification':
      default:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextFormField(
              controller: _certFullNameCtrl,
              decoration: const InputDecoration(labelText: 'Full name'),
              textInputAction: TextInputAction.search,
              onFieldSubmitted: _onNameSubmitted,
              validator: (v) =>
                  (v == null || v.trim().isEmpty) ? 'Please enter name' : null,
            ),
            const SizedBox(height: 8),
            TextFormField(
              controller: _certAddressCtrl,
              decoration: const InputDecoration(labelText: 'Address'),
            ),
            const SizedBox(height: 8),
            DropdownButtonFormField<String>(
              initialValue: _certType,
              items: const [
                DropdownMenuItem(
                  value: 'No Baptism Record',
                  child: Text('No Baptism Record'),
                ),
                DropdownMenuItem(
                  value: 'No Confirmation Record',
                  child: Text('No Confirmation Record'),
                ),
                DropdownMenuItem(
                  value: 'No Marriage Record',
                  child: Text('No Marriage Record'),
                ),
                DropdownMenuItem(
                  value: 'Parish Residency',
                  child: Text('Parish Residency'),
                ),
                DropdownMenuItem(
                  value: 'Parish Good Standing',
                  child: Text('Parish Good Standing'),
                ),
                DropdownMenuItem(value: 'Others', child: Text('Others')),
              ],
              onChanged: (v) {
                if (v == null) return;
                setState(() {
                  _certType = v;
                });
              },
              decoration: const InputDecoration(
                labelText: 'Type of certification requested',
              ),
            ),
            if (_certType == 'Others') ...[
              const SizedBox(height: 8),
              TextFormField(
                controller: _certOtherTypeCtrl,
                decoration: const InputDecoration(
                  labelText: 'Specify other type',
                ),
              ),
            ],
          ],
        );
    }
  }

  List<Widget> _buildAttachmentCheckboxes() {
    final List<Widget> boxes = [];

    void add(String label, int index) {
      bool value;
      switch (index) {
        case 1:
          value = _attachment1;
          break;
        case 2:
          value = _attachment2;
          break;
        case 3:
        default:
          value = _attachment3;
          break;
      }
      boxes.add(
        CheckboxListTile(
          value: value,
          onChanged: (v) {
            setState(() {
              switch (index) {
                case 1:
                  _attachment1 = v ?? false;
                  break;
                case 2:
                  _attachment2 = v ?? false;
                  break;
                case 3:
                default:
                  _attachment3 = v ?? false;
                  break;
              }
            });
          },
          title: Text(label),
          dense: true,
          contentPadding: EdgeInsets.zero,
        ),
      );
    }

    switch (_recordType) {
      case 'Baptism':
        add('PSA Birth Certificate', 1);
        add("Parent's ID", 2);
        break;
      case 'Marriage':
        add("Groom's ID", 1);
        add("Bride's ID", 2);
        break;
      case 'Confirmation':
        add('Baptism Certificate', 1);
        add('ID', 2);
        break;
      case 'Death':
        add('PSA Death Certificate', 1);
        add("Requestor's Valid ID", 2);
        break;
      case 'Parish Certification':
      default:
        add('Valid ID', 1);
        add('Barangay Clearance', 2);
        add('Others', 3);
        break;
    }

    if (boxes.isEmpty) {
      boxes.add(
        Text(
          'No specific requirements configured for this type.',
          style: Theme.of(context).textTheme.bodySmall,
        ),
      );
    }

    return boxes;
  }

  void _onNameSubmitted(String _) {
    _tryAutoFillFromExisting();
  }

  Future<void> _tryAutoFillFromExisting() async {
    final records = ref.read(recordsProvider);

    String nameFilter = '';
    RecordType? typeFilter;

    switch (_recordType) {
      case 'Baptism':
        nameFilter = _baptismChildNameCtrl.text.trim().toLowerCase();
        typeFilter = RecordType.baptism;
        break;
      case 'Marriage':
        final groom = _marriageGroomNameCtrl.text.trim().toLowerCase();
        final bride = _marriageBrideNameCtrl.text.trim().toLowerCase();
        if (groom.isEmpty || bride.isEmpty) {
          if (!mounted) return;
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text(
                'Please enter both groom and bride names before auto-fill.',
              ),
            ),
          );
          return;
        }
        nameFilter = '$groom & $bride';
        typeFilter = RecordType.marriage;
        break;
      case 'Confirmation':
        nameFilter = _confFullNameCtrl.text.trim().toLowerCase();
        typeFilter = RecordType.confirmation;
        break;
      case 'Death':
        nameFilter = _deathFullNameCtrl.text.trim().toLowerCase();
        typeFilter = RecordType.funeral;
        break;
      case 'Parish Certification':
      default:
        nameFilter = _certFullNameCtrl.text.trim().toLowerCase();
        typeFilter = null; // search across all types
        break;
    }

    if (nameFilter.isEmpty) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please enter a name first.')),
      );
      return;
    }

    bool isCertificateRequest(ParishRecord r) {
      if (r.notes == null || r.notes!.isEmpty) return false;
      try {
        final decoded = json.decode(r.notes!);
        if (decoded is! Map<String, dynamic>) return false;
        final rt =
            (decoded['requestType'] as String?) ??
            (decoded['request_type'] as String?);
        return rt == 'certificate_request';
      } catch (_) {
        return false;
      }
    }

    final candidates = records.where((r) {
      if (typeFilter != null && r.type != typeFilter) return false;
      if (isCertificateRequest(r)) return false;
      final rName = r.name.trim().toLowerCase();
      if (rName != nameFilter) return false;
      return true;
    }).toList();

    if (candidates.isEmpty) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('No existing record found for this name.'),
        ),
      );
      return;
    }

    ParishRecord selected;
    if (candidates.length == 1) {
      selected = candidates.first;
    } else {
      if (!mounted) return;
      final df = DateFormat.yMMMMd();
      final result = await showDialog<ParishRecord>(
        context: context,
        builder: (ctx) {
          return AlertDialog(
            title: const Text('Select matching record'),
            content: SizedBox(
              width: double.maxFinite,
              child: ListView.builder(
                shrinkWrap: true,
                itemCount: candidates.length,
                itemBuilder: (context, index) {
                  final r = candidates[index];
                  return ListTile(
                    title: Text(r.name),
                    subtitle: Text(df.format(r.date)),
                    onTap: () => Navigator.of(ctx).pop(r),
                  );
                },
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Text('Cancel'),
              ),
            ],
          );
        },
      );

      if (result == null) {
        return;
      }
      selected = result;
    }

    if (selected.notes == null || selected.notes!.isEmpty) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Selected record has no stored details.')),
      );
      return;
    }

    try {
      final decoded = json.decode(selected.notes!);
      if (decoded is! Map<String, dynamic>) {
        throw const FormatException('Invalid record JSON');
      }

      switch (selected.type) {
        case RecordType.baptism:
          _applyFromBaptismRecord(decoded);
          break;
        case RecordType.marriage:
          _applyFromMarriageRecord(decoded);
          break;
        case RecordType.confirmation:
          _applyFromConfirmationRecord(decoded);
          break;
        case RecordType.funeral:
          _applyFromDeathRecord(decoded);
          break;
        case RecordType.goodMoral:
        case RecordType.noRecord:
          // Not a sacramental record: nothing to pre-fill a request from.
          break;
      }

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Loaded details from existing record.')),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Could not read record details for auto-fill.'),
        ),
      );
    }
  }

  DateTime? _parseDate(dynamic value) {
    if (value == null) return null;
    final s = value.toString();
    if (s.isEmpty) return null;
    return DateTime.tryParse(s);
  }

  void _applyFromBaptismRecord(Map<String, dynamic> jsonMap) {
    final child = jsonMap['child'] as Map<String, dynamic>?;
    final parents = jsonMap['parents'] as Map<String, dynamic>?;
    final baptism = jsonMap['baptism'] as Map<String, dynamic>?;

    setState(() {
      if (child != null) {
        final name = (child['fullName'] ?? '').toString();
        if (name.isNotEmpty) {
          _baptismChildNameCtrl.text = name;
        }
        final dob = _parseDate(child['dateOfBirth']);
        if (dob != null) {
          _baptismDob = dob;
        }
        final pob = (child['placeOfBirth'] ?? '').toString();
        if (pob.isNotEmpty) {
          _baptismPlaceOfBirthCtrl.text = pob;
        }
        final gender = (child['gender'] ?? '').toString();
        if (gender == 'Male' || gender == 'Female') {
          _baptismGender = gender;
        }
        final addr = (child['address'] ?? '').toString();
        if (addr.isNotEmpty) {
          _baptismAddressCtrl.text = addr;
        }
      }

      if (parents != null) {
        final father = (parents['father'] ?? '').toString();
        final mother = (parents['mother'] ?? '').toString();
        if (father.isNotEmpty) {
          _baptismFatherCtrl.text = father;
        }
        if (mother.isNotEmpty) {
          _baptismMotherCtrl.text = mother;
        }
      }

      if (baptism != null) {
        final date = _parseDate(baptism['date']);
        if (date != null) {
          _baptismDateOfBaptism = date;
        }
        final officiant = (baptism['minister'] ?? '').toString();
        if (officiant.isNotEmpty) {
          _baptismOfficiantCtrl.text = officiant;
        }
      }
    });
  }

  void _applyFromMarriageRecord(Map<String, dynamic> jsonMap) {
    final marriage = jsonMap['marriage'] as Map<String, dynamic>?;
    final groom = jsonMap['groom'] as Map<String, dynamic>?;
    final bride = jsonMap['bride'] as Map<String, dynamic>?;

    setState(() {
      if (groom != null) {
        final name = (groom['fullName'] ?? '').toString();
        if (name.isNotEmpty) {
          _marriageGroomNameCtrl.text = name;
        }
        final addr = (groom['address'] ?? '').toString();
        if (addr.isNotEmpty) {
          _marriageAddressCtrl.text = addr;
        }
      }

      if (bride != null) {
        final name = (bride['fullName'] ?? '').toString();
        if (name.isNotEmpty) {
          _marriageBrideNameCtrl.text = name;
        }
      }

      if (marriage != null) {
        final date = _parseDate(marriage['date']);
        if (date != null) {
          _marriageDate = date;
        }
        final place = (marriage['place'] ?? '').toString();
        if (place.isNotEmpty) {
          _marriagePlaceCtrl.text = place;
        }
        final officiant = (marriage['officiant'] ?? '').toString();
        if (officiant.isNotEmpty) {
          _marriageOfficiantCtrl.text = officiant;
        }
      }
    });
  }

  void _applyFromConfirmationRecord(Map<String, dynamic> jsonMap) {
    final confirmand = jsonMap['confirmand'] as Map<String, dynamic>?;
    final parents = jsonMap['parents'] as Map<String, dynamic>?;
    final sponsor = jsonMap['sponsor'] as Map<String, dynamic>?;
    final confirmation = jsonMap['confirmation'] as Map<String, dynamic>?;

    setState(() {
      if (confirmand != null) {
        final name = (confirmand['fullName'] ?? '').toString();
        if (name.isNotEmpty) {
          _confFullNameCtrl.text = name;
        }
        final dob = _parseDate(confirmand['dateOfBirth']);
        if (dob != null) {
          _confDob = dob;
        }
        final addr = (confirmand['address'] ?? '').toString();
        if (addr.isNotEmpty) {
          _confAddressCtrl.text = addr;
        }
      }

      if (parents != null) {
        final father = (parents['father'] ?? '').toString();
        final mother = (parents['mother'] ?? '').toString();
        if (father.isNotEmpty) {
          _confFatherCtrl.text = father;
        }
        if (mother.isNotEmpty) {
          _confMotherCtrl.text = mother;
        }
      }

      if (sponsor != null) {
        final sponsorName = (sponsor['fullName'] ?? '').toString();
        if (sponsorName.isNotEmpty) {
          _confSponsorCtrl.text = sponsorName;
        }
      }

      if (confirmation != null) {
        final date = _parseDate(confirmation['date']);
        if (date != null) {
          _confDate = date;
        }
        final place = (confirmation['place'] ?? '').toString();
        if (place.isNotEmpty) {
          _confPlaceCtrl.text = place;
        }
        final officiant = (confirmation['officiant'] ?? '').toString();
        if (officiant.isNotEmpty) {
          _confOfficiantCtrl.text = officiant;
        }
      }
    });
  }

  void _applyFromDeathRecord(Map<String, dynamic> jsonMap) {
    final deceased = jsonMap['deceased'] as Map<String, dynamic>?;
    final representative = jsonMap['representative'] as Map<String, dynamic>?;
    final burial = jsonMap['burial'] as Map<String, dynamic>?;

    setState(() {
      if (deceased != null) {
        final name = (deceased['fullName'] ?? '').toString();
        if (name.isNotEmpty) {
          _deathFullNameCtrl.text = name;
        }
        final dob = _parseDate(deceased['dateOfBirth']);
        if (dob != null) {
          _deathDob = dob;
        }
        final dod = _parseDate(deceased['dateOfDeath']);
        if (dod != null) {
          _deathDod = dod;
        }
        final place = (deceased['placeOfDeath'] ?? '').toString();
        if (place.isNotEmpty) {
          _deathPlaceOfDeathCtrl.text = place;
        }
        final cause = (deceased['causeOfDeath'] ?? '').toString();
        if (cause.isNotEmpty) {
          _deathCauseCtrl.text = cause;
        }
        final addr = (deceased['address'] ?? '').toString();
        if (addr.isNotEmpty) {
          _deathAddressCtrl.text = addr;
        }
      }

      if (representative != null) {
        final reqName = (representative['name'] ?? '').toString();
        final rel = (representative['relationship'] ?? '').toString();
        if (reqName.isNotEmpty) {
          _deathRequestorNameCtrl.text = reqName;
        }
        if (rel.isNotEmpty) {
          _deathRelationshipCtrl.text = rel;
        }
      }

      if (burial != null) {
        final date = _parseDate(burial['date']);
        if (date != null) {
          _deathFuneralDate = date;
        }
        final place = (burial['place'] ?? '').toString();
        if (place.isNotEmpty) {
          _deathFuneralVenueCtrl.text = place;
        }
        final officiant = (burial['officiant'] ?? '').toString();
        if (officiant.isNotEmpty) {
          _deathOfficiantCtrl.text = officiant;
        }
      }
    });
  }
}
