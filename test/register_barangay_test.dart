import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:parishrecord/providers/household_provider.dart';
import 'package:parishrecord/screens/login/register_screen.dart';

Widget harness(List<String> barangays) {
  return ProviderScope(
    overrides: [
      barangayListProvider.overrideWith((ref) => Stream.value(barangays)),
    ],
    child: const MaterialApp(home: RegisterScreen()),
  );
}

Future<void> tapRegister(WidgetTester tester) async {
  final button = find.widgetWithText(FilledButton, 'Register');
  await tester.ensureVisible(button);
  await tester.tap(button);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('offers the admin barangay list as a dropdown', (tester) async {
    await tester.pumpWidget(harness(['Poblacion', 'San Isidro']));
    await tester.pumpAndSettle();

    final dropdown = find.byType(DropdownButtonFormField<String>);
    expect(dropdown, findsOneWidget);
    await tester.ensureVisible(dropdown);
    await tester.tap(dropdown);
    await tester.pumpAndSettle();
    expect(find.text('San Isidro'), findsWidgets);
  });

  testWidgets('blocks registration until a barangay is chosen', (tester) async {
    await tester.pumpWidget(harness(['Poblacion', 'San Isidro']));
    await tester.pumpAndSettle();

    await tapRegister(tester);
    expect(find.text('Please select a barangay'), findsOneWidget);
  });

  testWidgets('falls back to a required text field when the list is empty',
      (tester) async {
    await tester.pumpWidget(harness(const []));
    await tester.pumpAndSettle();

    expect(find.byType(DropdownButtonFormField<String>), findsNothing);
    expect(find.widgetWithText(TextFormField, 'Barangay'), findsOneWidget);

    await tapRegister(tester);
    expect(find.text('Please select a barangay'), findsOneWidget);
  });
}
