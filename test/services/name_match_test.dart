import 'package:flutter_test/flutter_test.dart';
import 'package:parishrecord/services/name_match.dart';

void main() {
  group('nameMatchScore (candidate ranking, unchanged behaviour)', () {
    test('exact match scores 100', () {
      expect(nameMatchScore('Juan Dela Cruz', 'JUAN DELA CRUZ'), 100);
    });

    test('Last, First is matched against First Last', () {
      expect(nameMatchScore('Juan Cruz', 'Cruz, Juan'), 100);
    });

    test('a shared first name still ranks as a candidate', () {
      expect(nameMatchScore('alnee john', 'JOHN PAUL MANONG - AS 7'),
          greaterThan(0));
    });

    test('no shared word scores 0', () {
      expect(nameMatchScore('Maria Santos', 'Pedro Reyes'), 0);
    });
  });

  group('isConfidentAutoLinkMatch', () {
    test('one shared first name is not enough (the alnee john bug)', () {
      expect(
        isConfidentAutoLinkMatch('alnee john', 'JOHN PAUL MANONG - AS 7'),
        isFalse,
      );
      expect(
        isConfidentAutoLinkMatch(
            'alnee john', 'JOHN PAUL MANONG - AS 7 & LIWAN ! POTUTAN'),
        isFalse,
      );
    });

    test('a single-word member name never auto-links', () {
      expect(isConfidentAutoLinkMatch('john', 'John Paul Manong'), isFalse);
      expect(isConfidentAutoLinkMatch('john', 'John'), isFalse);
    });

    test('same first name, different surname does not link', () {
      expect(isConfidentAutoLinkMatch('Maria Santos', 'Maria Reyes'), isFalse);
    });

    test('shared particles like "de la" do not count as name words', () {
      expect(
        isConfidentAutoLinkMatch('Juan de la Cruz', 'Pedro de la Rosa'),
        isFalse,
      );
    });

    test('first name and surname both matching links', () {
      expect(isConfidentAutoLinkMatch('Juan Cruz', 'Juan Santos Cruz'), isTrue);
      expect(isConfidentAutoLinkMatch('Juan Dela Cruz', 'JUAN DELA CRUZ'),
          isTrue);
      expect(isConfidentAutoLinkMatch('Juan Cruz', 'Cruz, Juan'), isTrue);
    });

    test('groom and bride names are not pooled together', () {
      // Child carrying both parents' surnames must not match the parents'
      // wedding.
      expect(
        isConfidentAutoLinkMatch('Michelle Daligdig Tabanao',
            'Rey Quiamco Tabanao & Hannah Mendoza Daligdig'),
        isFalse,
      );
      // The bride herself still matches her side of the couple.
      expect(
        isConfidentAutoLinkMatch('Hannah Daligdig',
            'Rey Quiamco Tabanao & Hannah Mendoza Daligdig'),
        isTrue,
      );
      expect(
        isConfidentAutoLinkMatch(
            'Rey Tabanao', 'Rey Quiamco Tabanao and Hannah Mendoza Daligdig'),
        isTrue,
      );
    });

    test('OCR noise tokens do not count', () {
      expect(isConfidentAutoLinkMatch('Ana 7', 'Rosa 7'), isFalse);
    });
  });
}
