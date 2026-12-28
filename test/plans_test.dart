import 'package:flutter_test/flutter_test.dart';
import 'package:hisabmateapp/services/plans.dart';
import 'package:hisabmateapp/services/ledger.dart';

void main() {
  test('monthly anchor survives leap years, missed bills and reload', () {
    final bill = Plan(
      'a',
      'Rent',
      'PKR',
      100,
      Period.month,
      anchor: DateTime(2024, 1, 31),
      index: 1,
    );
    expect(bill.due, DateTime(2024, 2, 29));
    expect(bill.occurrence(2), DateTime(2024, 3, 31));
    expect(bill.occurrence(13), DateTime(2025, 2, 28));
    expect(bill.dueBy(DateTime(2026)), isTrue);
    expect(Plan.read('a', bill.toMap()).occurrenceId, 'bill_a_2024-02-29');
    expect(strictDay('2025-02-29'), isNull);
  });
  test('budget threshold by currency category and period', () {
    final b = Plan('b', 'Food', 'USD', 100, Period.week);
    final day = DateTime(2026, 1, 5);
    expect(
      b.spent([
        Spending('1', 'food', 'USD', 80, day),
        Spending('2', 'Food', 'PKR', 60, day),
        Spending('3', 'Food', 'USD', 50, DateTime(2026, 1, 4)),
      ], day),
      80,
    );
    expect(b.alert(79), isFalse);
    expect(b.alert(80), isTrue);
  });
}
