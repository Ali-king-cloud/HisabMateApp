import 'package:firebase_auth/firebase_auth.dart';

import '../models/borrowed_item_model.dart';
import '../models/debt_model.dart';
import '../models/entry_review.dart';
import '../models/friendship_model.dart';
import '../models/group_model.dart';
import '../models/group_member_model.dart';
import '../models/smart_transaction_draft.dart';
import '../services/expense_builder.dart';
import 'firestore_database.dart';
import 'local_database.dart';

/// Captures the account on creation. A delayed action cannot target a new user.
class AssistantRepository with ExpenseBuilder {
  AssistantRepository(this._db) : uid = _db.requiredUid;
  final FirestoreDatabase _db;
  final String uid;

  void _check() {
    if (_db.requiredUid != uid) {
      throw StateError('Account changed. Reopen Smart Entry.');
    }
  }

  Stream<String?> accounts() =>
      FirebaseAuth.instance.authStateChanges().map((u) => u?.uid);
  Stream<List<PendingWrite>> pending() =>
      DatabaseHelper.instance.watchPending(uid);
  Stream<List<DebtModel>> debts() {
    _check();
    return _db.watchDebts();
  }

  Stream<List<GroupModel>> groups() {
    _check();
    return _db.watchMyGroups();
  }

  Stream<List<FriendshipModel>> friendships() {
    _check();
    return _db.watchMyFriendships();
  }

  Stream<List<BorrowedItemModel>> items() {
    _check();
    return _db.watchBorrowedItems();
  }

  Stream<List<GroupMemberModel>> members(String group) {
    _check();
    return _db.watchGroupMembers(group);
  }

  Future<Map<String, String>> aliases() => DatabaseHelper.instance.aliases(uid);
  Future<void> rememberAlias(String alias, String? name) {
    _check();
    return DatabaseHelper.instance.rememberAlias(uid, alias, name);
  }

  Future<void> managePending(PendingWrite write, {required bool discard}) {
    _check();
    if (write.uid != uid) throw StateError('Account changed.');
    return _db.managePending(write, discard: discard);
  }

  Future<void> persist(Review r, List<DebtModel> debts) async {
    _check();
    final d = r.d;
    if (d.personal) {
      await _db.queuePersonalExpense(
        minor: d.minor!,
        currency: d.currency,
        category: d.category,
        spentAt: d.date,
        identity: r.identity,
      );
    } else if (d.intent.item) {
      await _db.queueItem(
        BorrowedItemModel(
          itemName: d.item.trim(),
          personName: d.person.trim(),
          personContact: r.contact,
          direction: d.intent.direction,
          borrowedDate: d.date,
          expectedReturnDate: d.due,
          reminderEnabled: d.reminder,
          reminderAt: d.reminder ? d.due : null,
        ),
        identity: r.identity,
      );
    } else if (d.intent.loan) {
      await _db.addDebt(
        DebtModel(
          direction: d.intent.direction,
          personName: d.person.trim(),
          personContact: r.contact,
          title: d.intent.label,
          totalAmount: d.minor! / 100,
          currency: d.currency,
          issuedDate: d.date,
          dueDate: d.due,
          reminderEnabled: d.reminder,
        ),
        background: true,
        identity: r.identity,
      );
    } else if (d.intent.payment) {
      await _db.queueRepayment(
        r.target(debts)!,
        d.minor!,
        d.date,
        identity: r.identity,
      );
    } else if (d.intent == Intent.shared) {
      final expense = createExpense(
        title: d.category.trim(),
        category: d.category.trim(),
        amount: d.minor! / 100,
        currency: d.currency,
        date: d.date,
        payer: r.paidBy!,
        participants: r.participants,
      );
      await _db.addGroupExpense(
        r.group!,
        expense,
        background: true,
        identity: r.identity,
      );
    } else {
      throw StateError('Select a transaction type.');
    }
  }
}
