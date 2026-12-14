import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:parishrecord/screens/admin/pages/admin_donations_page.dart';
import 'package:parishrecord/services/parishioner_search_service.dart';

Future<Map<String, dynamic>?> _openForm(
  WidgetTester tester,
  ParishionerSearch search,
  Future<void> Function() interact,
) async {
  Map<String, dynamic>? result;
  await tester.pumpWidget(MaterialApp(
    home: Builder(
      builder: (context) => Scaffold(
        body: Center(
          child: TextButton(
            onPressed: () async {
              result = await Navigator.of(context).push<Map<String, dynamic>>(
                MaterialPageRoute(
                  builder: (_) => Scaffold(
                    body: SingleChildScrollView(
                      child: RecordDonationForm(searchParishioners: search),
                    ),
                  ),
                ),
              );
            },
            child: const Text('open'),
          ),
        ),
      ),
    ),
  ));
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
  await interact();
  return result;
}

void main() {
  const maria = ParishionerMatch(
    id: 'u1',
    displayName: 'Maria Santos',
    email: 'maria@example.com',
  );

  testWidgets('picking an account fills donor name and links the result',
      (tester) async {
    final queries = <String>[];
    final result = await _openForm(tester, (q) async {
      queries.add(q);
      return [maria];
    }, () async {
      await tester.enterText(find.byKey(const ValueKey('parishioner-search')), 'mar');
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('parishioner-option-u1')));
      await tester.pumpAndSettle();

      final donor = tester.widget<TextFormField>(
        find.byKey(const ValueKey('donor-name')),
      );
      expect(donor.controller!.text, 'Maria Santos');

      await tester.enterText(find.byKey(const ValueKey('donation-amount')), '500');
      await tester.ensureVisible(find.byKey(const ValueKey('save-donation')));
      await tester.tap(find.byKey(const ValueKey('save-donation')));
      await tester.pumpAndSettle();
    });

    expect(queries, ['mar']);
    expect(result!['parishionerId'], 'u1');
    expect(result['parishionerName'], 'Maria Santos');
    expect(result['donorName'], 'Maria Santos');
    expect(result['amount'], 500.0);
  });

  testWidgets('clearing the chip unlinks the donation', (tester) async {
    final result = await _openForm(tester, (q) async => [maria], () async {
      await tester.enterText(find.byKey(const ValueKey('parishioner-search')), 'mar');
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('parishioner-option-u1')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('parishioner-clear')));
      await tester.pumpAndSettle();

      await tester.enterText(find.byKey(const ValueKey('donation-amount')), '100');
      await tester.ensureVisible(find.byKey(const ValueKey('save-donation')));
      await tester.tap(find.byKey(const ValueKey('save-donation')));
      await tester.pumpAndSettle();
    });

    expect(result!['parishionerId'], isNull);
    expect(result['parishionerName'], isNull);
  });

  testWidgets('search failure shows a message and saving still works',
      (tester) async {
    final result = await _openForm(tester, (q) async => throw Exception('down'),
        () async {
      await tester.enterText(find.byKey(const ValueKey('parishioner-search')), 'mar');
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();
      expect(find.text("Couldn't search accounts"), findsOneWidget);

      await tester.enterText(find.byKey(const ValueKey('donation-amount')), '50');
      await tester.ensureVisible(find.byKey(const ValueKey('save-donation')));
      await tester.tap(find.byKey(const ValueKey('save-donation')));
      await tester.pumpAndSettle();
    });

    expect(result!['parishionerId'], isNull);
    expect(result['amount'], 50.0);
  });

  testWidgets('search failure shows the backend reason when given',
      (tester) async {
    await _openForm(
        tester,
        (q) async => throw const ParishionerSearchException(
            'Firestore daily read limit reached',
            statusCode: 503), () async {
      await tester.enterText(find.byKey(const ValueKey('parishioner-search')), 'mar');
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();
      expect(find.text('Firestore daily read limit reached'), findsOneWidget);
      expect(find.text("Couldn't search accounts"), findsNothing);
    });
  });

  testWidgets('stale failing search does not wipe newer results',
      (tester) async {
    final pending = <String, Completer<List<ParishionerMatch>>>{};
    await _openForm(tester, (q) {
      final c = Completer<List<ParishionerMatch>>();
      pending[q] = c;
      return c.future;
    }, () async {
      final field = find.byKey(const ValueKey('parishioner-search'));
      await tester.enterText(field, 'mar');
      await tester.pump(const Duration(milliseconds: 350));
      await tester.enterText(field, 'mari');
      await tester.pump(const Duration(milliseconds: 350));
      expect(pending.keys, containsAll(['mar', 'mari']));

      pending['mari']!.complete([maria]);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('parishioner-option-u1')), findsOneWidget);

      pending['mar']!.completeError(Exception('late failure'));
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('parishioner-option-u1')), findsOneWidget);
      expect(find.text("Couldn't search accounts"), findsNothing);
    });
  });

  testWidgets('linking while a search is in flight leaves no stuck spinner',
      (tester) async {
    final pending = <String, Completer<List<ParishionerMatch>>>{};
    await _openForm(tester, (q) {
      final c = Completer<List<ParishionerMatch>>();
      pending[q] = c;
      return c.future;
    }, () async {
      final field = find.byKey(const ValueKey('parishioner-search'));
      await tester.enterText(field, 'mar');
      await tester.pump(const Duration(milliseconds: 350));
      pending['mar']!.complete([maria]);
      await tester.pumpAndSettle();

      // A second search is now in flight while the first result is shown.
      await tester.enterText(field, 'mari');
      await tester.pump(const Duration(milliseconds: 350));
      await tester.tap(find.byKey(const ValueKey('parishioner-option-u1')));
      await tester.pumpAndSettle();

      // The in-flight request resolves after linking, then the user unlinks.
      pending['mari']!.complete([maria]);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('parishioner-clear')));
      // pump (not pumpAndSettle): a stuck spinner animates forever.
      await tester.pump();

      expect(
        find.descendant(
          of: find.byKey(const ValueKey('parishioner-search')),
          matching: find.byType(CircularProgressIndicator),
        ),
        findsNothing,
      );
    });
  });
}
