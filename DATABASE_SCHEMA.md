# HisabMate — Complete Database Schema

This document defines the complete database schema for **HisabMate** (Firebase project: `hisaabmateapp`), derived from every screen and feature across the codebase:

- **Authentication & Profile:** `SplashScreen`, `LoginScreen`, `SignUpScreen`, `ForgotPasswordScreen`, `AuthService` (`google_signin.dart`)
- **Dashboard, Balances & Activity:** `HomeScreen` (`To Receive`, `To Pay`, `Recent Activity`, header receipts & notifications, bottom nav tabs)
- **Groups & Shared Expenses:** `SharedExpensesScreen`, `AddExpenseScreen`
- **Debts & Partial Repayments:** `DebtTrackingScreen`, `OnboardingScreen` (slide 2)
- **Borrowed/Lent Physical Items & Reminders:** `BorrowedItemsScreen`, `OnboardingScreen` (slide 3)

**Recommended Database:** **Cloud Firestore** (supports structured collections/subcollections, atomic transactions for partial repayments, filtered queries, and built-in offline persistence). An equivalent **Firebase Realtime Database** tree is also included at the end if you choose RTDB (`https://hisaabmateapp-default-rtdb.firebaseio.com`).

---

## 1. Entity Relationship Overview

```mermaid
erDiagram
    USERS ||--o{ CONTACTS : "has"
    USERS ||--o{ DEBTS : "owns"
    USERS ||--o{ BORROWED_ITEMS : "tracks"
    USERS ||--o{ ACTIVITIES : "views"
    USERS ||--o{ NOTIFICATIONS : "receives"
    USERS }o--o{ USERS : "friends"
    USERS }o--o{ GROUPS : "participates in"
    USERS ||--|| USER_DIRECTORY : "publishes limited profile"
    USERS ||--o{ FRIENDSHIPS : "requests/accepts"

    GROUPS ||--o{ GROUP_MEMBERS : "contains"
    GROUPS ||--o{ EXPENSES : "records"
    GROUPS ||--o{ SETTLEMENTS : "settles"

    DEBTS ||--o{ REPAYMENTS : "tracks partial/full"
```

---

## 2. Cloud Firestore Collection Hierarchy

