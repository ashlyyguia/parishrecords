import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:parishrecord/utils/request_filter.dart';
import 'package:parishrecord/widgets/request_filter_bar.dart';

void main() {
  Future<List<RequestFilter>> pump(
    WidgetTester tester,
    RequestFilter filter,
    TextEditingController ctrl,
  ) async {
    final changes = <RequestFilter>[];
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: RequestFilterBar(
            filter: filter,
            searchController: ctrl,
            onChanged: changes.add,
          ),
        ),
      ),
    ));
    return changes;
  }

  testWidgets('tapping a type chip sets the type', (tester) async {
    final changes = await pump(tester, const RequestFilter(), TextEditingController());
    await tester.tap(find.text('Marriage'));
    expect(changes.single.type, 'marriage');
  });

  testWidgets('tapping a status chip sets the status', (tester) async {
    final changes = await pump(tester, const RequestFilter(), TextEditingController());
    await tester.tap(find.text('Pending for Payment'));
    expect(changes.single.status, 'pending_payment');
  });

  testWidgets('typing updates the query', (tester) async {
    final changes = await pump(tester, const RequestFilter(), TextEditingController());
    await tester.enterText(find.byType(TextField), 'maria');
    expect(changes.last.query, 'maria');
  });

  testWidgets('Clear filters shows only when active and resets everything',
      (tester) async {
    await pump(tester, const RequestFilter(), TextEditingController());
    expect(find.text('Clear filters'), findsNothing);

    final ctrl = TextEditingController(text: 'maria');
    final changes = await pump(
      tester,
      const RequestFilter(query: 'maria', type: 'baptism'),
      ctrl,
    );
    await tester.tap(find.text('Clear filters'));
    expect(changes.single.isActive, isFalse);
    expect(ctrl.text, isEmpty);
  });

  testWidgets('phone width keeps chips on one scrollable line each',
      (tester) async {
    tester.view.physicalSize = const Size(375, 812);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final changes =
        await pump(tester, const RequestFilter(), TextEditingController());
    expect(tester.takeException(), isNull);

    Finder hScroll(String label) => find.ancestor(
          of: find.text(label),
          matching: find.byWidgetPredicate(
            (w) =>
                w is SingleChildScrollView &&
                w.scrollDirection == Axis.horizontal,
          ),
        );
    expect(hScroll('Pending'), findsOneWidget);
    expect(hScroll('Baptism'), findsOneWidget);

    await tester.tap(find.text('Pending'));
    expect(changes.single.status, 'pending');
  });
}
