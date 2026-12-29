import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

import '../services/money.dart';

import 'dart:async';
import 'dart:developer' as developer;

import '../models/borrowed_item_model.dart';
import '../models/debt_model.dart';
import '../models/expense_model.dart';
import '../models/friendship_model.dart';
import '../models/group_member_model.dart';
import '../models/group_model.dart';
import '../models/user_directory_model.dart';
import '../models/user_profile_model.dart';
import 'local_database.dart';
import 'outbox_worker.dart';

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
  Future<void> saveUserProfile(UserProfileModel profileData) async {
    final uid = requiredUid;
    if (profileData.uid != uid) {
      throw StateError('A user can only save their own profile.');
    }
    final currentUser = FirebaseAuth.instance.currentUser!;

    final data = <String, dynamic>{
      ...profileData.toMap(),
      'updatedAt': FieldValue.serverTimestamp(),
      'lastLoginAt': FieldValue.serverTimestamp(),
    };
    final storedProfile = profileData.displayName.trim().isEmpty
        ? await userRef(uid).get()
        : null;
    final storedName = storedProfile?.data()?['displayName'] as String?;
    final directoryName = profileData.displayName.trim().isNotEmpty
        ? profileData.displayName.trim()
        : currentUser.displayName?.trim().isNotEmpty == true
        ? currentUser.displayName!.trim()
        : storedName?.trim().isNotEmpty == true
        ? storedName!.trim()
        : currentUser.email?.split('@').first ?? '';
    data['displayName'] = directoryName;

    final directoryRef = _firestore.collection('userDirectory').doc(uid);
    final directoryPhoto = profileData.photoUrl ?? currentUser.photoURL;
    final canDiscoverUser =
        currentUser.emailVerified ||
        currentUser.providerData.any(
          (provider) => provider.providerId != 'password',
        );

    final batch = _firestore.batch()
      ..set(userRef(uid), data, SetOptions(merge: true));
    if (directoryName.isEmpty || !canDiscoverUser) {
      batch.delete(directoryRef);
    } else {
      batch.set(directoryRef, <String, dynamic>{
        'uid': uid,
        'displayName': directoryName,
        'nameLower': directoryName.toLowerCase(),
        'photoUrl': directoryPhoto,
        'updatedAt': FieldValue.serverTimestamp(),
      });
    }
    await batch.commit();
  }

  Future<void> updateUserSettings({
    required String displayName,
    required String? phoneNumber,
  }) async {
    final uid = requiredUid;
    final currentUser = FirebaseAuth.instance.currentUser!;
    final name = displayName.trim();
    if (name.isEmpty) {
      throw ArgumentError('A display name is required.');
    }

    await currentUser.updateDisplayName(name);
    final batch = _firestore.batch()
      ..set(userRef(uid), <String, dynamic>{
        'displayName': name,
        'phoneNumber': phoneNumber?.trim().isNotEmpty == true
            ? phoneNumber!.trim()
            : FieldValue.delete(),
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));

    final canDiscoverUser =
        currentUser.emailVerified ||
        currentUser.providerData.any(
          (provider) => provider.providerId != 'password',
        );
    if (canDiscoverUser) {
      batch.set(
        _firestore.collection('userDirectory').doc(uid),
        <String, dynamic>{
          'uid': uid,
          'displayName': name,
          'nameLower': name.toLowerCase(),
          'photoUrl': currentUser.photoURL,
          'updatedAt': FieldValue.serverTimestamp(),
        },
      );
    }
    await batch.commit();
  }

  Future<void> syncCurrentUserProfile() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;
    await saveUserProfile(
      UserProfileModel(
        uid: user.uid,
        displayName: user.displayName ?? '',
        email: user.email,
        photoUrl: user.photoURL,
        phoneNumber: user.phoneNumber,
        authProviders: user.providerData
            .map((provider) => provider.providerId)
            .toList(),
      ),
    );
  }

  /// Reads the signed-in user's profile once.
  Future<Map<String, dynamic>?> getUserProfile([String? uid]) async {
    final snapshot = await userRef(uid).get();
    return snapshot.data();
  }

  /// Listen for live profile changes (for example, updated dashboard totals).
  Stream<UserProfileModel?> watchUserProfile([String? uid]) {
    return userRef(uid).snapshots().map(
      (snapshot) =>
          snapshot.exists ? UserProfileModel.fromFirestore(snapshot) : null,
    );
  }

  Stream<List<UserDirectoryModel>> searchUserDirectory(String namePrefix) {
    final prefix = namePrefix.trim().toLowerCase();
    if (prefix.length < 2) {
      throw ArgumentError('Enter at least two letters to search.');
    }
    return _firestore
        .collection('userDirectory')
        .orderBy('nameLower')
        .startAt(<String>[prefix])
        .endAt(<String>['$prefix\uf8ff'])
        .limit(20)
        .snapshots()
        .map(
          (snapshot) => snapshot.docs
              .map(UserDirectoryModel.fromFirestore)
              .where((profile) => profile.uid != requiredUid)
              .toList(),
        );
  }

  Stream<List<FriendshipModel>> watchMyFriendships() {
    return _firestore
        .collection('friendships')
        .where('memberUids', arrayContains: requiredUid)
        .snapshots()
        .map(
          (snapshot) =>
              snapshot.docs.map(FriendshipModel.fromFirestore).toList(),
        );
  }

  Future<void> sendFriendRequest(UserDirectoryModel target) async {
    final uid = requiredUid;
    if (target.uid == uid) {
      throw ArgumentError('You cannot send a friend request to yourself.');
    }

    final currentUser = FirebaseAuth.instance.currentUser!;
    final friendshipId = FriendshipModel.documentIdFor(uid, target.uid);
    final friendshipRef = _firestore
        .collection('friendships')
        .doc(friendshipId);

    await _firestore.runTransaction((transaction) async {
      final targetSnapshot = await transaction.get(
        _firestore.collection('userDirectory').doc(target.uid),
      );
      final friendshipSnapshot = await transaction.get(friendshipRef);
      if (!targetSnapshot.exists) {
        throw StateError('This user is no longer available.');
      }

      final currentFriendship = friendshipSnapshot.data();
      if (currentFriendship != null) {
        final status = currentFriendship['status'] as String?;
        if (status == 'accepted') {
          throw StateError('You are already friends.');
        }
        if (status == 'pending') {
          throw StateError(
            currentFriendship['toUid'] == uid
                ? 'This user has already sent you a request.'
                : 'Your friend request is already pending.',
          );
        }
      }

      final fromName = currentUser.displayName?.trim().isNotEmpty == true
          ? currentUser.displayName!.trim()
          : currentUser.email?.split('@').first ?? 'HisabMate user';
      final targetProfile = UserDirectoryModel.fromMap(
        targetSnapshot.data()!,
        uid: target.uid,
      );
      final toName = targetProfile.displayName;
      final data = <String, dynamic>{
        'fromUid': uid,
        'toUid': target.uid,
        'memberUids': <String>[uid, target.uid]..sort(),
        'fromDisplayName': fromName,
        'toDisplayName': toName,
        'fromPhotoUrl': currentUser.photoURL,
        'toPhotoUrl': targetProfile.photoUrl,
        'status': 'pending',
        'updatedAt': FieldValue.serverTimestamp(),
      };

      if (currentFriendship == null) {
        transaction.set(friendshipRef, <String, dynamic>{
          ...data,
          'createdAt': FieldValue.serverTimestamp(),
        });
      } else {
        transaction.update(friendshipRef, <String, dynamic>{
          ...data,
          'respondedAt': FieldValue.delete(),
        });
      }
    });
  }

  Future<void> respondToFriendRequest(
    FriendshipModel request, {
    required bool accept,
  }) async {
    final uid = requiredUid;
    final friendshipRef = _firestore
        .collection('friendships')
        .doc(request.friendshipId);
    final otherUid = request.otherUid(uid);

    await _firestore.runTransaction((transaction) async {
      final snapshot = await transaction.get(friendshipRef);
      final data = snapshot.data();
      if (data == null || data['status'] != 'pending' || data['toUid'] != uid) {
        throw StateError('This friend request is no longer available.');
      }

      final now = FieldValue.serverTimestamp();
      transaction.update(friendshipRef, <String, dynamic>{
        'status': accept ? 'accepted' : 'declined',
        'respondedAt': now,
        'updatedAt': now,
      });
      if (!accept) return;

      final currentUser = FirebaseAuth.instance.currentUser!;
      final currentName = currentUser.displayName?.trim().isNotEmpty == true
          ? currentUser.displayName!.trim()
          : currentUser.email?.split('@').first ?? 'HisabMate user';
      final myFriendRef = userRef(uid).collection('friends').doc(otherUid);
      final theirFriendRef = userRef(otherUid).collection('friends').doc(uid);

      transaction.set(myFriendRef, <String, dynamic>{
        'friendUid': otherUid,
        'friendshipId': request.friendshipId,
        'displayName': request.displayNameFor(otherUid),
        if (request.photoUrlFor(otherUid) != null)
          'photoUrl': request.photoUrlFor(otherUid),
        'createdAt': now,
      });
      transaction.set(theirFriendRef, <String, dynamic>{
        'friendUid': uid,
        'friendshipId': request.friendshipId,
        'displayName': currentName,
        if (currentUser.photoURL != null) 'photoUrl': currentUser.photoURL,
        'createdAt': now,
      });
    });
  }

  Future<void> removeFriendship(FriendshipModel friendship) async {
    final uid = requiredUid;
    if (!friendship.includes(uid)) {
      throw StateError('Only a friend can remove this friendship.');
    }
    final otherUid = friendship.otherUid(uid);
    final friendshipRef = _firestore
        .collection('friendships')
        .doc(friendship.friendshipId);

    await _firestore.runTransaction((transaction) async {
      final snapshot = await transaction.get(friendshipRef);
      if (snapshot.data()?['status'] != 'accepted') {
        throw StateError('This friendship is no longer active.');
      }
      transaction.delete(friendshipRef);
      transaction.delete(userRef(uid).collection('friends').doc(otherUid));
      transaction.delete(userRef(otherUid).collection('friends').doc(uid));
    });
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
        'uid': profileRef.id,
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
  Future<String> addDebt(
    DebtModel debt, {
    bool background = false,
    WriteIdentity? identity,
  }) async {
    if (!['lent', 'borrowed'].contains(debt.direction) ||
        !RegExp(r'^[A-Z]{3}$').hasMatch(debt.currency)) {
      throw ArgumentError('Check loan direction and currency.');
    }
    final totalMinor = moneyMinor(debt.totalAmount);
    final paidMinor = moneyMinor(debt.paidAmount);
    final totalAmount = totalMinor / 100;
    final paidAmount = paidMinor / 100;
    if (totalAmount <= 0) {
      throw ArgumentError('totalAmount must be greater than zero.');
    }
    if (paidAmount < 0 || paidAmount > totalAmount) {
      throw ArgumentError('paidAmount must be between zero and totalAmount.');
    }

    final remainingAmount = (totalMinor - paidMinor) / 100;
    final ref = _privateCollection('debts').doc(identity?.id);
    final data = <String, dynamic>{
      ...debt.toMap(),
      'debtId': ref.id,
      'totalAmount': totalAmount,
      'paidAmount': paidAmount,
      'remainingAmount': remainingAmount,
      'totalAmountMinor': totalMinor,
      'paidAmountMinor': paidMinor,
      'remainingAmountMinor': totalMinor - paidMinor,
      'createdAt': DateTime.now(),
      'status': paidAmount == totalAmount
          ? 'paid'
          : paidAmount > 0
          ? 'partial'
          : debt.status,
    };
    final uid = requiredUid;
    await DatabaseHelper.instance.enqueueWrite(
      id: 'debt_${ref.id}',
      uid: uid,
      entity: 'debt',
      identity: identity,
      documentId: ref.id,
      payload: data,
    );
    if (background) {
      _syncInBackground(uid);
    } else {
      await _trySyncQueuedWrites(uid);
    }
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

  Stream<List<DebtModel>> watchDebts({String? direction}) {
    Query<Map<String, dynamic>> query = _privateCollection('debts');
    if (direction != null) {
      query = query.where('direction', isEqualTo: direction);
    }
    return _watchWithPending<DebtModel>(
      snapshots: query.orderBy('createdAt', descending: true).snapshots(),
      entity: 'debt',
      matchesPending: (w) =>
          direction == null || w.payload['direction'] == direction,
      fromSnapshot: DebtModel.fromFirestore,
      fromPending: (write) => DebtModel.fromMap(
        write.payload,
        id: write.documentId,
        isPendingSync: true,
      ),
      idOf: (debt) => debt.debtId!,
      relatedEntity: 'repayment',
      decorate: (rows, writes) {
        final ids = {
          for (final w in writes)
            if (w.entity == 'repayment') w.payload['debtId'],
        };
        return [
          for (final r in rows)
            ids.contains(r.debtId) ? r.withPaymentPending() : r,
        ]..sort(dueFirst);
      },
    );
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
    PendingWrite? queued,
  }) async {
    if (amount <= 0) {
      throw ArgumentError('Repayment amount must be greater than zero.');
    }

    final debtRef = _privateCollection('debts', queued?.uid).doc(debtId);
    final repaymentRef = debtRef
        .collection('repayments')
        .doc(queued?.documentId);
    final profileRef = userRef(queued?.uid);
    final activityRef = _privateCollection('activities', queued?.uid).doc();

    await _firestore.runTransaction((transaction) async {
      if (queued != null && (await transaction.get(repaymentRef)).exists) {
        return;
      }
      final debtSnapshot = await transaction.get(debtRef);
      if (!debtSnapshot.exists) {
        throw StateError('Debt $debtId no longer exists.');
      }
      final profileSnapshot = await transaction.get(profileRef);

      final debt = debtSnapshot.data()!;
      final current = DebtModel.fromMap(debt, id: debtId);
      final totalMinor = moneyMinor(current.totalAmount);
      if (queued != null) {
        for (final key in [
          'direction',
          'currency',
          'personName',
          if (queued.payload.containsKey('personContact')) 'personContact',
        ]) {
          if (queued.payload[key] != debt[key]) {
            throw StateError('Debt details changed. Review this repayment.');
          }
        }
      }
      final repaymentMinor = moneyMinor(amount);
      final paidMinor = validatedPayment(
        current,
        repaymentMinor,
        paidAt?.toDate() ?? DateTime.now(),
      );
      final clampedPaid = paidMinor / 100;
      final remainingAmount = (totalMinor - paidMinor) / 100;
      final status = remainingAmount == 0 ? 'paid' : 'partial';
      final now = FieldValue.serverTimestamp();
      final isLent = debt['direction'] == 'lent';

      transaction.set(repaymentRef, <String, dynamic>{
        'repaymentId': repaymentRef.id,
        'amount': repaymentMinor / 100,
        'amountMinor': repaymentMinor,
        'currency': current.currency,
        'direction': current.direction,
        'paymentMethod': paymentMethod,
        'note': note,
        'paidAt': paidAt ?? now,
        'createdAt': now,
      });

      transaction.update(debtRef, <String, dynamic>{
        'paidAmount': clampedPaid,
        'remainingAmount': remainingAmount,
        'paidAmountMinor': paidMinor,
        'remainingAmountMinor': totalMinor - paidMinor,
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

  Future<String> addBorrowedItem(
    BorrowedItemModel item, {
    String? queuedId,
    String? queuedOwner,
  }) async {
    final ref = _privateCollection('borrowed_items', queuedOwner).doc(queuedId);
    final profileRef = userRef(queuedOwner);
    final activityRef = _privateCollection('activities', queuedOwner).doc();
    final status = item.status;
    final direction = item.direction;

    await _firestore.runTransaction((transaction) async {
      if (queuedId != null && (await transaction.get(ref)).exists) return;
      final profileSnapshot = await transaction.get(profileRef);
      final now = FieldValue.serverTimestamp();

      transaction.set(ref, <String, dynamic>{
        ...item.toMap(),
        'itemId': ref.id,
        'direction': direction,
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
        'title': item.personName,
        'subtitle':
            '${direction == 'lent' ? 'Lent item' : 'Borrowed item'} • ${item.itemName}',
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

  Stream<List<BorrowedItemModel>> watchBorrowedItems({String? direction}) {
    Query<Map<String, dynamic>> query = _privateCollection('borrowed_items');
    if (direction != null) {
      query = query.where('direction', isEqualTo: direction);
    }
    return _watchWithPending<BorrowedItemModel>(
      snapshots: query.orderBy('createdAt', descending: true).snapshots(),
      entity: 'item',
      matchesPending: (w) =>
          direction == null || w.payload['direction'] == direction,
      fromSnapshot: BorrowedItemModel.fromFirestore,
      fromPending: (w) =>
          BorrowedItemModel.fromMap(w.payload, id: w.documentId),
      idOf: (item) => item.itemId!,
    );
  }

  // ---------------------------------------------------------------------------
  // ACTIVITY FEED AND NOTIFICATIONS
  // ---------------------------------------------------------------------------

  Future<void> queuePersonalExpense({
    required int minor,
    required String currency,
    required String category,
    required DateTime spentAt,
    String? merchant,
    List<String>? receiptItems,
    WriteIdentity? identity,
  }) async {
    if (minor <= 0 ||
        minor > maxMoneyMinor ||
        category.trim().isEmpty ||
        !RegExp(r'^[A-Z]{3}$').hasMatch(currency) ||
        spentAt.isAfter(DateTime.now())) {
      throw ArgumentError('Invalid expense');
    }
    final uid = requiredUid;
    final id = userRef(uid).collection('activities').doc(identity?.id).id;
    await DatabaseHelper.instance.enqueueWrite(
      id: 'expense_$id',
      entity: 'personal_expense',
      identity: identity,
      documentId: id,
      uid: uid,
      payload: {
        'activityId': id,
        'type': 'personal_expense',
        'title': category.trim(),
        'subtitle': 'Personal expense',
        'amount': minor / 100,
        'amountMinor': minor,
        'currency': currency,
        'status': 'Paid',
        'spentAt': spentAt,
        'merchant': ?merchant,
        'receiptItems': ?receiptItems,
      },
    );
    _syncInBackground(uid);
  }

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

  Stream<List<Map<String, dynamic>>> watchActivityRows({int limit = 20}) {
    return _watchWithPending<Map<String, dynamic>>(
      snapshots: watchActivities(limit: limit),
      entity: 'personal_expense',
      matchesPending: (_) => true,
      fromSnapshot: (doc) => {...doc.data(), 'activityId': doc.id},
      fromPending: (write) => {
        ...write.payload,
        'activityId': write.documentId,
        'status': 'Pending sync',
      },
      idOf: (data) => data['activityId'] as String,
    ).map((rows) => rows.take(limit).toList());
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
    int limit = 50,
  }) {
    if (limit <= 0) {
      throw ArgumentError.value(limit, 'limit', 'Must be greater than zero.');
    }
    Query<Map<String, dynamic>> query = _privateCollection('notifications');
    if (unreadOnly) {
      query = query.where('isRead', isEqualTo: false);
    }
    return query
        .orderBy('createdAt', descending: true)
        .limit(limit)
        .snapshots();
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
  Future<String> createGroup(GroupModel group) async {
    final now = FieldValue.serverTimestamp();
    final ref = _firestore.collection('groups').doc();
    final uid = requiredUid;
    final currentUser = FirebaseAuth.instance.currentUser!;
    final memberName = currentUser.displayName?.trim().isNotEmpty == true
        ? currentUser.displayName!.trim()
        : currentUser.email?.split('@').first ?? 'Me';
    final memberRef = ref.collection('members').doc(uid);
    await _firestore.runTransaction((transaction) async {
      transaction.set(ref, <String, dynamic>{
        ...group.toMap(),
        'groupId': ref.id,
        'createdByUid': uid,
        'memberUids': <String>[uid],
        'memberCount': 1,
        'totalExpensesAmount': 0,
        'expensesCount': 0,
        'lastExpenseId': '',
        'createdAt': now,
        'updatedAt': now,
      });
      transaction.set(memberRef, <String, dynamic>{
        'memberId': uid,
        'name': memberName,
        'linkedUid': uid,
        'nameLower': memberName.toLowerCase(),
        'totalPaid': 0,
        'totalOwedShare': 0,
        'netBalance': 0,
        'addedAt': now,
      });
    });
    return ref.id;
  }

  Stream<List<GroupModel>> watchMyGroups() {
    return _firestore
        .collection('groups')
        .where('memberUids', arrayContains: requiredUid)
        .orderBy('updatedAt', descending: true)
        .snapshots()
        .map(
          (snapshot) => snapshot.docs.map(GroupModel.fromFirestore).toList(),
        );
  }

  /// Adds a member to groups/{groupId}/members.
  Future<String> addGroupMember(String groupId, GroupMemberModel member) async {
    if (member.linkedUid != null) {
      throw ArgumentError(
        'Registered friends must be added using addGroupFriend.',
      );
    }
    final now = FieldValue.serverTimestamp();
    final groupRef = _firestore.collection('groups').doc(groupId);
    final ref = groupRef.collection('members').doc();
    await _firestore.runTransaction((transaction) async {
      final groupSnapshot = await transaction.get(groupRef);
      if (!groupSnapshot.exists) {
        throw StateError('Group $groupId no longer exists.');
      }
      transaction.set(ref, <String, dynamic>{
        ...member.toMap(),
        'memberId': ref.id,
        'nameLower': member.name.trim().toLowerCase(),
        'addedAt': now,
      });
      transaction.update(groupRef, <String, dynamic>{
        'memberCount': FieldValue.increment(1),
        'updatedAt': now,
      });
    });
    return ref.id;
  }

  Future<String> addGroupFriend(
    String groupId,
    UserDirectoryModel friend,
  ) async {
    final uid = requiredUid;
    if (friend.uid == uid) {
      throw ArgumentError('You are already a member of this group.');
    }

    final groupRef = _firestore.collection('groups').doc(groupId);
    final friendshipRef = userRef(uid).collection('friends').doc(friend.uid);
    final memberRef = groupRef.collection('members').doc(friend.uid);
    final now = FieldValue.serverTimestamp();

    await _firestore.runTransaction((transaction) async {
      final groupSnapshot = await transaction.get(groupRef);
      final friendshipSnapshot = await transaction.get(friendshipRef);
      final memberSnapshot = await transaction.get(memberRef);
      final groupData = groupSnapshot.data();
      if (groupData == null) {
        throw StateError('Group $groupId no longer exists.');
      }
      if (groupData['createdByUid'] != uid) {
        throw StateError('Only the group creator can add app friends.');
      }
      if (!friendshipSnapshot.exists ||
          friendshipSnapshot.data()?['friendUid'] != friend.uid) {
        throw StateError('Only accepted friends can join this group.');
      }
      if (memberSnapshot.exists) {
        throw StateError('${friend.displayName} is already in this group.');
      }

      final memberUids = List<String>.from(
        groupData['memberUids'] as List? ?? const <String>[],
      );
      if (memberUids.contains(friend.uid)) {
        throw StateError('${friend.displayName} is already in this group.');
      }

      transaction.set(memberRef, <String, dynamic>{
        'memberId': friend.uid,
        'name': friend.displayName,
        'nameLower': friend.displayName.trim().toLowerCase(),
        'linkedUid': friend.uid,
        if (friend.photoUrl != null) 'photoUrl': friend.photoUrl,
        'totalPaid': 0,
        'totalOwedShare': 0,
        'netBalance': 0,
        'addedAt': now,
      });
      transaction.update(groupRef, <String, dynamic>{
        'memberUids': <String>[...memberUids, friend.uid],
        'memberCount': FieldValue.increment(1),
        'lastAddedUid': friend.uid,
        'updatedAt': now,
      });
    });
    return friend.uid;
  }

  Stream<List<GroupMemberModel>> watchGroupMembers(String groupId) {
    return _firestore
        .collection('groups')
        .doc(groupId)
        .collection('members')
        .orderBy('nameLower')
        .snapshots()
        .map(
          (snapshot) =>
              snapshot.docs.map(GroupMemberModel.fromFirestore).toList(),
        );
  }

  Future<void> deleteGroupMember(String groupId, String memberId) async {
    final uid = requiredUid;
    final groupRef = _firestore.collection('groups').doc(groupId);
    final memberRef = groupRef.collection('members').doc(memberId);
    await _firestore.runTransaction((transaction) async {
      final groupSnapshot = await transaction.get(groupRef);
      final memberSnapshot = await transaction.get(memberRef);
      final groupData = groupSnapshot.data();
      final memberData = memberSnapshot.data();
      if (groupData == null || memberData == null) return;
      if (groupData['createdByUid'] != uid) {
        throw StateError('Only the group creator can remove members.');
      }
      final linkedUid = memberData['linkedUid'] as String?;
      if (linkedUid == uid) {
        throw StateError('The group creator cannot remove themself.');
      }

      transaction.delete(memberRef);
      final updates = <String, dynamic>{
        'memberCount': FieldValue.increment(-1),
        'updatedAt': FieldValue.serverTimestamp(),
      };
      if (linkedUid != null) {
        final memberUids = List<String>.from(
          groupData['memberUids'] as List? ?? const <String>[],
        )..remove(linkedUid);
        updates
          ..['memberUids'] = memberUids
          ..['lastRemovedUid'] = linkedUid;
      }
      transaction.update(groupRef, updates);
    });
  }

  /// Adds a shared expense. The caller supplies the already-calculated
  /// participant shares (equal, exact, or percentage).
  Future<String> addGroupExpense(
    String groupId,
    ExpenseModel expense, {
    bool background = false,
    WriteIdentity? identity,
  }) async {
    final ref = _firestore
        .collection('groups')
        .doc(groupId)
        .collection('expenses')
        .doc(identity?.id);
    final uid = requiredUid;
    await DatabaseHelper.instance.enqueueWrite(
      id: 'group_expense_${ref.id}',
      uid: uid,
      entity: 'group_expense',
      identity: identity,
      documentId: ref.id,
      payload: <String, dynamic>{
        ...expense.toMap(),
        'expenseId': ref.id,
        'groupId': groupId,
        'createdByUid': uid,
        'createdAt': DateTime.now(),
      },
    );
    if (background) {
      _syncInBackground(uid);
    } else {
      await _trySyncQueuedWrites(uid);
    }
    return ref.id;
  }

  static final _outbox = OutboxWorker();

  Future<void> managePending(
    PendingWrite write, {
    required bool discard,
  }) async {
    final owner = requiredUid;
    if (write.uid != owner) throw StateError('Account changed.');
    await _outbox.manage(owner, () async {
      final helper = DatabaseHelper.instance;
      if (discard) {
        await helper.discard(write, uid: owner);
      } else {
        await helper.retryPendingWrite(write.id, uid: owner);
      }
    });
    if (!discard) _syncInBackground(owner);
  }

  Future<void> syncPendingWrites() {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) return Future<void>.value();
    return _outbox.run(
      uid,
      () => _outbox.drain(
        uid: uid,
        helper: DatabaseHelper.instance,
        isOwner: () => FirebaseAuth.instance.currentUser?.uid == uid,
        apply: _syncPendingWrite,
      ),
    );
  }

  Future<bool> isPendingWrite(String operationId) {
    return DatabaseHelper.instance.hasPendingWrite(
      operationId,
      uid: requiredUid,
    );
  }

  void _syncInBackground(String uid) {
    unawaited(
      _trySyncQueuedWrites(uid).catchError((Object error) {
        developer.log(
          'Queued write will retry on the next sync.',
          name: 'HisabMate.sync',
        );
      }),
    );
  }

  Future<void> queueRepayment(
    DebtModel debt,
    int minor,
    DateTime paidAt, {
    WriteIdentity? identity,
    String paymentMethod = 'unspecified',
    String? note,
  }) async {
    final uid = requiredUid;
    validatedPayment(debt, minor, paidAt);
    final id = userRef(uid).collection('activities').doc(identity?.id).id;
    await DatabaseHelper.instance.enqueueWrite(
      id: 'repayment_$id',
      uid: uid,
      entity: 'repayment',
      identity: identity,
      documentId: id,
      payload: {
        'debtId': debt.debtId!,
        'minor': minor,
        'paymentMethod': paymentMethod,
        'note': note,
        'personContact': debt.personContact,
        'paidAt': paidAt,
        'direction': debt.direction,
        'currency': debt.currency,
        'personName': debt.personName,
      },
    );
    _syncInBackground(uid);
  }

  Future<String> queueItem(
    BorrowedItemModel item, {
    WriteIdentity? identity,
  }) async {
    final uid = requiredUid;
    final id = userRef(uid).collection('borrowed_items').doc(identity?.id).id;
    await DatabaseHelper.instance.enqueueWrite(
      id: 'item_$id',
      uid: uid,
      entity: 'item',
      identity: identity,
      documentId: id,
      payload: item.toMap(),
    );
    _syncInBackground(uid);
    return id;
  }

  Future<void> _trySyncQueuedWrites(String uid) async {
    if (FirebaseAuth.instance.currentUser?.uid == uid) {
      await syncPendingWrites();
    }
  }

  Future<void> _syncPendingWrite(PendingWrite write) async {
    if (requiredUid != write.uid) throw StateError('Account changed.');
    if (write.entity == 'personal_expense') {
      final ref = userRef(write.uid)
          .collection('activities')
          .doc(write.documentId);
      final data = Map<String, dynamic>.from(write.payload);
      _restoreDateFields(data, ['spentAt']);
      await _firestore.runTransaction((tx) async {
        if (!(await tx.get(ref)).exists) {
          tx.set(ref, {...data, 'createdAt': FieldValue.serverTimestamp()});
        }
      });
      return;
    }
    if (write.entity == 'item') {
      await addBorrowedItem(
        BorrowedItemModel.fromMap(write.payload),
        queuedId: write.documentId,
        queuedOwner: write.uid,
      );
      return;
    }
    if (write.entity == 'repayment') {
      await recordRepayment(
        debtId: write.payload['debtId'] as String,
        amount: (write.payload['minor'] as int) / 100,
        paymentMethod:
            write.payload['paymentMethod'] as String? ?? 'unspecified',
        note: write.payload['note'] as String?,
        paidAt: Timestamp.fromDate(
          DateTime.parse(write.payload['paidAt'] as String),
        ),
        queued: write,
      );
      return;
    }
    if (write.entity == 'debt') {
      final profileRef = userRef(write.uid);
      final debtRef = profileRef.collection('debts').doc(write.documentId);
      final activityRef = profileRef
          .collection('activities')
          .doc('created_${write.documentId}');
      final data = Map<String, dynamic>.from(write.payload);
      _restoreDateFields(data, const <String>['issuedDate', 'dueDate']);
      final totalMinor = moneyMinor(data['totalAmount'] as num);
      final paidMinor = moneyMinor(data['paidAmount'] as num? ?? 0);
      if (totalMinor <= 0 || paidMinor < 0 || paidMinor > totalMinor) {
        throw StateError('Invalid debt balance.');
      }
      final total = totalMinor / 100;
      final remaining = (totalMinor - paidMinor) / 100;
      data.addAll({
        'totalAmount': total,
        'paidAmount': paidMinor / 100,
        'remainingAmount': remaining,
        'totalAmountMinor': totalMinor,
        'paidAmountMinor': paidMinor,
        'remainingAmountMinor': totalMinor - paidMinor,
      });
      final isLent = data['direction'] == 'lent';

      await _firestore.runTransaction((transaction) async {
        final profileSnapshot = await transaction.get(profileRef);
        final debtSnapshot = await transaction.get(debtRef);
        if (debtSnapshot.exists) return;
        final now = FieldValue.serverTimestamp();
        transaction.set(debtRef, <String, dynamic>{
          ...data,
          'createdAt': now,
          'updatedAt': now,
        });
        if (remaining > 0) {
          _applySummaryDelta(
            transaction,
            profileSnapshot,
            profileRef,
            toReceiveDelta: isLent ? remaining : 0,
            toPayDelta: isLent ? 0 : remaining,
            netBalanceDelta: isLent ? remaining : -remaining,
          );
        }
        transaction.set(activityRef, <String, dynamic>{
          'activityId': activityRef.id,
          'type': 'debt',
          'title': data['personName'] ?? 'Unknown',
          'subtitle': '${isLent ? 'Lent' : 'Borrowed'} • ${data['title']}',
          'amount': total,
          'currency': data['currency'] ?? 'PKR',
          'status': switch (data['status'] as String? ?? 'pending') {
            'paid' => 'Paid',
            'partial' => 'Partial',
            _ => 'Pending',
          },
          'referencePath': debtRef.path,
          'createdAt': now,
        });
      });
      return;
    }

    if (write.entity == 'group_expense') {
      final groupId = write.payload['groupId'] as String;
      final groupRef = _firestore.collection('groups').doc(groupId);
      final expenseRef = groupRef.collection('expenses').doc(write.documentId);
      final data = Map<String, dynamic>.from(write.payload)..remove('groupId');
      _restoreDateFields(data, const <String>['date']);
      data['participantMemberIds'] ??=
          (data['participants'] as List? ?? const <dynamic>[])
              .whereType<Map>()
              .map((participant) => participant['memberId'])
              .whereType<String>()
              .toList();
      await _firestore.runTransaction((transaction) async {
        final groupSnapshot = await transaction.get(groupRef);
        final expenseSnapshot = await transaction.get(expenseRef);
        if (!groupSnapshot.exists) {
          throw StateError('Group $groupId does not exist on Firestore.');
        }
        if (expenseSnapshot.exists) return;
        final group = groupSnapshot.data()!;
        if (data['currency'] != (group['currency'] ?? 'PKR')) {
          throw StateError('Group currency changed. Review this expense.');
        }
        final totalMinor = moneyMinor(data['amount'] as num);
        final participants = (data['participants'] as List).cast<Map>();
        final participantKeys = participants.map((p) => p['memberId']).toList();
        if (totalMinor <= 0 ||
            participants.isEmpty ||
            participantKeys.any((id) => id is! String || id.isEmpty) ||
            participantKeys.toSet().length != participantKeys.length ||
            data['payerMemberId'] is! String ||
            participants.any(
              (p) => p['share'] is! num || moneyMinor(p['share'] as num) < 0,
            ) ||
            participants.fold<int>(
                  0,
                  (subtotal, p) => subtotal + moneyMinor(p['share'] as num),
                ) !=
                totalMinor) {
          throw StateError('Invalid expense split. Review this expense.');
        }
        data['amountMinor'] = totalMinor;
        data['participantMemberIds'] = participantKeys;

        final participantIds = <String>{
          ...(data['participantMemberIds'] as List).whereType<String>(),
          write.uid,
          if (data['payerMemberId'] is String) data['payerMemberId'] as String,
        };
        final memberSnapshots =
            <String, DocumentSnapshot<Map<String, dynamic>>>{};
        for (final memberId in participantIds) {
          final memberRef = groupRef.collection('members').doc(memberId);
          memberSnapshots[memberId] = await transaction.get(memberRef);
        }

        if (memberSnapshots.values.any((member) => !member.exists)) {
          throw StateError(
            'A group member is no longer available. Review this expense.',
          );
        }
        final now = FieldValue.serverTimestamp();
        transaction.set(expenseRef, <String, dynamic>{
          ...data,
          'createdAt': now,
          'updatedAt': now,
        });
        transaction.update(groupRef, <String, dynamic>{
          'totalExpensesAmount': FieldValue.increment(
            (data['amount'] as num).toDouble(),
          ),
          'expensesCount': FieldValue.increment(1),
          'lastExpenseId': write.documentId,
          'updatedAt': now,
        });

        final sharesByMemberId = <String, num>{
          for (final participant in participants.whereType<Map>())
            if (participant['memberId'] is String &&
                participant['share'] is num)
              participant['memberId'] as String: participant['share'] as num,
        };
        final groupName = groupSnapshot.data()?['name']?.toString() ?? 'Group';
        final expenseTitle = data['title']?.toString() ?? 'Shared expense';
        final currency = data['currency']?.toString() ?? 'PKR';
        final senderName =
            memberSnapshots[write.uid]?.data()?['name']?.toString() ??
            'A group member';
        for (final entry in memberSnapshots.entries) {
          final memberData = entry.value.data();
          final linkedUid = memberData?['linkedUid'] as String?;
          if (!entry.value.exists ||
              linkedUid == null ||
              linkedUid == write.uid ||
              !sharesByMemberId.containsKey(entry.key)) {
            continue;
          }
          final notificationRef = userRef(linkedUid)
              .collection('notifications')
              .doc('group_expense_${write.documentId}');
          final share = sharesByMemberId[entry.key];
          final amountText = share == null
              ? ''
              : ' Your share: $currency ${share.toStringAsFixed(2)}.';
          transaction.set(notificationRef, <String, dynamic>{
            'notificationId': notificationRef.id,
            'type': 'shared_expense',
            'title': 'New shared expense',
            'body':
                '$senderName added '
                '"$expenseTitle" in $groupName.$amountText',
            'groupId': groupId,
            'expenseId': write.documentId,
            'groupName': groupName,
            'expenseTitle': expenseTitle,
            'amount': data['amount'],
            'currency': currency,
            'share': share,
            'senderUid': write.uid,
            'senderName': senderName,
            'recipientUid': linkedUid,
            'isRead': false,
            'createdAt': now,
          });
        }
      });
      return;
    }

    throw StateError('Unsupported queued write: ${write.entity}.');
  }

  Stream<List<ExpenseModel>> watchGroupExpenses(String groupId) {
    return _watchWithPending<ExpenseModel>(
      snapshots: _firestore
          .collection('groups')
          .doc(groupId)
          .collection('expenses')
          .orderBy('date', descending: true)
          .snapshots(),
      entity: 'group_expense',
      matchesPending: (write) => write.payload['groupId'] == groupId,
      fromSnapshot: ExpenseModel.fromFirestore,
      fromPending: (write) => ExpenseModel.fromMap(
        write.payload,
        id: write.documentId,
        isPendingSync: true,
      ),
      idOf: (expense) => expense.expenseId!,
    );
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
      'recordedByUid': requiredUid,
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

  Stream<List<T>> _watchWithPending<T>({
    required Stream<QuerySnapshot<Map<String, dynamic>>> snapshots,
    required String entity,
    required bool Function(PendingWrite) matchesPending,
    required T Function(QueryDocumentSnapshot<Map<String, dynamic>>)
    fromSnapshot,
    required T Function(PendingWrite) fromPending,
    required String Function(T) idOf,
    List<T> Function(List<T>, List<PendingWrite>)? decorate,
    String? relatedEntity,
  }) {
    final owner = requiredUid;
    return Stream<List<T>>.multi((controller) {
      Map<String, T>? remote;
      List<PendingWrite>? queue;
      bool current() => FirebaseAuth.instance.currentUser?.uid == owner;
      void emit() {
        final pending = queue;
        if (!current() || pending == null) return;
        try {
          final local = [
            for (final write in pending)
              if (write.failure == null &&
                  write.entity == entity &&
                  !(remote?.containsKey(write.documentId) ?? false))
                fromPending(write),
          ];
          if (remote == null && local.isEmpty) return;
          final rows = <T>[...local.reversed, ...?remote?.values];
          controller.add(decorate?.call(rows, pending) ?? rows);
        } catch (error, stack) {
          controller.addError(error, stack);
        }
      }

      void remoteError(Object e, StackTrace stack) {
        remote = null;
        controller.addError(e, stack);
      }

      final remoteSubscription = snapshots.listen((snapshot) {
        if (!current()) return;
        try {
          // Queue notifications never decode a Firestore document again.
          final values = <String, T>{};
          for (final doc in snapshot.docs) {
            final value = fromSnapshot(doc);
            values[idOf(value)] = value;
          }
          remote = values;
          emit();
        } catch (e, stack) {
          remoteError(e, stack);
        }
      }, onError: remoteError);
      final localSubscription = DatabaseHelper.instance
          .watchPending(owner)
          .listen(
            (writes) {
              final relevant = [
                for (final write in writes)
                  if (write.entity == relatedEntity ||
                      (write.entity == entity && matchesPending(write)))
                    write,
              ];
              if (queue != null && samePendingRows(queue!, relevant)) return;
              queue = relevant;
              emit();
            },
            onError: (Object e, StackTrace stack) {
              queue = null;
              controller.addError(e, stack);
            },
          );
      controller.onCancel = () async {
        await Future.wait([
          remoteSubscription.cancel(),
          localSubscription.cancel(),
        ]);
      };
    });
  }

  void _restoreDateFields(Map<String, dynamic> data, Iterable<String> fields) {
    for (final field in fields) {
      final value = data[field];
      if (value is String) {
        final date = DateTime.tryParse(value);
        if (date == null) {
          throw StateError('Queued date field "$field" is invalid.');
        }
        data[field] = date;
      }
    }
  }
}
