import 'package:flutter_test/flutter_test.dart';
import 'package:hisabmateapp/services/ledger.dart';

void main() {
  test('local calendar boundaries across year and leap month', () {
    final w = Window.at(DateTime(2024, 2, 29), Period.month);
    expect(w.contains(DateTime(2024, 2).toUtc()), isTrue);
    expect(w.contains(DateTime(2024, 3).toUtc()), isFalse);
    expect(
      Window.at(DateTime(2025), Period.week).start,
      DateTime(2024, 12, 30),
    );
    expect(Window.at(DateTime(2025), Period.day).end, DateTime(2025, 1, 2));
  });
  test('cached pages, pending duplicates and filters', () {
    final day = DateTime(2026);
    final w = Window.at(day, Period.day);
    final ledger = Ledger();
    expect(ledger.filter(), isEmpty);
    ledger.append(
      LedgerBatch([
        Spending('a', 'Food', 'USD', 101, day, pending: true),
      ], more: true),
      w,
    );
    ledger.append(
      LedgerBatch([
        Spending('a', 'Food', 'USD', 101, day),
        Spending('b', 'Bills', 'PKR', 55, day),
        Spending('c', 'Food', 'USD', 20, w.end),
      ], partial: true),
      w,
    );
    expect(ledger.partial, isTrue);
    expect(ledger.more, isFalse);
    expect(ledger.filter('foo', 'USD').single.pending, isTrue);
    expect(Ledger.totals(ledger.filter()), {'USD': 101, 'PKR': 55});
    expect(parseMinor('0.009'), isNull);
    expect(parseMinor('0.09'), 9);
  });
}
