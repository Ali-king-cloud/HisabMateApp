import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('HisabMate test widget renders', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: Text('HisabMate'))),
    );

    expect(find.text('HisabMate'), findsOneWidget);
  });
}
