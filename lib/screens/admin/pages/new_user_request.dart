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

/// SnackBar text after the admin creates a user.
class CreatedUserMessage {
  const CreatedUserMessage(this.text, {this.isWarning = false});
  final String text;
  final bool isWarning;
}

/// Chapel Presidents get a welcome email from the backend; the response's
/// `welcomeEmail.sent` says whether it went out. Other roles get no email.
CreatedUserMessage createdUserMessage({
  required String role,
  required String email,
  Object? welcomeEmail,
}) {
  if (role != 'chapel_president') {
    return CreatedUserMessage('User $email created successfully');
  }
  final sent = welcomeEmail is Map && welcomeEmail['sent'] == true;
  if (sent) {
    return CreatedUserMessage(
        'Chapel President created — welcome email sent to $email');
  }
  return CreatedUserMessage(
    "Chapel President $email created, but the welcome email couldn't be sent",
    isWarning: true,
  );
}
