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

  static Map<String, double> calculateNetBalances({
    required List<ExpenseModel> expenses,
    required List<GroupMemberModel> members,
    required List<Map<String, dynamic>> settlements,
  }) {
    final balances = <String, double>{
      for (final member in members)
        if (member.memberId != null) member.memberId!: 0,
    };
    final memberByName = <String, String>{
      for (final member in members)
        if (member.memberId != null) member.name.trim().toLowerCase():
            member.memberId!,
    };

    for (final expense in expenses) {
      final payerId =
          expense.payerMemberId ??
          memberByName[expense.payerName.trim().toLowerCase()];
      if (payerId != null) {
        balances[payerId] = (balances[payerId] ?? 0) + expense.amount;
      }
      for (final participant in expense.participants) {
        final memberId =
            participant.memberId ??
            memberByName[participant.name.trim().toLowerCase()];
        if (memberId != null) {
          balances[memberId] = (balances[memberId] ?? 0) - participant.share;
        }
      }
    }

    for (final settlement in settlements) {
      final fromId = settlement['fromMemberId'] as String?;
      final toId = settlement['toMemberId'] as String?;
      final amount = (settlement['amount'] as num?)?.toDouble() ?? 0;
      if (fromId != null && balances.containsKey(fromId)) {
        balances[fromId] = balances[fromId]! + amount;
      }
      if (toId != null && balances.containsKey(toId)) {
        balances[toId] = balances[toId]! - amount;
      }
    }
    return balances;
  }

  static List<SettlementSuggestion> simplify({
    required Map<String, double> netBalances,
    required List<GroupMemberModel> members,
  }) {
    final names = <String, String>{
      for (final member in members)
        if (member.memberId != null) member.memberId!: member.name,
    };
    final creditors = <_Balance>[];
    final debtors = <_Balance>[];

    for (final entry in netBalances.entries) {
      final cents = (entry.value * 100).round();
      if (cents > 0) {
        creditors.add(_Balance(entry.key, cents));
      } else if (cents < 0) {
        debtors.add(_Balance(entry.key, -cents));
      }
    }
    creditors.sort((left, right) => right.cents.compareTo(left.cents));
    debtors.sort((left, right) => right.cents.compareTo(left.cents));

    final suggestions = <SettlementSuggestion>[];
    var debtorIndex = 0;
    var creditorIndex = 0;
    while (debtorIndex < debtors.length &&
        creditorIndex < creditors.length) {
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
