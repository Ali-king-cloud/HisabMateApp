import 'package:flutter_test/flutter_test.dart';
import 'package:hisabmateapp/controllers/shared_expenses_controller.dart';

void main() {
  group('SharedExpensesController', () {
    test('rejects duplicate member names without changing the member list', () {
      final controller = SharedExpensesController();

      expect(controller.addMember('  Sara  '), isTrue);
      expect(controller.addMember('sArA'), isFalse);
      expect(controller.members, <String>['Sara']);
    });

    test('creates an equal split expense for selected participants', () {
      final controller = SharedExpensesController();

      final expense = controller.createExpense(
        title: 'Dinner',
        amount: 90,
        payer: 'Sara',
        participants: <String>{'Sara', 'Ali', 'Noor'},
      );

      expect(expense['title'], 'Dinner');
      expect(expense['payer'], 'Sara');
      expect(expense['amount'], 90);
      expect(expense['participants'], <Map<String, dynamic>>[
        <String, dynamic>{'name': 'Sara', 'share': 30},
        <String, dynamic>{'name': 'Ali', 'share': 30},
        <String, dynamic>{'name': 'Noor', 'share': 30},
      ]);
      expect(expense['date'], isA<String>());
    });
  });
}
