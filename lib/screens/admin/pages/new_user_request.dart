/// JSON body for `POST /api/admin/users`, sent by the admin New User dialog.
///
/// Chapel Presidents carry their covered barangay in `assignedBarangays`;
/// parishioners carry the barangay they live in as `barangay`. Other roles
/// carry neither.
Map<String, dynamic> newUserRequestBody({
  required String email,
  required String displayName,
  required String password,
  required String role,
  Iterable<String> assignedBarangays = const [],
  String barangay = '',
}) {
  return {
    'email': email,
    'displayName': displayName,
    'password': password,
    'role': role,
    if (role == 'chapel_president')
      'assignedBarangays': assignedBarangays.toList()..sort(),
    if (role == 'parishioner') 'barangay': barangay.trim(),
  };
}
