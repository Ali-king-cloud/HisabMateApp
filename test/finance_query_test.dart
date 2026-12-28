import 'package:flutter_test/flutter_test.dart';
import 'package:hisabmateapp/models/borrowed_item_model.dart';
import 'package:hisabmateapp/models/debt_model.dart';
import 'package:hisabmateapp/services/smart_entry/finance_query.dart';

void main() {
  test('conflicting currency and date qualifiers require clarification', () {
    for (final q in [
      'Who owes me in PKR in USD?',
      'How much do I owe Ali tomorrow?',
      'Due next 3 days',
    ]) {
      expect(
        FinanceQuery.parse(q)?.kind,
        FinanceQuestionKind.clarify,
        reason: q,
      );
    }
  });
  final now = DateTime(2026, 12, 28, 12);
  DebtModel debt(
    String person,
    String direction,
    String currency,
    double total, {
    double paid = 0,
    DateTime? due,
    String status = 'pending',
  }) => DebtModel(
    personName: person,
    title: 'Loan',
    direction: direction,
    currency: currency,
    totalAmount: total,
    paidAmount: paid,
    dueDate: due,
    status: status,
  );
  test('Roman Urdu and Urdu distinguish payables from receivables', () {
    expect(FinanceQuery.parse('Ali ne kitne paise dene hain?')!.person, 'ali');
    expect(
      FinanceQuery.parse('Mujhe kitne paise dene hain')!.kind,
      FinanceQuestionKind.iOwe,
    );
    expect(
      FinanceQuery.parse('مجھے کتنے پیسے لینے ہیں؟')!.kind,
      FinanceQuestionKind.owedToMe,
    );
    expect(FinanceQuery.parse('I lent Ali 500'), isNull);
    expect(
      FinanceQuery.parse('Who owes me? also add 500')!.kind,
      FinanceQuestionKind.unsupported,
    );
  });
  test('missing records are not reported as zero balance', () {
    final answer = FinanceQuery.answer(
      FinanceQuery.parse('Who owes me')!,
      now: now,
    );
    expect(answer.lines.single, contains('unavailable'));
  });
  test('aliases match exact names, currency and direction remain separate', () {
    final rows = [
      debt('Ahmed Khan', 'lent', 'PKR', 100.25, paid: 10.25),
      debt('Ahmed Khan', 'lent', 'USD', 2),
      debt('Ahmed Khan', 'borrowed', 'PKR', 300),
      debt('Ahmed', 'lent', 'PKR', 600),
      debt('Ahmed Khan', 'lent', 'PKR', 900, status: 'paid'),
    ];
    final a = FinanceQuery.answer(
      FinanceQuery.parse('How much does bro owe me?')!,
      now: now,
      debts: rows,
      aliases: {'bro': 'Ahmed Khan'},
      pendingCount: 0,
    );
    expect(a.lines, contains('Receivable • PKR 90.00'));
    expect(a.lines, contains('Receivable • USD 2.00'));
    expect(a.lines.join(' '), isNot(contains('600')));
    expect(a.lines.join(' '), isNot(contains('Payable')));
  });
  test(
    'overdue excludes today; upcoming includes today and excludes day seven',
    () {
      final rows = [
        debt('Yesterday', 'lent', 'PKR', 10, due: DateTime(2026, 12, 27)),
        debt('Today', 'borrowed', 'PKR', 20, due: DateTime(2026, 12, 28)),
        debt('Last day', 'lent', 'USD', 30, due: DateTime(2027, 1, 3)),
        debt('Outside', 'lent', 'PKR', 40, due: DateTime(2027, 1, 4)),
      ];
      final overdue = FinanceQuery.answer(
        FinanceQuery.parse('Overdue debts')!,
        now: now,
        debts: rows,
      );
      expect(overdue.lines.join(' '), contains('Yesterday'));
      expect(overdue.lines.join(' '), isNot(contains('Today')));
      final upcoming = FinanceQuery.answer(
        FinanceQuery.parse('Due next 7 days')!,
        now: now,
        debts: rows,
      );
      expect(upcoming.lines, contains('Payable • PKR 20.00'));
      expect(upcoming.lines, contains('Receivable • USD 30.00'));
      expect(upcoming.lines.join(' '), isNot(contains('Outside')));
    },
  );
  test('items filter direction and exclude returned records', () {
    final a = FinanceQuery.answer(
      FinanceQuery.parse('Show borrowed items')!,
      now: now,
      items: const [
        BorrowedItemModel(
          itemName: 'Book',
          personName: 'Ali',
          direction: 'borrowed',
        ),
        BorrowedItemModel(
          itemName: 'Cable',
          personName: 'Ali',
          direction: 'lent',
        ),
        BorrowedItemModel(
          itemName: 'Pen',
          personName: 'Ali',
          direction: 'borrowed',
          status: 'returned',
        ),
      ],
    );
    expect(a.lines.single, contains('Book'));
  });
  test('unknown pending state does not fabricate a count', () {
    expect(
      FinanceQuery.answer(
        FinanceQuery.parse('pending sync')!,
        now: now,
      ).lines.single,
      contains('unavailable'),
    );
    expect(
      FinanceQuery.answer(
        FinanceQuery.parse('pending sync')!,
        now: now,
        pendingCount: 2,
      ).lines.single,
      startsWith('2'),
    );
  });
}
