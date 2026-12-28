import 'money.dart';
import '../models/expense_model.dart';
import '../models/group_member_model.dart';

class SettlementSuggestion {
  const SettlementSuggestion({
    required this.fromMemberId,
    required this.fromName,
    required this.toMemberId,
    required this.toName,
    required this.amount,
  });

  final String fromMemberId;
  final String fromName;
  final String toMemberId;
  final String toName;
  final double amount;
}

class DebtSimplifier {
  const DebtSimplifier._();

  static Map<String, Map<String, int>> grouped({
    required List<ExpenseModel> expenses,
    required List<GroupMemberModel> members,
    required List<Map<String, dynamic>> settlements,
    required String groupCurrency,
  }) {
    final result = <String, Map<String, int>>{};
    final ids = {
      for (final m in members)
        if (m.memberId != null) m.memberId!,
    };
    if (ids.length != members.length) {
      throw StateError('Review group membership.');
    }
    final byName = <String, List<String>>{};
    for (final m in members) {
      (byName[m.name.trim().toLowerCase()] ??= []).add(m.memberId!);
    }
    String resolve(String? id, String name) {
      if (id != null && ids.contains(id)) return id;
      final matches = byName[name.trim().toLowerCase()];
      if (id == null && matches?.length == 1) return matches!.single;
      throw StateError('Missing or ambiguous member.');
    }

    Map<String, int> bucket(String code) {
      if (!RegExp(r'^[A-Z]{3}$').hasMatch(code)) {
        throw StateError('Review currency.');
      }
      return result[code] ??= {for (final id in ids) id: 0};
    }

    bucket(groupCurrency);
    for (final e in expenses) {
      final balances = bucket(e.currency);
      final payer = resolve(e.payerMemberId, e.payerName);
      final total = moneyMinor(e.amount);
      if (total <= 0) throw StateError('Review total.');
      balances[payer] = balances[payer]! + total;
      final seen = <String>{};
      var left = total;
      for (final p in e.participants) {
        final id = resolve(p.memberId, p.name);
        final share = moneyMinor(p.share);
        if (!seen.add(id) || share < 0) {
          throw StateError('Review participants.');
        }
        balances[id] = balances[id]! - share;
        left -= share;
      }
      if (left != 0) throw StateError('Review split.');
    }
    for (final s in settlements) {
      final balances = bucket(s['currency'] as String? ?? groupCurrency);
      final from = resolve(
        s['fromMemberId'] as String?,
        s['fromName'] as String? ?? '',
      );
      final to = resolve(
        s['toMemberId'] as String?,
        s['toName'] as String? ?? '',
      );
      final amount = moneyMinor(s['amount'] as num? ?? 0);
      if (amount <= 0 || from == to) throw StateError('Invalid settlement.');
      balances[from] = balances[from]! + amount;
      balances[to] = balances[to]! - amount;
    }
    for (final row in result.values) {
      if (row.values.fold<int>(0, (a, b) => a + b) != 0) {
        throw StateError('Unbalanced group.');
      }
    }
    return result;
  }

  static Map<String, double> calculateNetBalances({
    required List<ExpenseModel> expenses,
    required List<GroupMemberModel> members,
    required List<Map<String, dynamic>> settlements,
  }) {
    final groups = grouped(
      expenses: expenses,
      members: members,
      settlements: settlements,
      groupCurrency: expenses.firstOrNull?.currency ?? 'PKR',
    );
    if (groups.length != 1) throw StateError('Select one currency.');
    return groups.values.single.map((id, n) => MapEntry(id, n / 100));
  }

  static List<SettlementSuggestion> simplifyMinor({
    required Map<String, int> balances,
    required List<GroupMemberModel> members,
  }) {
    if (balances.values.fold<int>(0, (a, b) => a + b) != 0) {
      throw StateError('Unbalanced group.');
    }
    return _transfers(balances, members);
  }

  static List<SettlementSuggestion> simplify({
    required Map<String, double> netBalances,
    required List<GroupMemberModel> members,
  }) {
    return simplifyMinor(
      balances: netBalances.map((id, n) => MapEntry(id, moneyMinor(n))),
      members: members,
    );
  }

  static List<SettlementSuggestion> _transfers(
    Map<String, int> netBalances,
    List<GroupMemberModel> members,
  ) {
    final names = <String, String>{
      for (final member in members)
        if (member.memberId != null) member.memberId!: member.name,
    };
    final creditors = <_Balance>[];
    final debtors = <_Balance>[];

    for (final entry in netBalances.entries) {
      final cents = entry.value;
      if (cents > 0) {
        creditors.add(_Balance(entry.key, cents));
      } else if (cents < 0) {
        debtors.add(_Balance(entry.key, -cents));
      }
    }
    creditors.sort(
      (left, right) => right.cents == left.cents
          ? left.memberId.compareTo(right.memberId)
          : right.cents.compareTo(left.cents),
    );
    debtors.sort(
      (left, right) => right.cents == left.cents
          ? left.memberId.compareTo(right.memberId)
          : right.cents.compareTo(left.cents),
    );

    final suggestions = <SettlementSuggestion>[];
    var debtorIndex = 0;
    var creditorIndex = 0;
    while (debtorIndex < debtors.length && creditorIndex < creditors.length) {
      final debtor = debtors[debtorIndex];
      final creditor = creditors[creditorIndex];
      final cents = debtor.cents < creditor.cents
          ? debtor.cents
          : creditor.cents;
      if (cents > 0) {
        suggestions.add(
          SettlementSuggestion(
            fromMemberId: debtor.memberId,
            fromName: names[debtor.memberId] ?? 'Unknown',
            toMemberId: creditor.memberId,
            toName: names[creditor.memberId] ?? 'Unknown',
            amount: cents / 100,
          ),
        );
        debtor.cents -= cents;
        creditor.cents -= cents;
      }
      if (debtor.cents == 0) debtorIndex++;
      if (creditor.cents == 0) creditorIndex++;
    }
    return suggestions;
  }
}

class _Balance {
  _Balance(this.memberId, this.cents);

  final String memberId;
  int cents;
}
