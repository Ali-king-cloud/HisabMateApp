import 'package:flutter_test/flutter_test.dart';
import 'package:hisabmateapp/models/expense_model.dart';
import 'package:hisabmateapp/models/group_member_model.dart';
import 'package:hisabmateapp/models/member_split_model.dart';
import 'package:hisabmateapp/services/debt_simplifier.dart';

void main() {
  const members = <GroupMemberModel>[
    GroupMemberModel(memberId: 'sara', name: 'Sara'),
    GroupMemberModel(memberId: 'ali', name: 'Ali'),
    GroupMemberModel(memberId: 'noor', name: 'Noor'),
  ];

  test('integer balances conserve each currency and reject damaged splits', () {
    ExpenseModel row(String currency, double amount) => ExpenseModel(
      currency: currency,
      title: 'Food',
      amount: amount,
      payerMemberId: 'ali',
      payerName: 'Ali',
      participants: const [
        MemberSplitModel(memberId: 'sara', name: 'Sara', share: 0.03),
      ],
    );
    final groups = DebtSimplifier.grouped(
      expenses: [row('USD', 0.03), row('PKR', 0.03)],
      members: members,
      settlements: [],
      groupCurrency: 'PKR',
    );
    expect(groups.keys, containsAll(['USD', 'PKR']));
    for (final g in groups.values) {
      expect(g.values.reduce((a, b) => a + b), 0);
      expect(
        DebtSimplifier.simplifyMinor(
          balances: g,
          members: members,
        ).single.amount,
        0.03,
      );
    }
    expect(
      () => DebtSimplifier.grouped(
        expenses: [row('PKR', 0.04)],
        members: members,
        settlements: [],
        groupCurrency: 'PKR',
      ),
      throwsStateError,
    );
  });
  test('calculates balances and suggests group transfers', () {
    const expenses = <ExpenseModel>[
      ExpenseModel(
        title: 'Dinner',
        amount: 90,
        payerMemberId: 'sara',
        payerName: 'Sara',
        participants: <MemberSplitModel>[
          MemberSplitModel(memberId: 'sara', name: 'Sara', share: 30),
          MemberSplitModel(memberId: 'ali', name: 'Ali', share: 30),
          MemberSplitModel(memberId: 'noor', name: 'Noor', share: 30),
        ],
      ),
    ];

    final balances = DebtSimplifier.calculateNetBalances(
      expenses: expenses,
      members: members,
      settlements: const <Map<String, dynamic>>[],
    );
    final suggestions = DebtSimplifier.simplify(
      netBalances: balances,
      members: members,
    );

    expect(balances, <String, double>{'sara': 60, 'ali': -30, 'noor': -30});
    expect(suggestions, hasLength(2));
    expect(
      suggestions.map((suggestion) => suggestion.amount),
      everyElement(30),
    );
    expect(
      suggestions.every((suggestion) => suggestion.toMemberId == 'sara'),
      isTrue,
    );
  });

  test('applies prior settlements before proposing new transfers', () {
    final balances = DebtSimplifier.calculateNetBalances(
      expenses: const <ExpenseModel>[
        ExpenseModel(
          title: 'Dinner',
          amount: 90,
          payerMemberId: 'sara',
          payerName: 'Sara',
          participants: <MemberSplitModel>[
            MemberSplitModel(memberId: 'sara', name: 'Sara', share: 30),
            MemberSplitModel(memberId: 'ali', name: 'Ali', share: 30),
            MemberSplitModel(memberId: 'noor', name: 'Noor', share: 30),
          ],
        ),
      ],
      members: members,
      settlements: const <Map<String, dynamic>>[
        <String, dynamic>{
          'fromMemberId': 'ali',
          'toMemberId': 'sara',
          'amount': 10,
        },
      ],
    );
    final suggestions = DebtSimplifier.simplify(
      netBalances: balances,
      members: members,
    );

    expect(balances, <String, double>{'sara': 50, 'ali': -20, 'noor': -30});
    expect(suggestions, hasLength(2));
    expect(
      suggestions.fold<double>(0, (sum, suggestion) => sum + suggestion.amount),
      50,
    );
  });
}
