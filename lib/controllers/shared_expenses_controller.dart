import 'package:cloud_firestore/cloud_firestore.dart';

import '../database/firestore_database.dart';
import '../database/local_database.dart';
import '../models/expense_model.dart';
import '../models/group_member_model.dart';
import '../models/group_model.dart';
import '../models/user_directory_model.dart';
import '../services/expense_builder.dart';
import '../services/debt_simplifier.dart';

class SharedExpensesController with ExpenseBuilder {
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
}
