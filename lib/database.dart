import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

/// Central Firestore data service for HisabMate.
///
/// The database is split into:
/// - `users/{uid}` documents and private subcollections for personal data.
/// - `groups/{groupId}` documents and subcollections for shared expenses.
///
/// Keeping database code here prevents screen files from repeating collection
/// paths and lets one change update every screen consistently.
class Database {
  Database({FirebaseFirestore? firestore})
    : _firestore = firestore ?? FirebaseFirestore.instance;

  final FirebaseFirestore _firestore;

  /// Returns the signed-in user's UID.
  ///
  /// Every private user operation depends on this UID. Throwing clearly here
  /// is better than writing data to an invalid or shared location.
  String get requiredUid {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) {
      throw StateError('A signed-in user is required for this operation.');
    }
    return uid;
  }

  /// Private user-document reference: users/{uid}.
  DocumentReference<Map<String, dynamic>> userRef([String? uid]) {
    final userId = uid ?? requiredUid;
    return _firestore.collection('users').doc(userId);
  }

  CollectionReference<Map<String, dynamic>> _privateCollection(
    String name, [
    String? uid,
  ]) {
    return userRef(uid).collection(name);
  }

  // ---------------------------------------------------------------------------
  // USER PROFILE
  // ---------------------------------------------------------------------------

  /// Creates or updates the signed-in user's profile.
  ///
  /// `SetOptions(merge: true)` preserves fields that are not included in
  /// [profileData], such as notification preferences or fcmTokens.
  Future<void> saveUserProfile(Map<String, dynamic> profileData) {
    final data = <String, dynamic>{
      ...profileData,
      'uid': profileData['uid'] ?? requiredUid,
      'updatedAt': FieldValue.serverTimestamp(),
      'lastLoginAt': profileData['lastLoginAt'] ?? FieldValue.serverTimestamp(),
    };
    return userRef().set(data, SetOptions(merge: true));
  }

  /// Reads the signed-in user's profile once.
  Future<Map<String, dynamic>?> getUserProfile([String? uid]) async {
    final snapshot = await userRef(uid).get();
    return snapshot.data();
  }

  /// Listen for live profile changes (for example, updated dashboard totals).
  Stream<DocumentSnapshot<Map<String, dynamic>>> watchUserProfile([
    String? uid,
  ]) {
    return userRef(uid).snapshots();
  }

  // ---------------------------------------------------------------------------
  // CONTACTS
  // ---------------------------------------------------------------------------

  /// Adds a contact under users/{uid}/contacts.
  ///
  /// The generated [contactId] is also stored inside the document so it is
  /// available to screens and deep links without reading the document name.
  Future<String> addContact(Map<String, dynamic> contact) async {
    final now = FieldValue.serverTimestamp();
    final ref = _privateCollection('contacts').doc();
    await ref.set(<String, dynamic>{
      ...contact,
      'contactId': ref.id,
      'nameLower': (contact['name'] as String).trim().toLowerCase(),
      'netBalance': contact['netBalance'] ?? 0,
      'activeDebtsCount': contact['activeDebtsCount'] ?? 0,
      'activeItemsCount': contact['activeItemsCount'] ?? 0,
      'createdAt': now,
      'updatedAt': now,
    });
    return ref.id;
  }

  /// Updates one contact while preserving fields omitted from [changes].
  Future<void> updateContact(String contactId, Map<String, dynamic> changes) {
    final data = <String, dynamic>{...changes};
    if (data.containsKey('name')) {
      data['nameLower'] = (data['name'] as String).trim().toLowerCase();
    }
    data['updatedAt'] = FieldValue.serverTimestamp();
    return _privateCollection('contacts').doc(contactId).update(data);
  }

  Future<void> deleteContact(String contactId) {
    return _privateCollection('contacts').doc(contactId).delete();
  }

  Stream<QuerySnapshot<Map<String, dynamic>>> watchContacts() {
    return _privateCollection('contacts').orderBy('nameLower').snapshots();
  }

  // ---------------------------------------------------------------------------
  // DEBTS AND REPAYMENTS
  // ---------------------------------------------------------------------------

  /// Adds a debt and automatically calculates its starting remaining amount.
  Future<String> addDebt(Map<String, dynamic> debt) async {
    final totalAmount = (debt['totalAmount'] as num).toDouble();
    final paidAmount = (debt['paidAmount'] as num?)?.toDouble() ?? 0.0;
    if (paidAmount < 0 || paidAmount > totalAmount) {
      throw ArgumentError('paidAmount must be between zero and totalAmount.');
    }

    final now = FieldValue.serverTimestamp();
    final ref = _privateCollection('debts').doc();
    await ref.set(<String, dynamic>{
      ...debt,
      'debtId': ref.id,
      'paidAmount': paidAmount,
      'remainingAmount': totalAmount - paidAmount,
      'currency': debt['currency'] ?? 'PKR',
      'status': paidAmount == 0
          ? (debt['status'] ?? 'pending')
          : (paidAmount == totalAmount ? 'paid' : 'partial'),
      'createdAt': now,
      'updatedAt': now,
    });
    return ref.id;
  }

  Future<void> updateDebt(String debtId, Map<String, dynamic> changes) {
    final data = <String, dynamic>{
      ...changes,
      'updatedAt': FieldValue.serverTimestamp(),
    };
    return _privateCollection('debts').doc(debtId).update(data);
  }

  Future<void> deleteDebt(String debtId) {
    return _privateCollection('debts').doc(debtId).delete();
  }

  Stream<QuerySnapshot<Map<String, dynamic>>> watchDebts({String? direction}) {
    Query<Map<String, dynamic>> query = _privateCollection('debts');
    if (direction != null) {
      query = query.where('direction', isEqualTo: direction);
    }
    return query.orderBy('createdAt', descending: true).snapshots();
  }

  /// Records a repayment atomically.
  ///
  /// This transaction creates the immutable repayment log and updates the
  /// parent debt and dashboard summary together. If the network fails, none
  /// of these writes is applied.
  Future<void> recordRepayment({
    required String debtId,
    required num amount,
    required String paymentMethod,
    String? note,
    Timestamp? paidAt,
  }) async {
    if (amount <= 0) {
      throw ArgumentError('Repayment amount must be greater than zero.');
    }

    final debtRef = _privateCollection('debts').doc(debtId);
    final repaymentRef = debtRef.collection('repayments').doc();
    final profileRef = userRef();

    await _firestore.runTransaction((transaction) async {
      final debtSnapshot = await transaction.get(debtRef);
      if (!debtSnapshot.exists) {
        throw StateError('Debt $debtId no longer exists.');
      }
      final profileSnapshot = await transaction.get(profileRef);

      final debt = debtSnapshot.data()!;
      final totalAmount = (debt['totalAmount'] as num).toDouble();
      final oldPaidAmount = (debt['paidAmount'] as num).toDouble();
      final paidAmount = oldPaidAmount + amount.toDouble();

      if (paidAmount > totalAmount) {
        throw ArgumentError('Repayment exceeds the debt remaining balance.');
      }

      final remainingAmount = totalAmount - paidAmount;
      final status = remainingAmount == 0 ? 'paid' : 'partial';
      final now = FieldValue.serverTimestamp();

      transaction.set(repaymentRef, <String, dynamic>{
        'repaymentId': repaymentRef.id,
        'amount': amount,
        'paymentMethod': paymentMethod,
        'note': note,
        'paidAt': paidAt ?? now,
        'createdAt': now,
      });

      transaction.update(debtRef, <String, dynamic>{
        'paidAmount': paidAmount,
        'remainingAmount': remainingAmount,
        'status': status,
        'updatedAt': now,
        'settledAt': remainingAmount == 0 ? now : null,
      });

      // The profile cache is updated along with the debt. The exact
      // dashboard key depends on whether money is being received or paid.
      final summaryKey = debt['direction'] == 'lent' ? 'toReceive' : 'toPay';
      if (profileSnapshot.exists) {
        // A dot in a field name updates one key inside the summary map.
        // This prevents netBalance and the other dashboard totals from being
        // overwritten by a smaller, partial summary map.
        transaction.update(profileRef, <String, dynamic>{
          'summary.$summaryKey': FieldValue.increment(-amount.toDouble()),
          'updatedAt': now,
        });
      } else {
        // Legacy accounts can still record repayments before their profile
        // exists. Create the complete summary shape instead of failing.
        transaction.set(profileRef, <String, dynamic>{
          'uid': requiredUid,
          'summary': <String, dynamic>{
            'toReceive': summaryKey == 'toReceive' ? -amount.toDouble() : 0,
            'toPay': summaryKey == 'toPay' ? -amount.toDouble() : 0,
            'netBalance': 0,
            'activeBorrowedItemsCount': 0,
          },
          'updatedAt': now,
        }, SetOptions(merge: true));
      }
    });
  }

  Stream<QuerySnapshot<Map<String, dynamic>>> watchRepayments(String debtId) {
    return _privateCollection('debts')
        .doc(debtId)
        .collection('repayments')
        .orderBy('paidAt', descending: true)
        .snapshots();
  }

  // ---------------------------------------------------------------------------
  // BORROWED / LENT ITEMS
  // ---------------------------------------------------------------------------

  Future<String> addBorrowedItem(Map<String, dynamic> item) async {
    final now = FieldValue.serverTimestamp();
    final ref = _privateCollection('borrowed_items').doc();
    await ref.set(<String, dynamic>{
      ...item,
      'itemId': ref.id,
      'quantity': item['quantity'] ?? 1,
      'status': item['status'] ?? 'active',
      'createdAt': now,
      'updatedAt': now,
    });
    return ref.id;
  }

  Future<void> updateBorrowedItem(String itemId, Map<String, dynamic> changes) {
    final data = <String, dynamic>{
      ...changes,
      'updatedAt': FieldValue.serverTimestamp(),
    };
    return _privateCollection('borrowed_items').doc(itemId).update(data);
  }

  /// Marks an item as returned and records when that happened.
  Future<void> markItemReturned(String itemId) {
    final now = FieldValue.serverTimestamp();
    return _privateCollection('borrowed_items')
        .doc(itemId)
        .update(<String, dynamic>{
          'status': 'returned',
          'returnedDate': now,
          'updatedAt': now,
        });
  }

  Future<void> deleteBorrowedItem(String itemId) {
    return _privateCollection('borrowed_items').doc(itemId).delete();
  }

  Stream<QuerySnapshot<Map<String, dynamic>>> watchBorrowedItems({
    String? direction,
  }) {
    Query<Map<String, dynamic>> query = _privateCollection('borrowed_items');
    if (direction != null) {
      query = query.where('direction', isEqualTo: direction);
    }
    return query.orderBy('createdAt', descending: true).snapshots();
  }

  // ---------------------------------------------------------------------------
  // ACTIVITY FEED AND NOTIFICATIONS
  // ---------------------------------------------------------------------------

  Future<String> addActivity(Map<String, dynamic> activity) async {
    final now = FieldValue.serverTimestamp();
    final ref = _privateCollection('activities').doc();
    await ref.set(<String, dynamic>{
      ...activity,
      'activityId': ref.id,
      'currency': activity['currency'] ?? 'PKR',
      'createdAt': now,
    });
    return ref.id;
  }

  Stream<QuerySnapshot<Map<String, dynamic>>> watchActivities({
    int limit = 20,
  }) {
    return _privateCollection('activities')
        .orderBy('createdAt', descending: true)
        .limit(limit)
        .snapshots();
  }

  Future<String> addNotification(Map<String, dynamic> notification) async {
    final now = FieldValue.serverTimestamp();
    final ref = _privateCollection('notifications').doc();
    await ref.set(<String, dynamic>{
      ...notification,
      'notificationId': ref.id,
      'isRead': notification['isRead'] ?? false,
      'createdAt': now,
    });
    return ref.id;
  }

  Stream<QuerySnapshot<Map<String, dynamic>>> watchNotifications({
    bool unreadOnly = false,
  }) {
    Query<Map<String, dynamic>> query = _privateCollection('notifications');
    if (unreadOnly) {
      query = query.where('isRead', isEqualTo: false);
    }
    return query.orderBy('createdAt', descending: true).snapshots();
  }

  Future<void> markNotificationRead(String notificationId) {
    return _privateCollection('notifications')
        .doc(notificationId)
        .update(<String, dynamic>{'isRead': true});
  }

  // ---------------------------------------------------------------------------
  // SHARED EXPENSE GROUPS
  // ---------------------------------------------------------------------------

  /// Creates a top-level group.
  Future<String> createGroup(Map<String, dynamic> group) async {
    final now = FieldValue.serverTimestamp();
    final ref = _firestore.collection('groups').doc();
    await ref.set(<String, dynamic>{
      ...group,
      'groupId': ref.id,
      'createdByUid': group['createdByUid'] ?? requiredUid,
      'currency': group['currency'] ?? 'PKR',
      'memberCount': group['memberCount'] ?? 0,
      'totalExpensesAmount': group['totalExpensesAmount'] ?? 0,
      'expensesCount': group['expensesCount'] ?? 0,
      'createdAt': now,
      'updatedAt': now,
    });
    return ref.id;
  }

  Stream<QuerySnapshot<Map<String, dynamic>>> watchMyGroups() {
    return _firestore
        .collection('groups')
        .where('memberUids', arrayContains: requiredUid)
        .orderBy('updatedAt', descending: true)
        .snapshots();
  }

  /// Adds a member to groups/{groupId}/members.
  Future<String> addGroupMember(
    String groupId,
    Map<String, dynamic> member,
  ) async {
    final now = FieldValue.serverTimestamp();
    final ref = _firestore
        .collection('groups')
        .doc(groupId)
        .collection('members')
        .doc();
    await ref.set(<String, dynamic>{
      ...member,
      'memberId': ref.id,
      'nameLower': (member['name'] as String).trim().toLowerCase(),
      'totalPaid': member['totalPaid'] ?? 0,
      'totalOwedShare': member['totalOwedShare'] ?? 0,
      'netBalance': member['netBalance'] ?? 0,
      'addedAt': now,
    });
    return ref.id;
  }

  /// Adds a shared expense. The caller supplies the already-calculated
  /// participant shares (equal, exact, or percentage).
  Future<String> addGroupExpense(
    String groupId,
    Map<String, dynamic> expense,
  ) async {
    final now = FieldValue.serverTimestamp();
    final ref = _firestore
        .collection('groups')
        .doc(groupId)
        .collection('expenses')
        .doc();
    await ref.set(<String, dynamic>{
      ...expense,
      'expenseId': ref.id,
      'currency': expense['currency'] ?? 'PKR',
      'status': expense['status'] ?? 'pending',
      'createdByUid': expense['createdByUid'] ?? requiredUid,
      'createdAt': now,
      'updatedAt': now,
    });
    return ref.id;
  }

  Stream<QuerySnapshot<Map<String, dynamic>>> watchGroupExpenses(
    String groupId,
  ) {
    return _firestore
        .collection('groups')
        .doc(groupId)
        .collection('expenses')
        .orderBy('date', descending: true)
        .snapshots();
  }

  /// Records a settlement inside a group.
  Future<String> addGroupSettlement(
    String groupId,
    Map<String, dynamic> settlement,
  ) async {
    final now = FieldValue.serverTimestamp();
    final ref = _firestore
        .collection('groups')
        .doc(groupId)
        .collection('settlements')
        .doc();
    await ref.set(<String, dynamic>{
      ...settlement,
      'settlementId': ref.id,
      'recordedByUid': settlement['recordedByUid'] ?? requiredUid,
      'settledAt': settlement['settledAt'] ?? now,
    });
    return ref.id;
  }

  Stream<QuerySnapshot<Map<String, dynamic>>> watchGroupSettlements(
    String groupId,
  ) {
    return _firestore
        .collection('groups')
        .doc(groupId)
        .collection('settlements')
        .orderBy('settledAt', descending: true)
        .snapshots();
  }
}
