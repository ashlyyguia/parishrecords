import 'package:flutter_test/flutter_test.dart';
import 'package:parishrecord/screens/admin/pages/new_user_request.dart';

void main() {
  test('parishioner body carries the trimmed barangay', () {
    final body = newUserRequestBody(
      email: 'p@example.com',
      displayName: 'Pat',
      password: 'secret1',
      role: 'parishioner',
      barangay: '  San Isidro ',
    );
    expect(body, {
      'email': 'p@example.com',
      'displayName': 'Pat',
      'password': 'secret1',
      'role': 'parishioner',
      'barangay': 'San Isidro',
    });
  });

  test('staff body never carries a barangay', () {
    final body = newUserRequestBody(
      email: 's@example.com',
      displayName: 'Sam',
      password: 'secret1',
      role: 'staff',
      barangay: 'San Isidro',
    );
    expect(body.containsKey('barangay'), isFalse);
    expect(body.containsKey('assignedBarangays'), isFalse);
  });

  test('chapel president body carries sorted assigned barangays only', () {
    final body = newUserRequestBody(
      email: 'c@example.com',
      displayName: 'Cy',
      password: 'secret1',
      role: 'chapel_president',
      assignedBarangays: {'Poblacion'},
      barangay: 'San Isidro',
    );
    expect(body['assignedBarangays'], ['Poblacion']);
    expect(body.containsKey('barangay'), isFalse);
  });
}
