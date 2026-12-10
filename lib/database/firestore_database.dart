import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

/// Firestore data service for HisabMate.
///
/// The database is split into:
/// - `users/{uid}` documents and private subcollections for personal data.
/// - `groups/{groupId}` documents and subcollections for shared expenses.
///
/// Keeping database code here prevents screen files from repeating collection
/// paths and lets one change update every screen consistently.
class FirestoreDatabase {
  FirestoreDatabase({FirebaseFirestore? firestore})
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

  void _applySummaryDelta(
    Transaction transaction,
    DocumentSnapshot<Map<String, dynamic>> profileSnapshot,
    DocumentReference<Map<String, dynamic>> profileRef, {
    required double toReceiveDelta,
    required double toPayDelta,
    required double netBalanceDelta,
    int borrowedItemsDelta = 0,
  }) {
    final now = FieldValue.serverTimestamp();
    if (profileSnapshot.exists) {
      final updates = <String, dynamic>{'updatedAt': now};
      if (toReceiveDelta != 0) {
        updates['summary.toReceive'] = FieldValue.increment(toReceiveDelta);
      }
      if (toPayDelta != 0) {
        updates['summary.toPay'] = FieldValue.increment(toPayDelta);
      }
      if (netBalanceDelta != 0) {
        updates['summary.netBalance'] = FieldValue.increment(netBalanceDelta);
      }
      if (borrowedItemsDelta != 0) {
        updates['summary.activeBorrowedItemsCount'] = FieldValue.increment(
          borrowedItemsDelta,
        );
      }
      transaction.update(profileRef, updates);
    } else {
      transaction.set(profileRef, <String, dynamic>{
        'uid': requiredUid,
        'defaultCurrency': 'PKR',
        'summary': <String, dynamic>{
          'toReceive': toReceiveDelta,
          'toPay': toPayDelta,
          'netBalance': netBalanceDelta,
          'activeBorrowedItemsCount': borrowedItemsDelta > 0
              ? borrowedItemsDelta
              : 0,
        },
        'createdAt': now,
        'updatedAt': now,
      }, SetOptions(merge: true));
    }
  }