```text
users/{uid}
 ├── contacts/{contactId}
 ├── friends/{friendUid}
 ├── debts/{debtId}
 │    └── repayments/{repaymentId}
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

> **Why top-level `groups` + user-scoped subcollections?**
> - Personal debts, borrowed items, contacts, and notifications belong strictly to one user (`users/{uid}/...`), making queries and security rules simple and fast.
> - `userDirectory` contains only a signed-in user's searchable name and optional photo; it never exposes email, debts, or account summaries.
> - `friendships` records requests and their accepted/declined state. Acceptance creates reciprocal `users/{uid}/friends/{friendUid}` links.
> - Friend status alone does not share personal records. Only authenticated members of a `groups/{groupId}` can read that group's live expenses.
> - Groups can still contain manual, non-app participants, but only registered members in `memberUids` can access the live group data.

---

## 3. Detailed Collection Schemas

### 3.1 `users/{uid}`
Stores the authenticated user profile and cached dashboard summary totals (`HomeScreen`).

| Field | Type | Required | Description | Source in App |
| :--- | :--- | :--- | :--- | :--- |
| `uid` | `string` | Yes | Firebase Auth UID | `FirebaseAuth.currentUser.uid` |
| `displayName` | `string` | Yes | Full name (e.g., `"Ahmad"`) | `SignUpScreen`, `HomeScreen` |
| `email` | `string` | Yes | User email address | `LoginScreen`, `SignUpScreen` |
| `photoUrl` | `string \| null` | No | Profile photo (from Google Sign-In) | `google_signin.dart` |
| `phoneNumber` | `string \| null` | No | Optional phone/WhatsApp number | Friend matching & reminders |
| `authProviders` | `array<string>` | Yes | e.g., `["password"]`, `["google.com"]` | `LoginScreen`, `google_signin.dart` |
| `defaultCurrency` | `string` | Yes | Default `"PKR"` | `HomeScreen`, `AddExpenseScreen` |
| `summary` | `map` | Yes | Cached totals for fast `HomeScreen` load: `{ toReceive: number, toPay: number, netBalance: number, activeBorrowedItemsCount: number }` | `HomeScreen` (`To Receive` / `To Pay`) |
| `notificationPrefs` | `map` | Yes | `{ debtReminders: bool, itemReturnReminders: bool, expenseAlerts: bool }` | `OnboardingScreen`, `HomeScreen` |
| `fcmTokens` | `array<string>` | No | Device tokens for push reminders | Notifications |
| `createdAt` | `timestamp` | Yes | Account creation timestamp | `SignUpScreen` |
| `updatedAt` | `timestamp` | Yes | Last profile/summary update | All writes |
| `lastLoginAt` | `timestamp` | Yes | Last sign-in timestamp | `LoginScreen` |

---

### 3.2 `users/{uid}/contacts/{contactId}`
Stores private people/contacts used for personal records. These contact entries are not friend requests and do not grant access to another account's data.

| Field | Type | Required | Description | Source in App |
| :--- | :--- | :--- | :--- | :--- |
| `contactId` | `string` | Yes | Document ID | Auto-generated |
| `name` | `string` | Yes | Display name (e.g., `"Okasha"`, `"Ali Ibrahim"`, `"Talha"`) | `HomeScreen`, `SharedExpensesScreen` |
| `nameLower` | `string` | Yes | Lowercase name for duplicate prevention | `SharedExpensesScreen.addMember()` |
| `phone` | `string \| null` | No | Optional phone number | WhatsApp/SMS reminders |
| `email` | `string \| null` | No | Optional private contact detail | Manual contact entry |
| `linkedUid` | `string \| null` | No | Optional linked account reference; does not itself grant access | Contact matching |
| `netBalance` | `number` | Yes | Positive = they owe you; negative = you owe them | People tab summary |
| `activeDebtsCount` | `number` | Yes | Count of unsettled debts with this person | People tab |
| `activeItemsCount` | `number` | Yes | Count of unreturned borrowed/lent items | People tab |
| `createdAt` | `timestamp` | Yes | Creation time | — |
| `updatedAt` | `timestamp` | Yes | Last interaction time | — |

---

### 3.2.1 `userDirectory/{uid}`
Minimal signed-in-user directory used for name-prefix search. A directory entry is written from the authenticated user's profile and is removed for unverified password accounts.

| Field | Type | Required | Description |
| :--- | :--- | :--- | :--- |
| `uid` | `string` | Yes | Firebase Authentication UID; same as document ID |
| `displayName` | `string` | Yes | Public search name |
| `nameLower` | `string` | Yes | Lowercase name used for prefix search |
| `photoUrl` | `string \| null` | No | Optional account photo; no email or private balances are exposed |
| `updatedAt` | `timestamp` | Yes | Last directory sync |

Search is restricted to authenticated clients and a maximum of 20 results per query.

### 3.2.2 `friendships/{friendshipId}` and `users/{uid}/friends/{friendUid}`
`friendships` stores the single request/response record for a pair of accounts. The document ID is a deterministic encoding of the two UIDs, so duplicate requests for the same pair cannot create parallel relationships.

| Field | Type | Required | Description |
| :--- | :--- | :--- | :--- |
| `fromUid` | `string` | Yes | User who sent the current request |
| `toUid` | `string` | Yes | User who can accept or decline it |
| `memberUids` | `array<string>` | Yes | The two UIDs allowed to read this relationship |
| `fromDisplayName`, `toDisplayName` | `string` | Yes | Names shown in request and friend lists |
| `fromPhotoUrl`, `toPhotoUrl` | `string \| null` | No | Optional profile photos |
| `status` | `string` | Yes | `pending`, `accepted`, or `declined` |
| `createdAt`, `updatedAt` | `timestamp` | Yes | Request and latest state-change times |
| `respondedAt` | `timestamp` | No | Set when the recipient accepts or declines |

On acceptance, the same transaction writes a small reciprocal friend link under each user's `friends` subcollection. Those links are checked by Firestore rules before a group creator can add that friend. Removing a friendship does not remove existing group memberships; existing group members retain access to that group's shared records.

### 3.2.3 `users/{uid}/notifications/{notificationId}`
When a group expense is synced, the app writes an in-app notification for each linked HisabMate account included as a participant. Manually entered group members remain name-only and do not receive account notifications. Notifications are stored in the account inbox and appear in the app's notification screen and unread badge; this client-only implementation does not send push alerts while the app is closed.

| Field | Type | Required | Description |
| :--- | :--- | :--- | :--- |
| `notificationId` | `string` | Yes | Stable ID based on the group expense |
| `type` | `string` | Yes | `shared_expense` |
| `title`, `body` | `string` | Yes | Notification text shown in the inbox |
| `groupId`, `expenseId` | `string` | Yes | References to the originating shared group expense |
| `groupName`, `expenseTitle` | `string` | Yes | Display labels |
| `amount` | `number` | Yes | Full expense amount |
| `share` | `number \| null` | No | This recipient's participant share |
| `currency` | `string` | Yes | Group expense currency |
| `senderUid`, `senderName` | `string` | Yes | Group member who recorded the expense |
| `recipientUid` | `string` | Yes | Account that receives the notification |
| `isRead` | `bool` | Yes | Inbox read state |
| `createdAt` | `timestamp` | Yes | Server timestamp |

---

### 3.3 `groups/{groupId}`
Represents a shared expense group (roommates, trip, hostel, family).

| Field | Type | Required | Description | Source in App |
| :--- | :--- | :--- | :--- | :--- |
| `groupId` | `string` | Yes | Document ID | Auto-generated |
| `name` | `string` | Yes | Group title (e.g., `"Hostel Flat"`, `"Murree Trip"`) | `SharedExpensesScreen` |
| `description` | `string \| null` | No | Optional group description | — |
| `currency` | `string` | Yes | Default `"PKR"` | `AddExpenseScreen` |
| `createdByUid` | `string` | Yes | Creator's `uid` | Auth |
| `memberUids` | `array<string>` | Yes | Only authenticated app members; used for Firestore rules and live group queries |
| `memberCount` | `number` | Yes | Number of members in `members` subcollection | `SharedExpensesScreen` |
| `totalExpensesAmount` | `number` | Yes | Cumulative group spend | Group header |
| `expensesCount` | `number` | Yes | Total count of expenses (`"X Expenses"`) | `SharedExpensesScreen` |
| `createdAt` | `timestamp` | Yes | Creation time | — |
| `updatedAt` | `timestamp` | Yes | Last expense/settlement update | — |

#### 3.3.1 `groups/{groupId}/members/{memberId}`
Replaces the in-memory `List<String> members` in `SharedExpensesScreen`.

| Field | Type | Required | Description | Source in App |
| :--- | :--- | :--- | :--- | :--- |
| `memberId` | `string` | Yes | Document ID; registered members use their UID, manual members use an auto ID |
| `name` | `string` | Yes | Member display name | `SharedExpensesScreen` |
| `nameLower` | `string` | Yes | Lowercase name to prevent duplicates | `SharedExpensesScreen.addMember()` |
| `linkedUid` | `string \| null` | No | App UID for a registered, accepted friend; omitted for offline/manual participants |
| `contactId` | `string \| null` | No | Link to owner's `contacts/{contactId}` | Contacts |
| `totalPaid` | `number` | Yes | Total amount paid by this member in the group | Balance calculation |
| `totalOwedShare` | `number` | Yes | Total share assigned across group expenses | Balance calculation |
| `netBalance` | `number` | Yes | `totalPaid - totalOwedShare + settlementsNet` | `OnboardingScreen` ("who owes who") |
| `addedAt` | `timestamp` | Yes | When added to group | — |

#### 3.3.2 `groups/{groupId}/expenses/{expenseId}`
Replaces the in-memory `List<Map<String, dynamic>> expenses` from `SharedExpensesScreen` & `AddExpenseScreen`.

| Field | Type | Required | Description | Source in App |
| :--- | :--- | :--- | :--- | :--- |
| `expenseId` | `string` | Yes | Document ID | Auto-generated |
| `title` | `string` | Yes | Expense title (e.g., `"Dinner"`, `"Shopping, Rent"`) | `AddExpenseScreen.titleController` |
| `amount` | `number` | Yes | Total expense amount in `currency` | `AddExpenseScreen.amountController` |
| `currency` | `string` | Yes | Default `"PKR"` | `AddExpenseScreen` |
| `category` | `string` | Yes | `"food"` \| `"rent"` \| `"shopping"` \| `"transport"` \| `"utilities"` \| `"shared"` \| `"other"` | `HomeScreen` subtitles & insights |
| `payerMemberId` | `string` | Yes | Reference to `members/{memberId}` who paid | `AddExpenseScreen.selectedPayer` |
| `payerName` | `string` | Yes | Denormalized payer name for fast rendering | `SharedExpensesScreen` (`Paid by: ...`) |
| `splitType` | `string` | Yes | `"equal"` \| `"exact"` \| `"percentage"` | `AddExpenseScreen` |
| `participants` | `array<map>` | Yes | List of `{ memberId: string, name: string, share: number, percentage: number \| null, isSettled: bool }` | `AddExpenseScreen` (`participants`) |
| `participantMemberIds` | `array<string>` | Yes | Flat list of `memberId`s for querying | Filtering |
| `date` | `timestamp` | Yes | Expense date | `AddExpenseScreen` (`date`) |
| `notes` | `string \| null` | No | Optional notes | — |
| `receiptImageUrl` | `string \| null` | No | Optional Firebase Storage receipt URL | `HomeScreen` receipt icon |
| `status` | `string` | Yes | `"pending"` \| `"partial"` \| `"settled"` | `HomeScreen` status badges |
| `createdByUid` | `string` | Yes | UID of user who logged the expense | Auth |
| `createdAt` | `timestamp` | Yes | Server timestamp | — |
| `updatedAt` | `timestamp` | Yes | Last edit timestamp | — |

#### 3.3.3 `groups/{groupId}/settlements/{settlementId}`
Records repayments made inside a group to settle shared expense balances.

| Field | Type | Required | Description |
| :--- | :--- | :--- | :--- |
| `settlementId` | `string` | Yes | Document ID |
| `fromMemberId` | `string` | Yes | Debtor `memberId` who paid |
| `fromName` | `string` | Yes | Debtor display name |
| `toMemberId` | `string` | Yes | Creditor `memberId` who received |
| `toName` | `string` | Yes | Creditor display name |
| `amount` | `number` | Yes | Settled amount |
| `currency` | `string` | Yes | Currency used by the expense group |
| `paymentMethod` | `string` | No | `"cash"` \| `"bank_transfer"` \| `"easypaisa"` \| `"jazzcash"` \| `"other"` |
| `note` | `string \| null` | No | Optional note |
| `settledAt` | `timestamp` | Yes | When settlement occurred |
| `recordedByUid` | `string` | Yes | UID of user recording settlement |

---

### 3.4 `users/{uid}/debts/{debtId}`
Powers `DebtTrackingScreen` and `OnboardingScreen` slide 2 (*"Manage Debts & Repayments — full or partial repayments... remaining balances... what's paid and what's pending"*).

| Field | Type | Required | Description | Source in App |
| :--- | :--- | :--- | :--- | :--- |
| `debtId` | `string` | Yes | Document ID | Auto-generated |
| `direction` | `string` | Yes | `"lent"` (To Receive) \| `"borrowed"` (To Pay) | `HomeScreen` summary cards |
| `contactId` | `string \| null` | No | Link to `users/{uid}/contacts/{contactId}` | Contacts |
| `personName` | `string` | Yes | Counterparty name (e.g., `"Ali Ibrahim"`) | `HomeScreen`, `DebtTrackingScreen` |
| `personContact` | `string \| null` | No | Optional phone/email | Reminders |
| `title` | `string` | Yes | Reason/label (e.g., `"Shopping, Borrow"`) | `HomeScreen` subtitle |
| `totalAmount` | `number` | Yes | Original debt amount | `OnboardingScreen` |
| `paidAmount` | `number` | Yes | Sum of all repayments (`0` initially) | `OnboardingScreen` |
| `remainingAmount` | `number` | Yes | `totalAmount - paidAmount` | `OnboardingScreen` |
| `currency` | `string` | Yes | Default `"PKR"` | App-wide |
| `status` | `string` | Yes | `"pending"` \| `"partial"` \| `"paid"` \| `"overdue"` | `HomeScreen` badges |
| `issuedDate` | `timestamp` | Yes | Date money was lent/borrowed | — |
| `dueDate` | `timestamp \| null` | No | Expected repayment date | Reminders |
| `reminderEnabled` | `bool` | Yes | Whether reminder is scheduled | Notifications |
| `notes` | `string \| null` | No | Optional description | — |
| `createdAt` | `timestamp` | Yes | Creation time | — |
| `updatedAt` | `timestamp` | Yes | Last update time | — |
| `settledAt` | `timestamp \| null` | No | Set when `remainingAmount == 0` | — |

#### 3.4.1 `users/{uid}/debts/{debtId}/repayments/{repaymentId}`
Immutable log of every full or partial repayment against a debt.

| Field | Type | Required | Description |
| :--- | :--- | :--- | :--- |
| `repaymentId` | `string` | Yes | Document ID |
| `amount` | `number` | Yes | Installment / repayment amount (`> 0`) |
| `paymentMethod` | `string` | Yes | `"cash"` \| `"bank_transfer"` \| `"easypaisa"` \| `"jazzcash"` \| `"other"` |
| `note` | `string \| null` | No | Optional note (e.g., `"First installment"`) |
| `paidAt` | `timestamp` | Yes | Date & time of payment |
| `createdAt` | `timestamp` | Yes | Server timestamp |

> **Atomic Update Rule:** Recording a repayment should run inside a Firestore `runTransaction` that inserts the `repayments` document, increments `paidAmount`, recalculates `remainingAmount`, updates `status` (`"partial"` or `"paid"`), and updates `users/{uid}.summary`.

---

### 3.5 `users/{uid}/borrowed_items/{itemId}`
Powers `BorrowedItemsScreen` and `OnboardingScreen` slide 3 (*"Borrowed Items & Reminders — Track books, chargers, and tools lent or borrowed with expected return dates and helpful reminders"*).

| Field | Type | Required | Description | Source in App |
| :--- | :--- | :--- | :--- | :--- |
| `itemId` | `string` | Yes | Document ID | Auto-generated |
| `itemName` | `string` | Yes | Item name (e.g., `"iPhone Charger"`, `"DSA Book"`, `"Drill"`) | `OnboardingScreen` |
| `category` | `string` | Yes | `"books"` \| `"chargers_electronics"` \| `"tools"` \| `"money_card"` \| `"other"` | `OnboardingScreen` |
| `direction` | `string` | Yes | `"lent"` (you gave it) \| `"borrowed"` (you took it) | `OnboardingScreen` |
| `contactId` | `string \| null` | No | Link to `contacts/{contactId}` | Contacts |
| `personName` | `string` | Yes | Name of person holding/lending the item | `BorrowedItemsScreen` |
| `personContact` | `string \| null` | No | Optional phone/email for reminder | Reminders |
| `quantity` | `number` | Yes | Default `1` | Item count |
| `conditionNotes` | `string \| null` | No | Condition or extra details | — |
| `photoUrl` | `string \| null` | No | Optional item image URL | Storage |
| `borrowedDate` | `timestamp` | Yes | Date lent or borrowed | — |
| `expectedReturnDate` | `timestamp \| null` | No | Due date for return | `OnboardingScreen` |
| `returnedDate` | `timestamp \| null` | No | Actual return timestamp (`null` until returned) | — |
| `status` | `string` | Yes | `"active"` \| `"overdue"` \| `"returned"` | `BorrowedItemsScreen` |
| `reminderEnabled` | `bool` | Yes | Whether return reminder is active | `OnboardingScreen` |
| `reminderAt` | `timestamp \| null` | No | Scheduled reminder timestamp | Local/Push notification |
| `createdAt` | `timestamp` | Yes | Creation timestamp | — |
| `updatedAt` | `timestamp` | Yes | Last update timestamp | — |

---

### 3.6 `users/{uid}/activities/{activityId}`
Denormalized feed powering `HomeScreen`'s **Recent Activity** list (`activityCard` showing `name`, `subtitle`, `amount`, `status`, and badge color).

| Field | Type | Required | Description | Source in App |
| :--- | :--- | :--- | :--- | :--- |
| `activityId` | `string` | Yes | Document ID | Auto-generated |
| `type` | `string` | Yes | `"shared_expense"` \| `"debt"` \| `"repayment"` \| `"settlement"` \| `"borrowed_item"` | App-wide |
| `title` | `string` | Yes | Person or group name (e.g., `"Okasha"`, `"Ali Ibrahim"`, `"Talha"`) | `HomeScreen.activityCard` |
| `subtitle` | `string` | Yes | Context label (e.g., `"Shopping, Rent"`, `"Shared Expense"`) | `HomeScreen.activityCard` |
| `amount` | `number \| null` | No | Amount in `PKR` (`null` for physical borrowed items) | `HomeScreen.activityCard` |
| `currency` | `string` | Yes | Default `"PKR"` | `HomeScreen` |
| `status` | `string` | Yes | `"Paid"` \| `"Pending"` \| `"Partial"` \| `"Settled"` \| `"Overdue"` \| `"Active"` \| `"Returned"` | `HomeScreen.activityCard` |
| `referencePath` | `string` | Yes | Firestore path to source doc (e.g., `users/{uid}/debts/{debtId}` or `groups/{groupId}/expenses/{expenseId}`) | Deep-link on tap |
| `createdAt` | `timestamp` | Yes | Sort descending (`orderBy('createdAt', descending: true)`) | `HomeScreen` |

---

### 3.7 `users/{uid}/notifications/{notificationId}`
Powers the **Notifications** icon in `HomeScreen` header and bottom navigation bar.

| Field | Type | Required | Description |
| :--- | :--- | :--- | :--- |
| `notificationId` | `string` | Yes | Document ID |
| `type` | `string` | Yes | `"debt_due"` \| `"item_return_due"` \| `"repayment_logged"` \| `"expense_added"` |
| `title` | `string` | Yes | Short notification heading |
| `body` | `string` | Yes | Descriptive message (e.g., `"Charger due back from Talha today"`) |
| `relatedType` | `string` | Yes | `"debt"` \| `"borrowed_item"` \| `"expense"` \| `"group"` |
| `relatedId` | `string` | Yes | ID of the target document |
| `isRead` | `bool` | Yes | Default `false` |
| `scheduledFor` | `timestamp \| null` | No | Reminder trigger time |
| `createdAt` | `timestamp` | Yes | Creation timestamp |

---

## 4. Required Firestore Composite Indexes

Create these indexes in `firestore.indexes.json` (or via Firebase Console link when queried):

1. **`users/{uid}/debts`**
   - `status` (`ASC`) + `dueDate` (`ASC`) — filter active/pending debts sorted by upcoming due date.
   - `direction` (`ASC`) + `createdAt` (`DESC`) — split **To Receive** (`lent`) vs **To Pay** (`borrowed`) tabs.
2. **`users/{uid}/borrowed_items`**
   - `status` (`ASC`) + `expectedReturnDate` (`ASC`) — list active/overdue items sorted by earliest return date.
   - `direction` (`ASC`) + `createdAt` (`DESC`) — filter **Lent** vs **Borrowed** items.
3. **`users/{uid}/notifications`**
   - `isRead` (`ASC`) + `createdAt` (`DESC`) — unread badge count and recent alerts.
4. **`groups`**
   - `memberUids` (`ARRAY_CONTAINS`) + `updatedAt` (`DESC`) — list user's groups sorted by most recent activity.

---

## 5. Firestore Security Rules

The deployable rules live in [`firestore.rules`](firestore.rules). They enforce:

- Personal user documents and personal subcollections are accessible only to
  their owner.
- Signed-in users can search a limited directory containing display names and
  optional photos only; email and personal financial records are not indexed.
- Friend requests can be created by the sender and accepted or declined only
  by the recipient. Friend links are written only after an accepted request.
- Friend status alone never grants access to debts, account summaries, or
  private expenses.
- Only a group creator can add an accepted friend as a registered group member.
  Group expenses and settlements are readable only by current group members.
- A group membership change and its member document must be committed together;
  group expense totals are updated only with a newly created expense.

Deploy rules and indexes together after reviewing the project target:

```powershell
firebase deploy --only firestore
```

---

## 6. Equivalent JSON Structure (If Using Firebase Realtime Database)

If you use the RTDB URL already present in `lib/firebase_options.dart` (`https://hisaabmateapp-default-rtdb.firebaseio.com`), keep data flattened under `users/$uid` and `groups/$groupId` like this:

```json
{
  "users": {
    "<uid>": {
      "profile": {
        "displayName": "Ahmad",
        "email": "ahmad@hisabmate.com",
        "defaultCurrency": "PKR",
        "createdAt": 1795800000000
      },
      "summary": {
        "toReceive": 25000,
        "toPay": 18500,
        "netBalance": 6500
      },
      "contacts": {
        "<contactId>": { "name": "Okasha", "phone": "", "netBalance": 25000 }
      },
      "debts": {
        "<debtId>": {
          "direction": "lent",
          "personName": "Ali Ibrahim",
          "title": "Shopping, Borrow",
          "totalAmount": 9500,
          "paidAmount": 2500,
          "remainingAmount": 7000,
          "status": "partial",
          "dueDate": 1796400000000,
          "repayments": {
            "<repaymentId>": {
              "amount": 2500,
              "paymentMethod": "cash",
              "paidAt": 1795900000000
            }
          }
        }
      },
      "borrowedItems": {
        "<itemId>": {
          "itemName": "Type-C Charger",
          "category": "chargers_electronics",
          "direction": "lent",
          "personName": "Talha",
          "quantity": 1,
          "expectedReturnDate": 1796100000000,
          "status": "active",
          "reminderEnabled": true
        }
      },
      "activities": {
        "<activityId>": {
          "type": "debt",
          "title": "Ali Ibrahim",
          "subtitle": "Shopping, Borrow",
          "amount": 9500,
          "status": "Partial",
          "createdAt": 1795900000000
        }
      },
      "notifications": {
        "<notificationId>": {
          "type": "item_return_due",
          "title": "Return Reminder",
          "body": "Type-C Charger due back from Talha",
          "isRead": false,
          "createdAt": 1795900000000
        }
      }
    }
  },
  "groups": {
    "<groupId>": {
      "meta": {
        "name": "Hostel Flat",
        "currency": "PKR",
        "createdByUid": "<uid>"
      },
      "memberUids": { "<uid>": true },
      "members": {
        "<memberId>": { "name": "Okasha", "totalPaid": 25000, "totalOwedShare": 12500, "netBalance": 12500 }
      },
      "expenses": {
        "<expenseId>": {
          "title": "Shopping, Rent",
          "amount": 25000,
          "payerMemberId": "<memberId>",
          "payerName": "Okasha",
          "splitType": "equal",
          "participants": {
            "<memberId>": { "name": "Okasha", "share": 12500, "isSettled": true },
            "<memberId2>": { "name": "Ahmad", "share": 12500, "isSettled": false }
          },
          "date": 1795800000000
        }
      },
      "settlements": {
        "<settlementId>": {
          "fromMemberId": "<memberId2>",
          "toMemberId": "<memberId>",
          "amount": 12500,
          "settledAt": 1795900000000
        }
      }
    }
  }
}
```

