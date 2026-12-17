# HisabMate Database Backend Learning Guide

This guide explains how HisabMate stores, protects, and updates data with
Firebase Authentication and Cloud Firestore.

## 1. What was implemented

The main database class is [lib/database.dart](lib/database.dart). It centralizes
all Firestore operations instead of placing database calls in individual
screens.

The backend now includes:

- User profile creation for email and Google sign-in.
- Limited name search, friend requests, and accepted friend links.
- User-scoped contacts, debts, repayments, items, activity, and notifications.
- Shared group, member, expense, and settlement collections.
- Live group expense access for registered members only; friendship does not
  expose private debts or personal records.
- Atomic repayment transactions.
- Live Firestore streams for UI updates.
- Firestore security rules in [firestore.rules](firestore.rules).
- Recommended composite indexes in [firestore.indexes.json](firestore.indexes.json).
- Firebase artifacts excluded through [.gitignore](.gitignore).

The complete data design is in [DATABASE_SCHEMA.md](DATABASE_SCHEMA.md).

## 2. How Firebase startup works

[lib/main.dart](lib/main.dart) runs `Firebase.initializeApp(...)` before
`runApp`. Flutter needs this initialization before Authentication or Firestore
can be used.

The app uses [lib/firebase_options.dart](lib/firebase_options.dart), which was
generated for the `hisaabmateapp` Firebase project. It contains public app
configuration; it is not the same as a private service-account key.

## 3. Authentication and profile creation

### Email sign-up

The [signup screen](lib/screens/signup_screen.dart) first creates a Firebase
Authentication user. It then calls `Database.saveUserProfile(...)`.

This is two systems with one shared identity:

1. Firebase Authentication creates the UID.
2. Firestore stores `users/{uid}` profile and dashboard data.

The UID is the security boundary. No screen should choose another user's UID.

### Email login

The [login screen](lib/screens/login_screen.dart) signs in with email and
password, then merges the latest profile fields with Firestore.

### Google login

Google login uses `AuthService.signInWithGoogle()`. After Firebase returns a
user, login merges that user's name, email, photo, and provider list into
`users/{uid}`.

On authentication-state restoration, the sync service also refreshes the
signed-in user's limited `userDirectory/{uid}` entry. This lets existing
verified accounts appear in friend search after updating the app without
requiring a new account. Unverified password accounts are not searchable.

## 4. Why the database class exists

Screen files should usually handle UI and navigation. Database files should
handle Firestore paths and write shapes.

Example:

```dart
final database = Database();
await database.addDebt(<String, dynamic>{
  'direction': 'lent',
  'personName': 'Ali',
  'title': 'Shopping',
  'totalAmount': 1500,
  'paidAmount': 0,
  'status': 'pending',
});
```

The service creates the `debts/{debtId}` ID, adds timestamps, and calculates
`remainingAmount`. A screen does not need to know the collection path.

## 5. Collection hierarchy

```text
users/{uid}
├── contacts/{contactId}
├── friends/{friendUid}
├── debts/{debtId}
│   └── repayments/{repaymentId}
├── borrowed_items/{itemId}
├── activities/{activityId}
└── notifications/{notificationId}

userDirectory/{uid}
friendships/{friendshipId}

groups/{groupId}
├── members/{memberId}
├── expenses/{expenseId}
└── settlements/{settlementId}
```

Private records use the signed-in UID. Shared groups use a top-level
`memberUids` array because many users may need access. A user directory entry
contains only a display name and optional photo. Users send and accept friend
requests before they can be added to a group. Only group membership grants
access to live shared expenses; friendship never exposes either user's private
debts or personal data.

## 6. How document IDs work

For an automatic ID:

```dart
final ref = _firestore.collection('users').doc(uid).collection('contacts').doc();
await ref.set(...);
```

Calling `.doc()` without an ID asks Firestore for a unique ID. The code stores
that ID inside the document as `contactId`, `debtId`, and similar fields.

## 7. Server timestamps

The app uses `FieldValue.serverTimestamp()` instead of the device clock.
Server timestamps are safer because devices can have incorrect clocks.

Example:

```dart
'createdAt': FieldValue.serverTimestamp(),
'updatedAt': FieldValue.serverTimestamp(),
```

## 8. Merge writes

`saveUserProfile` uses:

```dart
set(data, SetOptions(merge: true));
```

Merge writes update only supplied fields. They preserve fields such as
notification preferences and FCM tokens.

