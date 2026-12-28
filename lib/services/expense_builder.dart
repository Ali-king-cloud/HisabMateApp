import '../models/expense_model.dart';
import '../models/group_member_model.dart';
import '../models/member_split_model.dart';
import 'money.dart';

/// Pure split construction shared by manual entry and Smart Entry.
mixin ExpenseBuilder {
  ExpenseModel createExpense({
    required String title,
    required double amount,
    required GroupMemberModel payer,
    required List<GroupMemberModel> participants,
    String currency = 'PKR',
    String splitType = 'equal',
    Map<String, double> splitValues = const <String, double>{},
    String category = 'other',
    DateTime? date,
    String? notes,
  }) {
    final cleanTitle = title.trim();
    if (cleanTitle.isEmpty || !amount.isFinite || amount <= 0) {
      throw ArgumentError('A title and positive amount are required.');
    }
    final total = moneyMinor(amount);
    if (total <= 0 ||
        (payer.memberId?.trim().isEmpty ?? true) ||
        !RegExp(r'^[A-Z]{3}$').hasMatch(currency)) {
      throw ArgumentError('Valid amount and payer required.');
    }
    if (participants.isEmpty || participants.length > 100) {
      throw ArgumentError('At least one participant is required.');
    }
    if (participants.any((member) => member.memberId?.trim().isEmpty ?? true) ||
        participants.map((member) => member.memberId).toSet().length !=
            participants.length) {
      throw ArgumentError('Every participant must have a member ID.');
    }

    final shares = switch (splitType) {
      'equal' => allocateMinor(total, List.filled(participants.length, 1)),
      'exact' => _exactShares(total, participants, splitValues),
      'percentage' => _percentageShares(total, participants, splitValues),
      _ => throw ArgumentError('Unsupported split type: $splitType.'),
    };
    return ExpenseModel(
      title: cleanTitle,
      amount: total / 100,
      currency: currency,
      payerName: payer.name,
      payerMemberId: payer.memberId,
      participants: participants
          .asMap()
          .entries
          .map(
            (entry) => MemberSplitModel(
              memberId: entry.value.memberId,
              name: entry.value.name,
              share: shares[entry.key] / 100,
            ),
          )
          .toList(),
      splitType: splitType,
      category: category,
      date: date ?? DateTime.now(),
      notes: notes?.trim().isEmpty == true ? null : notes?.trim(),
    );
  }

  List<int> _exactShares(
    int total,
    List<GroupMemberModel> participants,
    Map<String, double> values,
  ) {
    final shares = participants.map((member) {
      final value = values[member.memberId];
      if (value == null || value < 0) {
        throw ArgumentError('Invalid exact share.');
      }
      return moneyMinor(value);
    }).toList();
    if (shares.fold<int>(0, (a, b) => a + b) != total) {
      throw ArgumentError('Exact shares must add up to the total amount.');
    }
    return shares;
  }

  List<int> _percentageShares(
    int total,
    List<GroupMemberModel> participants,
    Map<String, double> values,
  ) {
    final weights = participants.map((member) {
      final value = values[member.memberId];
      if (value == null || value < 0 || value > 100) {
        throw ArgumentError('Invalid percentage.');
      }
      return moneyMinor(value); // Percentage basis points.
    }).toList();
    if (weights.fold<int>(0, (a, b) => a + b) != 10000) {
      throw ArgumentError('Participant percentages must add up to 100%.');
    }
    return allocateMinor(total, weights);
  }
}
