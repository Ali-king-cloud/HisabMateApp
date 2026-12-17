import '../database/firestore_database.dart';
import '../models/expense_model.dart';
import '../models/group_member_model.dart';
import '../models/group_model.dart';
import '../models/user_directory_model.dart';
import '../models/member_split_model.dart';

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

  Future<String> addExpense(String groupId, ExpenseModel expense) {
    return _db.addGroupExpense(groupId, expense);
  }

  Future<bool> isExpensePendingSync(String expenseId) {
    return _db.isPendingWrite('group_expense_$expenseId');
  }

  ExpenseModel createExpense({
    required String title,
    required double amount,
    required GroupMemberModel payer,
    required List<GroupMemberModel> participants,
  }) {
    final cleanTitle = title.trim();
    if (cleanTitle.isEmpty || amount <= 0) {
      throw ArgumentError('A title and positive amount are required.');
    }
    if (participants.isEmpty) {
      throw ArgumentError('At least one participant is required.');
    }

    final share = amount / participants.length;
    return ExpenseModel(
      title: cleanTitle,
      amount: amount,
      payerName: payer.name,
      payerMemberId: payer.memberId,
      participants: participants
          .map(
            (member) => MemberSplitModel(
              memberId: member.memberId,
              name: member.name,
              share: share,
            ),
          )
          .toList(),
      date: DateTime.now(),
    );
  }
}
