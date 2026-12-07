import 'package:flutter_test/flutter_test.dart';
import 'package:parishrecord/app/notification_routes.dart';
import 'package:parishrecord/utils/verification.dart';

void main() {
  group('VerificationStatus.parse', () {
    test('records saved before verification count as verified', () {
      expect(VerificationStatus.parse(null), VerificationStatus.verified);
      expect(VerificationStatus.parse(''), VerificationStatus.verified);
    });

    test('keeps pending and returned', () {
      expect(VerificationStatus.parse('pending'), VerificationStatus.pending);
      expect(VerificationStatus.parse(' Returned '), VerificationStatus.returned);
    });
  });

  group('Chapel President routes', () {
    test('inbox and home', () {
      expect(
        notificationsRouteForRole('chapel_president'),
        '/chapel/notifications',
      );
      expect(dashboardRouteForRole('chapel_president'), '/chapel/dashboard');
    });

    test('only Chapel Presidents may open /chapel routes', () {
      expect(
        sanitizeNotificationRoute('/chapel/pending', 'chapel_president'),
        '/chapel/pending',
      );
      expect(sanitizeNotificationRoute('/chapel/pending', 'staff'), isNull);
      expect(
        sanitizeNotificationRoute('/chapel/pending', 'parishioner'),
        isNull,
      );
    });
  });
}
