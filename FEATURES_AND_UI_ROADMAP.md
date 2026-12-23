# HisabMate — UI Enhancement & Stand-Out Features Roadmap

This guide tracks the implemented HisabMate core and the remaining opportunities to evolve it beyond MVP. Feature status should be checked against the application code.

---

## 1. Current Implementation Status

The current app already includes Firebase authentication, Firestore-backed groups and personal records, SQLite-backed pending writes, debt repayment tracking, borrowed-item tracking, friend connections, and a live dashboard. The following MVP upgrades are now implemented:

- **Main navigation:** `MainShellScreen` keeps Home, Groups, Debts, Items, Friends, and Profile in a persistent tab shell.
- **Expense details and splitting:** expenses can be categorized and dated, and split equally, by exact amounts, or by percentages with total validation.
- **Group settlement tracking:** the group ledger derives member balances from expenses and prior settlements, suggests transfers, and records confirmed payments.
- **Manual expense participants and account notifications:** add a name-only group member while preparing an expense; linked HisabMate participants receive an in-app notification after the expense syncs.
- **Profile editing:** users can update their display name and phone number.
- **In-app reminders:** the home reminder action lists enabled debt due dates and item return dates that are overdue or due within seven days.

Still recommended for the next release: edit/delete shared expenses with safe aggregate updates, dark mode, multi-currency support with conversion, actual scheduled/push reminders, account deletion, richer sync status and retry controls, and expanded Firebase Emulator/widget coverage. Analytics, PDF export, and receipt OCR remain optional follow-on features.

---

## 2. UI & Design Enhancements

### 2.1 Unified Brand Design System & Dark Mode
- **Easy Terms:** Right now, different screens use slightly different shades of green (`#079F78`, `#10B981`, `#005A0A`). We will give the entire app one clean, consistent color palette, modern typography, smooth rounded cards, and an optional **Dark Mode** switch so it looks great day or night.
- **Technical Terms:** Centralize design tokens in a `lib/theme/app_theme.dart` file using Material 3 `ThemeData` (`ColorScheme.fromSeed`, custom `TextTheme`, `CardThemeData`, and `InputDecorationTheme`). Persist the user's `ThemeMode` (`light` / `dark` / `system`) using `shared_preferences` or a `ValueNotifier` / `Provider`.

### 2.2 Dynamic, Interactive Home Dashboard (`home_screen.dart`)
- **Easy Terms:** Instead of showing `"Hello, Ahmad"` and fake numbers, the home screen will greet the actual logged-in user by name, show real live totals for **To Receive**, **To Pay**, and **Net Balance**, remove leftover label text like `"Green"`/`"Red"` on cards, and provide one-tap quick buttons (Add Expense, Record Debt, Lend Item, Settle Up).
- **Technical Terms:** Read `FirebaseAuth.instance.currentUser?.displayName` for the greeting, extract reusable widgets into `lib/widgets/summary_card.dart` and `lib/widgets/activity_card.dart`, and drive the dashboard from aggregated Firestore streams so totals recalculate reactively whenever an expense or repayment changes.

### 2.3 Working Bottom Navigation & Dedicated Screens
- **Easy Terms:** All four icons in the bottom bar (**Home**, **Debts**, **Items**, **Profile**) and the top header icons (**Receipts**, **Notifications**) will actually open their respective screens smoothly instead of doing nothing.
- **Technical Terms:** Convert `HomeScreen` (or wrap it in a `MainShellScreen`) into a `StatefulWidget` managing an `IndexedStack` or animated tab switcher across `HomeTab`, `DebtTrackingScreen`, `BorrowedItemsScreen`, and a new `ProfileSettingsScreen` (with sign-out, currency preference, and theme toggle).

### 2.4 Distinct Onboarding Visuals & Micro-Interactions
- **Easy Terms:** Each of the 3 onboarding slides will have its own matching illustration/icon and color accent instead of repeating the same wallet icon. Across the app, adding pull-to-refresh, smooth loading skeletons, and swipe-to-settle/delete will make the app feel snappy and modern.
- **Technical Terms:** Customize `OnboardingItem` in `lib/screens/onboarding_screen.dart` with per-slide `IconData` / `Color` (or Lottie animations via `lottie`), use `RefreshIndicator`, `Dismissible` list items with undo `SnackBar` actions, and clean empty-state widgets.

---

## 3. Stand-Out Features to Implement

### Feature 1: Real-Time Cloud Sync with Cloud Firestore
- **Easy Terms:** Everything you add—expenses, friends, debts, and borrowed items—is saved safely in the cloud. Even if you close the app or switch phones, your records stay intact and update instantly.
- **Technical Terms:** Add `cloud_firestore` to `pubspec.yaml`. Create typed Dart models (`ExpenseModel`, `DebtModel`, `BorrowedItemModel`, `MemberModel`) with `toMap()` / `fromFirestore()` methods under `lib/models/`, backed by a repository layer (`lib/services/firestore_service.dart`) using `StreamBuilder` and `FirebaseAuth.instance.currentUser!.uid` scoping plus Firestore Security Rules.

### Feature 2: Debt & Partial Repayment Tracker (`debt_tracking_screen.dart`)
- **Easy Terms:** When you lend or borrow money, people often pay it back in parts (e.g., PKR 3,000 today, PKR 2,000 next week). You can log every partial payment, see a progress bar of how much is paid vs. remaining, and tap **Settle Up** when it reaches zero.
- **Technical Terms:** Store each debt document with `totalAmount`, `paidAmount`, `direction` (`lent` | `borrowed`), `dueDate`, and a `repayments` history array/subcollection. Use Firestore transactions (`runTransaction`) when recording a repayment to atomically increment `paidAmount` and flip `status` to `settled` when `paidAmount >= totalAmount`.

