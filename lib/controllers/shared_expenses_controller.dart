import 'package:cloud_firestore/cloud_firestore.dart';

import '../database/firestore_database.dart';
import '../models/expense_model.dart';
import '../models/group_member_model.dart';
import '../models/group_model.dart';
import '../models/user_directory_model.dart';
import '../models/member_split_model.dart';
import '../services/debt_simplifier.dart';

class SharedExpensesController {
  SharedExpensesController({FirestoreDatabase? firestoreDatabase})
    : _database = firestoreDatabase;

  FirestoreDatabase? _database;
  FirestoreDatabase get _db => _database ??= FirestoreDatabase();

  Stream<List<GroupModel>> watchGroups() => _db.watchMyGroups();

  Stream<List<GroupMemberModel>> watchMembers(String groupId) {
    return _db.watchGroupMembers(groupId);
  }

  Stream<List<ExpenseModel>> watchExpenses(String groupId) {
    return _db.watchGroupExpenses(groupId);
  }

  Future<String> createGroup(String name) {
    final trimmedName = name.trim();
    if (trimmedName.isEmpty) {
      throw ArgumentError('A group name is required.');
    }
    return _db.createGroup(GroupModel(name: trimmedName));
  }

  Future<String> addMember(String groupId, String name) {
    final trimmedName = name.trim();
    if (trimmedName.isEmpty) {
      throw ArgumentError('A member name is required.');
    }
    return _db.addGroupMember(groupId, GroupMemberModel(name: trimmedName));
  }

  Future<String> addFriendMember(String groupId, UserDirectoryModel friend) {
    return _db.addGroupFriend(groupId, friend);
  }

  Future<void> deleteMember(String groupId, String memberId) {
    return _db.deleteGroupMember(groupId, memberId);
  }

  Future<String> addExpense(
    String groupId,
    ExpenseModel expense, {
    bool background = false,
  }) {
    return _db.addGroupExpense(groupId, expense, background: background);
  }

  Future<bool> isExpensePendingSync(String expenseId) {
    return _db.isPendingWrite('group_expense_$expenseId');
  }

  Stream<QuerySnapshot<Map<String, dynamic>>> watchSettlements(String groupId) {
    return _db.watchGroupSettlements(groupId);
  }

  Future<String> recordSettlement(
    String groupId, {
    required SettlementSuggestion suggestion,
    required String currency,
    required String paymentMethod,
  }) {
    if (suggestion.amount <= 0 ||
        !suggestion.amount.isFinite ||
        suggestion.fromMemberId == suggestion.toMemberId) {
      throw ArgumentError('A settlement must be a positive transfer.');
    }
    return _db.addGroupSettlement(groupId, <String, dynamic>{
      'fromMemberId': suggestion.fromMemberId,
      'fromName': suggestion.fromName,
      'toMemberId': suggestion.toMemberId,
      'toName': suggestion.toName,
      'amount': suggestion.amount,
      'currency': currency,
      'paymentMethod': paymentMethod,
    });
  }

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
    if (participants.isEmpty) {
      throw ArgumentError('At least one participant is required.');
    }
    if (participants.any((member) => member.memberId == null)) {
      throw ArgumentError('Every participant must have a member ID.');
    }

    final shares = switch (splitType) {
      'equal' => _equalShares(amount, participants.length),
      'exact' => _exactShares(amount, participants, splitValues),
      'percentage' => _percentageShares(amount, participants, splitValues),
      _ => throw ArgumentError('Unsupported split type: $splitType.'),
    };
    return ExpenseModel(
      title: cleanTitle,
      amount: amount,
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
              share: shares[entry.key],
            ),
          )
          .toList(),
      splitType: splitType,
      category: category,
      date: date ?? DateTime.now(),
      notes: notes?.trim().isEmpty == true ? null : notes?.trim(),
    );
  }

  List<double> _equalShares(double amount, int participantCount) {
    final totalCents = (amount * 100).round();
    final baseCents = totalCents ~/ participantCount;
    final remainder = totalCents % participantCount;
    return List<double>.generate(
      participantCount,
      (index) => (baseCents + (index < remainder ? 1 : 0)) / 100,
    );
  }

  List<double> _exactShares(
    double amount,
    List<GroupMemberModel> participants,
    Map<String, double> values,
  ) {
    final shares = participants.map((member) {
      final value = values[member.memberId];
      if (value == null || !value.isFinite || value < 0) {
        throw ArgumentError('Enter a valid amount for every participant.');
      }
      return (value * 100).round() / 100;
    }).toList();
    final total = shares.fold<double>(0, (acc, share) => acc + share);
    if ((total - amount).abs() > 0.010001) {
      throw ArgumentError('Exact shares must add up to the total amount.');
    }
    shares[shares.length - 1] += amount - total;
    return shares;
  }

  List<double> _percentageShares(
    double amount,
    List<GroupMemberModel> participants,
    Map<String, double> values,
  ) {
    final percentages = participants.map((member) {
      final value = values[member.memberId];
      if (value == null || !value.isFinite || value < 0) {
        throw ArgumentError('Enter a valid percentage for every participant.');
      }
      return value;
    }).toList();
    final totalPercentage = percentages.fold<double>(
      0,
      (acc, value) => acc + value,
    );
    if ((totalPercentage - 100).abs() > 0.010001) {
      throw ArgumentError('Participant percentages must add up to 100%.');
    }

    final shares = <double>[];
    var allocated = 0.0;
    for (var index = 0; index < percentages.length - 1; index++) {
      final share = (amount * percentages[index] / 100 * 100).round() / 100;
      shares.add(share);
      allocated += share;
    }
    shares.add(amount - allocated);
    return shares;
  }
}
