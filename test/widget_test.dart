// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart' as mui;

void main() {
  testWidgets('HisabMate test widget renders', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: Text('HisabMate'))),
    );

    expect(find.text('HisabMate'), findsOneWidget);
  });

  testWidgets('GetMaterialApp provides material_ui MaterialLocalizations', (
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
        home: mui.Scaffold(
          body: mui.Form(
            child: mui.TextFormField(
              decoration: const mui.InputDecoration(
                hintText: 'Enter your email',
              ),
            ),
          ),
        ),
      ),
    );

    expect(tester.takeException(), isNull);
    expect(find.byType(mui.TextFormField), findsOneWidget);
  });
}