### Feature 3: Smart "Who Owes Whom" Debt Simplification — Implemented
- **Easy Terms:** In a group trip or hostel flat, people constantly pay for each other. HisabMate calculates net balances and suggests a reduced set of transfers so everyone can settle fairly.
- **Technical Terms:** Implement a greedy net-balance settlement algorithm in `lib/services/debt_simplifier.dart`: compute each member's net balance (`totalPaid - totalShare`), separate creditors (`> 0`) and debtors (`< 0`), and match largest creditor with largest debtor in $O(N \log N)$ time to produce a clean `List<SettlementSuggestion>`.

### Feature 4: Flexible Expense Splitting (`add_expense_screen.dart`) — Implemented
- **Easy Terms:** Not every bill is split 50/50. Choose whether to split **Equally**, by **Exact PKR Amounts**, or by **Percentages** (e.g., 60% / 40%), and add **Categories** (Food, Rent, Shopping, Transport, Utilities) and dates.
- **Technical Terms:** Introduce a `SplitType` enum (`equal`, `exact`, `percentage`) and `ExpenseCategory` enum with icons/colors in `AddExpenseScreen`. Maintain per-participant `TextEditingController`s with live validation ensuring exact splits sum to `totalAmount` (within `0.01` tolerance) and percentage splits sum to `100%`.

### Feature 5: Borrowed & Lent Items Manager with Reminders (`borrowed_items_screen.dart`)
- **Easy Terms:** Never forget who has your charger, book, bike key, or camera. Log physical items you lent or borrowed, set a return date, see **"Overdue"** badges in red if a date passes, and get a reminder notification.
- **Technical Terms:** Build `BorrowedItemsScreen` with filter tabs (`All`, `Lent Out`, `Borrowed`, `Returned`), `DateTime` due-date comparisons for overdue badges, and optional scheduled local notifications using `flutter_local_notifications` + `timezone`.

### Feature 6: Spending Insights & Visual Charts
- **Easy Terms:** See at a glance where your money goes each month with colorful pie charts (e.g., 45% Food, 30% Rent) and monthly spending bars, plus who you share expenses with most.
- **Technical Terms:** Add `fl_chart` to render interactive `PieChart` (category breakdown) and `BarChart` (monthly cashflow: received vs. paid) widgets in an `InsightsScreen`, computed from cached/streamed Firestore expense and debt records.

### Feature 7: One-Tap WhatsApp / Shareable Receipt Summary & PDF Export
- **Easy Terms:** Need to remind a friend gently? Tap **Share** to send a neatly formatted WhatsApp/SMS summary (`"Hi Ali, your share for Hostel Dinner is PKR 1,250"`), or export a clean PDF report of a trip or monthly ledger.
- **Technical Terms:** Use `share_plus` (or `url_launcher` with `https://wa.me/...`) to format itemized text summaries, and `pdf` + `printing` packages to generate downloadable, printable A4/receipt-style PDF statements.

### Feature 8: Smart Receipt Scanner (Offline On-Device OCR) *(Stand-Out Feature)*
- **Easy Terms:** Take a photo of a grocery or restaurant bill and let HisabMate automatically read the total amount and title for you—saving manual typing.
- **Technical Terms:** Integrate `image_picker` with `google_mlkit_text_recognition` to run free, offline on-device OCR on receipt images, parse candidate currency amounts via regex (`(?:PKR|Rs\.?|Total)\s*([\d,]+(?:\.\d{2})?)`), and pre-fill `AddExpenseScreen` fields.

### Feature 9: Offline-First Reliability & Biometric App Lock
- **Easy Terms:** Even when you have no internet connection, you can still view your balances and add expenses—everything syncs automatically once you're back online. You can also lock the app with your fingerprint or Face ID for privacy.
- **Technical Terms:** Enable Cloud Firestore offline persistence (`FirebaseFirestore.instance.settings = const Settings(persistenceEnabled: true)`), and integrate `local_auth` in `SplashScreen` / app lifecycle observer (`WidgetsBindingObserver`) when the user enables biometric lock in Profile settings.

---

## 4. Recommended Step-by-Step Build Plan

| Phase | Focus | What Gets Delivered |
| :--- | :--- | :--- |
| **Phase 1: UI Polish & App Shell** | Look, feel & navigation | Unified `AppTheme`, light/dark mode, working bottom navigation (`IndexedStack`), `summary_card.dart` & `activity_card.dart`, dynamic user greeting, improved `OnboardingScreen`, remove empty `lib/firebase_core.dart`. |
| **Phase 2: Core Cloud Features** | Real data & core screens | `cloud_firestore` integration, `DebtTrackingScreen` (with partial repayments), `BorrowedItemsScreen` (with overdue tags), flexible splits & categories in `AddExpenseScreen`, and smart debt simplification. |
| **Phase 3: Stand-Out Extras** | Analytics & wow factor | `fl_chart` spending insights, WhatsApp/PDF ledger export, local return reminders, biometric lock, and optional ML Kit receipt OCR. |

---

## 5. Quick Package Checklist (For Later Implementation)

When you're ready to build these phases, these are the main packages that power them:
- `cloud_firestore` — Real-time database & offline sync
- `intl` — Clean currency (`PKR 25,000`) and date formatting
- `fl_chart` — Pie and bar charts for analytics
- `share_plus` — Share expense/debt summaries via WhatsApp & other apps
- `pdf` & `printing` — Generate shareable PDF statements
- `flutter_local_notifications` — Return-date reminders for debts and borrowed items
- `local_auth` — Fingerprint / Face ID app lock
- `image_picker` & `google_mlkit_text_recognition` — Receipt scanning (OCR)