  /// Adds a debt, calculates its remaining amount, updates the dashboard
  /// summary totals, and logs an entry in the activity feed atomically.
  Future<String> addDebt(Map<String, dynamic> debt) async {
    final totalAmount = (debt['totalAmount'] as num).toDouble();
    final paidAmount = (debt['paidAmount'] as num?)?.toDouble() ?? 0.0;
    if (totalAmount <= 0) {
      throw ArgumentError('totalAmount must be greater than zero.');
    }
    if (paidAmount < 0 || paidAmount > totalAmount) {
      throw ArgumentError('paidAmount must be between zero and totalAmount.');
    }

    final remainingAmount = totalAmount - paidAmount;
    final direction = debt['direction']?.toString() ?? 'lent';
    final isLent = direction == 'lent';
    final status = paidAmount == 0
        ? (debt['status'] ?? 'pending')
        : (paidAmount == totalAmount ? 'paid' : 'partial');

    final ref = _privateCollection('debts').doc();
    final profileRef = userRef();
    final activityRef = _privateCollection('activities').doc();

    await _firestore.runTransaction((transaction) async {
      final profileSnapshot = await transaction.get(profileRef);
      final now = FieldValue.serverTimestamp();

      transaction.set(ref, <String, dynamic>{
        ...debt,
        'debtId': ref.id,
        'direction': direction,
        'paidAmount': paidAmount,
        'remainingAmount': remainingAmount,
        'currency': debt['currency'] ?? 'PKR',
        'status': status,
        'createdAt': now,
        'updatedAt': now,
      });

      if (remainingAmount > 0) {
        _applySummaryDelta(
          transaction,
          profileSnapshot,
          profileRef,
          toReceiveDelta: isLent ? remainingAmount : 0,
          toPayDelta: isLent ? 0 : remainingAmount,
          netBalanceDelta: isLent ? remainingAmount : -remainingAmount,
        );
      }

      transaction.set(activityRef, <String, dynamic>{
        'activityId': activityRef.id,
        'type': 'debt',
        'title': debt['personName']?.toString() ?? 'Unknown',
        'subtitle':
            '${isLent ? 'Lent' : 'Borrowed'} • ${debt['title'] ?? 'Debt'}',
        'amount': totalAmount,
        'currency': debt['currency'] ?? 'PKR',
        'status': status == 'paid'
            ? 'Paid'
            : (status == 'partial' ? 'Partial' : 'Pending'),
        'referencePath': ref.path,
        'createdAt': now,
      });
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

  /// Deletes a debt, removes its repayment logs, and reverses any remaining
  /// balance from the user's dashboard summary.
  Future<void> deleteDebt(String debtId) async {
    final debtRef = _privateCollection('debts').doc(debtId);
    final profileRef = userRef();
    final repaymentsSnapshot = await debtRef.collection('repayments').get();

    await _firestore.runTransaction((transaction) async {
      final debtSnapshot = await transaction.get(debtRef);
      if (!debtSnapshot.exists) return;

      final profileSnapshot = await transaction.get(profileRef);
      final debt = debtSnapshot.data()!;
      final remaining = (debt['remainingAmount'] as num?)?.toDouble() ?? 0.0;
      final isLent = debt['direction'] == 'lent';

      if (remaining > 0) {
        _applySummaryDelta(
          transaction,
          profileSnapshot,
          profileRef,
          toReceiveDelta: isLent ? -remaining : 0,
          toPayDelta: isLent ? 0 : -remaining,
          netBalanceDelta: isLent ? -remaining : remaining,
        );
      }

      for (final repaymentDoc in repaymentsSnapshot.docs) {
        transaction.delete(repaymentDoc.reference);
      }
      transaction.delete(debtRef);
    });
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
  /// parent debt, dashboard summary, and activity feed together.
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
    final activityRef = _privateCollection('activities').doc();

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

      if (paidAmount > totalAmount + 0.001) {
        throw ArgumentError('Repayment exceeds the debt remaining balance.');
      }

      final clampedPaid = paidAmount > totalAmount ? totalAmount : paidAmount;
      final remainingAmount = (totalAmount - clampedPaid) < 0.01
          ? 0.0
          : (totalAmount - clampedPaid);
      final status = remainingAmount == 0 ? 'paid' : 'partial';
      final now = FieldValue.serverTimestamp();
      final isLent = debt['direction'] == 'lent';

      transaction.set(repaymentRef, <String, dynamic>{
        'repaymentId': repaymentRef.id,
        'amount': amount,
        'paymentMethod': paymentMethod,
        'note': note,
        'paidAt': paidAt ?? now,
        'createdAt': now,
      });

      transaction.update(debtRef, <String, dynamic>{
        'paidAmount': clampedPaid,
        'remainingAmount': remainingAmount,
        'status': status,
        'updatedAt': now,
        'settledAt': remainingAmount == 0 ? now : null,
      });

      _applySummaryDelta(
        transaction,
        profileSnapshot,
        profileRef,
        toReceiveDelta: isLent ? -amount.toDouble() : 0,
        toPayDelta: isLent ? 0 : -amount.toDouble(),
        netBalanceDelta: isLent ? -amount.toDouble() : amount.toDouble(),
      );

      transaction.set(activityRef, <String, dynamic>{
        'activityId': activityRef.id,
        'type': 'repayment',
        'title': debt['personName']?.toString() ?? 'Unknown',
        'subtitle': 'Repayment • ${debt['title'] ?? 'Debt'}',
        'amount': amount.toDouble(),
        'currency': debt['currency'] ?? 'PKR',
        'status': remainingAmount == 0 ? 'Paid' : 'Partial',
        'referencePath': debtRef.path,
        'createdAt': now,
      });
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
    final ref = _privateCollection('borrowed_items').doc();
    final profileRef = userRef();
    final activityRef = _privateCollection('activities').doc();
    final status = item['status']?.toString() ?? 'active';
    final direction = item['direction']?.toString() ?? 'lent';

    await _firestore.runTransaction((transaction) async {
      final profileSnapshot = await transaction.get(profileRef);
      final now = FieldValue.serverTimestamp();

      transaction.set(ref, <String, dynamic>{
        ...item,
        'itemId': ref.id,
        'direction': direction,
        'quantity': item['quantity'] ?? 1,
        'status': status,
        'createdAt': now,
        'updatedAt': now,
      });

      if (status != 'returned') {
        _applySummaryDelta(
          transaction,
          profileSnapshot,
          profileRef,
          toReceiveDelta: 0,
          toPayDelta: 0,
          netBalanceDelta: 0,
          borrowedItemsDelta: 1,
        );
      }

      transaction.set(activityRef, <String, dynamic>{
        'activityId': activityRef.id,
        'type': 'borrowed_item',
        'title': item['personName']?.toString() ?? 'Unknown',
        'subtitle':
            '${direction == 'lent' ? 'Lent item' : 'Borrowed item'} • ${item['itemName'] ?? 'Item'}',
        'amount': null,
        'currency': 'PKR',
        'status': status == 'returned' ? 'Returned' : 'Active',
        'referencePath': ref.path,
        'createdAt': now,
      });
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

  /// Marks an item as returned, records when that happened, and decrements
  /// active item count atomically.
  Future<void> markItemReturned(String itemId) async {
    final itemRef = _privateCollection('borrowed_items').doc(itemId);
    final profileRef = userRef();
    final activityRef = _privateCollection('activities').doc();

    await _firestore.runTransaction((transaction) async {
      final itemSnapshot = await transaction.get(itemRef);
      if (!itemSnapshot.exists) return;

      final item = itemSnapshot.data()!;
      if (item['status'] == 'returned') return;

      final profileSnapshot = await transaction.get(profileRef);
      final now = FieldValue.serverTimestamp();

      transaction.update(itemRef, <String, dynamic>{
        'status': 'returned',
        'returnedDate': now,
        'updatedAt': now,
      });

      final currentCount =
          ((profileSnapshot.data()?['summary']
                      as Map<String, dynamic>?)?['activeBorrowedItemsCount']
                  as num?)
              ?.toInt() ??
          0;
      if (currentCount > 0) {
        _applySummaryDelta(
          transaction,
          profileSnapshot,
          profileRef,
          toReceiveDelta: 0,
          toPayDelta: 0,
          netBalanceDelta: 0,
          borrowedItemsDelta: -1,
        );
      }

      transaction.set(activityRef, <String, dynamic>{
        'activityId': activityRef.id,
        'type': 'borrowed_item',
        'title': item['personName']?.toString() ?? 'Unknown',
        'subtitle': 'Returned • ${item['itemName'] ?? 'Item'}',
        'amount': null,
        'currency': 'PKR',
        'status': 'Returned',
        'referencePath': itemRef.path,
        'createdAt': now,
      });
    });
  }

  Future<void> deleteBorrowedItem(String itemId) async {
    final itemRef = _privateCollection('borrowed_items').doc(itemId);
    final profileRef = userRef();

    await _firestore.runTransaction((transaction) async {
      final itemSnapshot = await transaction.get(itemRef);
      if (!itemSnapshot.exists) return;

      final item = itemSnapshot.data()!;
      final profileSnapshot = await transaction.get(profileRef);
      final currentCount =
          ((profileSnapshot.data()?['summary']
                      as Map<String, dynamic>?)?['activeBorrowedItemsCount']
                  as num?)
              ?.toInt() ??
          0;

      if (item['status'] != 'returned' && currentCount > 0) {
        _applySummaryDelta(
          transaction,
          profileSnapshot,
          profileRef,
          toReceiveDelta: 0,
          toPayDelta: 0,
          netBalanceDelta: 0,
          borrowedItemsDelta: -1,
        );
      }

      transaction.delete(itemRef);
    });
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
