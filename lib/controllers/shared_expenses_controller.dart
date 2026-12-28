import 'package:cloud_firestore/cloud_firestore.dart';

import '../database/firestore_database.dart';
import '../database/local_database.dart';
import '../models/expense_model.dart';
import '../models/group_member_model.dart';
import '../models/group_model.dart';
import '../models/user_directory_model.dart';
import '../models/member_split_model.dart';
import '../services/debt_simplifier.dart';
import '../services/money.dart';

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
    WriteIdentity? identity,
  }) {
    return _db.addGroupExpense(
      groupId,
      expense,
      background: background,
      identity: identity,
    );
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