## 9. Repayment transactions

Recording a repayment uses `runTransaction`. Firestore executes the debt,
repayment, and dashboard updates together.

The transaction:

1. Reads the debt.
2. Validates that the repayment is positive.
3. Rejects a payment above the remaining balance.
4. Creates the repayment document.
5. Updates `paidAmount`, `remainingAmount`, `status`, and `settledAt`.
6. Updates the matching `toReceive` or `toPay` profile total.

The repayment is committed only if every step succeeds.

This is important because a network failure must not leave "money paid" stored
without a repayment log, or vice versa.

## 10. Why transactions use dot notation

The dashboard summary is a nested map:

```dart
summary: {
  toReceive: 1000,
  toPay: 200,
  netBalance: 800,
  activeBorrowedItemsCount: 3,
}
```

Updating `'summary.toReceive'` changes only that nested field. It avoids
replacing the entire `summary` map and accidentally deleting `netBalance` or
`activeBorrowedItemsCount`.

## 11. Live data streams

Methods such as `watchDebts()` return `Stream<QuerySnapshot<...>>`.
The UI can listen to the stream and rebuild when Firestore changes.

Example:

```dart
StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
  stream: database.watchDebts(direction: 'lent'),
  builder: (context, snapshot) {
    // Build debt widgets here.
  },
)
```

Streams provide real-time updates after another device writes data.
Registered friends added to the same group are added to `memberUids` and the
group's `members` collection in one transaction. Their existing
`watchMyGroups()` and `watchGroupExpenses()` streams then receive the group's
updates in real time.

## 12. Security rules

[firestore.rules](firestore.rules) grants private data access only when:

```text
request.auth.uid == users/{uid}
```

Shared group access requires the signed-in UID to exist in
`resource.data.memberUids`.

Example concepts:

- A logged-in user may read and write their own profile.
- A logged-in user may not read another user's private debts.
- A group member may read and update that group's subcollections.
- A non-member may not create or access that group.

Security is enforced server-side. Dart checks are not security controls.

## 13. Composite indexes

[firestore.indexes.json](firestore.indexes.json) declares index combinations
used by queries such as:

- debt status plus due date
- direction plus creation date
- item status plus return date
- unread notifications plus creation date
- user's groups plus update date

Firestore may require a composite index even when each field is individually
valid.

## 14. Test locally

Run Flutter analysis:

```powershell
flutter analyze
```

Run tests:

```powershell
flutter test
```

## 15. Deploy Firestore rules and indexes

Install and log into the Firebase CLI once:

```powershell
npm install -g firebase-tools
firebase login
```

Select the project:

```powershell
firebase use hisaabmateapp
```

Deploy only Firestore rules and indexes:

```powershell
firebase deploy --only firestore
```

The files were deployed from `firebase.json`, which now references:

- `firestore.rules`
- `firestore.indexes.json`

## 16. Suggested manual test checklist

1. Create a new account.
2. Open Firebase Console and confirm `users/{uid}` exists.
3. Confirm `summary`, `notificationPrefs`, and `authProviders` exist.
4. Add a contact and confirm `users/{uid}/contacts/{contactId}` exists.
5. Add a debt and verify `remainingAmount` equals `totalAmount`.
6. Record a partial repayment and verify:
   - `paidAmount` increased.
   - `remainingAmount` decreased.
   - status changed to `partial`.
   - a repayment document was created.
7. Repay the full debt and verify status is `paid`.
8. Log out and attempt to view private Firestore data; rules should deny it.
9. Create a group and verify that `memberUids` contains the creator UID.
10. Add expenses and settlements and confirm subdocuments appear.

## 17. Learning outcomes

After working through this backend, you should understand:

- How Firebase Authentication UID values connect to Firestore documents.
- How collection and subcollection paths represent application ownership.
- Why merge writes preserve existing profile settings.
- How server timestamps avoid client-clock problems.
- Why nested data is updated with dot notation.
- How transactions prevent partial database updates.
- How streams turn database changes into live UI updates.
- How Firestore rules enforce security outside Dart code.
- Why composite indexes matter for filtered and sorted queries.
- How to test and deploy backend configuration safely.

## 18. Important security reminder

Never place a Firebase service-account private key in this repository or in
Flutter code. `.gitignore` excludes local environment and service-account files,
but existing private files already tracked by Git would need to be removed
from history with a credential review and rotation.
