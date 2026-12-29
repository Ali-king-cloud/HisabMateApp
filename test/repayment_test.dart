import 'package:flutter_test/flutter_test.dart';
import 'package:hisabmateapp/services/money.dart';
import 'package:hisabmateapp/models/debt_model.dart';

void main() {
  test('retry checks the new balance and cannot overpay', () {
    final d = DebtModel.fromMap({
      'totalAmountMinor': 101,
      'paidAmountMinor': 45,
      'direction': 'borrowed',
      'currency': 'USD',
    });
    expect(validatedPayment(d, 55, DateTime.now()), 100);
    expect(() => validatedPayment(d, 57, DateTime.now()), throwsStateError);
    expect(
      () => validatedPayment(d.withPaymentPending(), 1, DateTime.now()),
      throwsStateError,
    );
    final updated = DebtModel.fromMap({
      ...d.toMap(),
      'paidAmountMinor': 100,
      'remainingAmountMinor': 1,
    });
    expect(
      () => validatedPayment(updated, 55, DateTime.now()),
      throwsStateError,
    );
    expect(validatedPayment(updated, 1, DateTime.now()), 101);
  });
  test('dated loans sort before undated ones', () {
    final rows = [
      for (final day in [null, 5, 1])
        DebtModel.fromMap({if (day != null) 'dueDate': DateTime(2026, 1, day)}),
    ]..sort(dueFirst);
    expect(rows.first.dueDate!.day, 1);
    expect(rows.last.dueDate, isNull);
  });
}
