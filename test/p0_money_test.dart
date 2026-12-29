import 'package:flutter_test/flutter_test.dart';
import 'package:hisabmateapp/controllers/shared_expenses_controller.dart';
import 'package:hisabmateapp/models/debt_model.dart';
import 'package:hisabmateapp/models/group_member_model.dart';
import 'package:hisabmateapp/services/money.dart';

void main() {
  test('small percentage splits cannot generate a negative share', () {
    final members = List.generate(
      6,
      (i) => GroupMemberModel(memberId: '$i', name: '$i'),
    );
    final expense = SharedExpensesController().createExpense(
      title: 'Tiny',
      amount: 0.04,
      payer: members.first,
      participants: members,
      splitType: 'percentage',
      splitValues: {for (var i = 0; i < 6; i++) '$i': i == 5 ? 25.0 : 15.0},
    );
    final shares = expense.participants
        .map((p) => moneyMinor(p.share))
        .toList();
    expect(shares, everyElement(greaterThanOrEqualTo(0)));
    expect(shares.fold<int>(0, (a, b) => a + b), 4);
  });
  test(
    'exact split rejects one-cent excess instead of creating negative share',
    () {
      const a = GroupMemberModel(memberId: 'a', name: 'A');
      const b = GroupMemberModel(memberId: 'b', name: 'B');
      expect(
        () => SharedExpensesController().createExpense(
          title: 'Tiny',
          amount: 10,
          payer: a,
          participants: [a, b],
          splitType: 'exact',
          splitValues: {'a': 10.01, 'b': 0},
        ),
        throwsArgumentError,
      );
    },
  );
  test('allocation conserves all units across representative weights', () {
    for (var total = 0; total < 100; total++) {
      final shares = allocateMinor(total, [15, 15, 15, 15, 15, 25]);
      expect(shares.fold<int>(0, (a, b) => a + b), total);
      expect(shares.every((x) => x >= 0), isTrue);
    }
    expect(() => moneyMinor(1.001), throwsArgumentError);
  });
  test('currency balances are never added across denominations', () {
    const debts = [
      DebtModel(
        personName: 'A',
        title: 'Loan',
        direction: 'lent',
        totalAmount: 5000,
        currency: 'PKR',
      ),
      DebtModel(
        personName: 'B',
        title: 'Loan',
        direction: 'lent',
        totalAmount: 100,
        currency: 'USD',
      ),
    ];
    expect(outstandingByCurrency(debts, 'lent'), {'PKR': 500000, 'USD': 10000});
    expect(outstandingLabel(debts, 'lent'), 'PKR 5000.00\nUSD 100.00');
  });
}
