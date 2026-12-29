import 'package:flutter_test/flutter_test.dart';
import 'package:hisabmateapp/services/ledger.dart';
import 'package:hisabmateapp/services/debt_simplifier.dart';
import 'package:hisabmateapp/models/expense_model.dart';
import 'package:hisabmateapp/models/group_member_model.dart';
import 'package:hisabmateapp/models/member_split_model.dart';

void main() {
  test('synthetic ledger and group diagnostic', () {
    final start = DateTime(2026, 1);
    final window = Window.at(start, Period.month);
    const count = 12000;
    final batches = [
      for (var n = 0; n < count; n += 60)
        LedgerBatch([
          for (var i = n; i < n + 60; i++)
            Spending(
              'id$i',
              i.isEven ? 'Food' : 'Bills',
              i.isEven ? 'USD' : 'PKR',
              101,
              start.add(Duration(minutes: i)),
            ),
        ]),
    ];
    final members = [
      for (var i = 0; i < 100; i++)
        GroupMemberModel(memberId: 'm$i', name: 'Member $i'),
    ];
    final expenses = [
      for (var i = 0; i < 5000; i++)
        ExpenseModel(
          title: 'Dinner',
          amount: 1,
          payerName: 'Member 0',
          payerMemberId: 'm0',
          currency: i.isEven ? 'PKR' : 'USD',
          participants: [
            for (var j = 0; j < 10; j++)
              MemberSplitModel(
                name: 'Member ${(i + j) % 100}',
                memberId: 'm${(i + j) % 100}',
                share: 0.1,
              ),
          ],
        ),
    ];
    final ledgerTimes = <int>[], groupTimes = <int>[];
    for (var i = 0; i < 11; i++) {
      final watch = Stopwatch()..start();
      final ledger = Ledger();
      for (final batch in batches) {
        ledger.append(batch, window);
      }
      final totals = Ledger.totals(ledger.filter('Food', 'USD'));
      if (i > 0) ledgerTimes.add(watch.elapsedMicroseconds);
      expect(totals, {'USD': 606000});
      watch.reset();
      final grouped = DebtSimplifier.grouped(
        expenses: expenses,
        members: members,
        settlements: [],
        groupCurrency: 'PKR',
      );
      for (final row in grouped.values) {
        final transfers = DebtSimplifier.simplifyMinor(
          balances: row,
          members: members,
        );
        for (final t in transfers) {
          final cents = (t.amount * 100).round();
          row[t.fromMemberId] = row[t.fromMemberId]! + cents;
          row[t.toMemberId] = row[t.toMemberId]! - cents;
        }
      }
      if (i > 0) groupTimes.add(watch.elapsedMicroseconds);
      for (final row in grouped.values) {
        expect(row.values, everyElement(0));
      }
    }
    ledgerTimes.sort();
    groupTimes.sort();
    printOnFailure('Ledger $ledgerTimes, groups $groupTimes');
    // ignore: avoid_print
    print(
      'Warm host elapsed microseconds (sorted) ledger $ledgerTimes groups $groupTimes',
    );
  });
}
