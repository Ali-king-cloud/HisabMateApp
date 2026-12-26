import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:hisabmateapp/screens/demo_mode_screen.dart';
import 'package:material_ui/material_ui.dart' as mui;

void main() {
  testWidgets('demo mode shows sample data and records repayments', (
    tester,
  ) async {
    await tester.pumpWidget(
      GetMaterialApp(
        localizationsDelegates: const [
          mui.DefaultMaterialLocalizations.delegate,
        ],
        builder: (context, child) {
          return mui.Theme(
            data: mui.ThemeData(primarySwatch: mui.Colors.green),
            child: mui.ScaffoldMessenger(
              child: child ?? const mui.SizedBox.shrink(),
            ),
          );
        },
        home: const DemoModeScreen(),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      find.text('DEMO MODE  ·  Sample data only; changes are not saved'),
      findsOneWidget,
    );
    expect(find.text('PKR 11,000'), findsOneWidget);

    await tester.tap(find.text('Debts').last);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Record payment').first);
    await tester.tap(find.text('Record payment').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save payment'));
    await tester.pumpAndSettle();

    expect(find.text('Settled'), findsOneWidget);
  });

  testWidgets('demo mode validates payment inline and adds local expense', (
    tester,
  ) async {
    await tester.pumpWidget(
      GetMaterialApp(
        localizationsDelegates: const [
          mui.DefaultMaterialLocalizations.delegate,
        ],
        builder: (context, child) {
          return mui.Theme(
            data: mui.ThemeData(primarySwatch: mui.Colors.green),
            child: mui.ScaffoldMessenger(
              child: child ?? const mui.SizedBox.shrink(),
            ),
          );
        },
        home: const DemoModeScreen(),
      ),
    );
    await tester.pumpAndSettle();

    // Add a demo expense and ensure no TextEditingController disposal crash occurs.
    await tester.tap(find.text('Add expense'));
    await tester.pumpAndSettle();

    final fields = find.byType(mui.TextFormField);
    await tester.enterText(fields.at(0), 'Team Lunch');
    await tester.enterText(fields.at(1), '2,500');
    await tester.tap(find.text('Add expense').last);
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('Team Lunch'), findsWidgets);

    // Switch to Debts tab and validate excessive payment inline inside dialog.
    await tester.tap(find.text('Debts').last);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Record payment').first);
    await tester.tap(find.text('Record payment').first);
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(mui.TextFormField).first, '99999');
    await tester.tap(find.text('Save payment'));
    await tester.pump();

    expect(find.textContaining('Enter an amount up to'), findsOneWidget);

    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
