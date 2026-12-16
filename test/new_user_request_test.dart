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

  group('createdUserMessage', () {
    test('chapel president with the email sent', () {
      final m = createdUserMessage(
        role: 'chapel_president',
        email: 'cp@example.com',
        welcomeEmail: {'sent': true, 'transport': 'smtp'},
      );
      expect(m.text, 'Chapel President created — welcome email sent to cp@example.com');
      expect(m.isWarning, isFalse);
    });

    test('chapel president with the email not sent', () {
      final m = createdUserMessage(
        role: 'chapel_president',
        email: 'cp@example.com',
        welcomeEmail: {'sent': false, 'transport': 'none'},
      );
      expect(m.text,
          "Chapel President cp@example.com created, but the welcome email couldn't be sent");
      expect(m.isWarning, isTrue);
    });

    test('chapel president with no welcomeEmail in the response', () {
      final m = createdUserMessage(
        role: 'chapel_president',
        email: 'cp@example.com',
        welcomeEmail: null,
      );
      expect(m.isWarning, isTrue);
    });

    test('other roles keep the old message', () {
      final m = createdUserMessage(role: 'staff', email: 's@example.com');
      expect(m.text, 'User s@example.com created successfully');
      expect(m.isWarning, isFalse);
    });
  });
}
