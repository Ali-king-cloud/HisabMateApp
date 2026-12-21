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
}
