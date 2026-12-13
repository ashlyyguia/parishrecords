import 'package:flutter_test/flutter_test.dart';
import 'package:parishrecord/services/donations_repository.dart';

void main() {
  group('parishionerLinkFields', () {
    test('empty when no account is linked', () {
      expect(DonationsRepository.parishionerLinkFields(null, null), isEmpty);
      expect(DonationsRepository.parishionerLinkFields('  ', 'Maria'), isEmpty);
    });

    test('carries id and trimmed name when linked', () {
      expect(
        DonationsRepository.parishionerLinkFields('u1', ' Maria Santos '),
        {'parishioner_id': 'u1', 'parishioner_name': 'Maria Santos'},
      );
    });
  });

  group('parishionerDonationNotice', () {
    final date = DateTime(2026, 12, 13);

    test('includes amount, campaign and date', () {
      final n = DonationsRepository.parishionerDonationNotice(
        amount: 500,
        campaign: 'Mass Offering',
        date: date,
      );
      expect(n.title, 'Donation recorded');
      expect(
        n.body,
        '₱500 for Mass Offering on Dec 13, 2026. Thank you for your generosity!',
      );
    });

    test('keeps centavos and omits an empty campaign', () {
      final n = DonationsRepository.parishionerDonationNotice(
        amount: 512.5,
        campaign: '  ',
        date: date,
      );
      expect(n.body, '₱512.50 on Dec 13, 2026. Thank you for your generosity!');
    });
  });
}
