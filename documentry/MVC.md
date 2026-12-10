# HisabMate MVC Guide

This guide explains how MVC applies to this Flutter app, what was organized, and
how to run the project and its checks.

## Is HisabMate MVC?

**It was partly MVC, not strictly MVC.** The app already had authentication
models and a controller, and UI screens were grouped separately. However, the
debt, borrowed-item, and dashboard screens accessed Firestore directly, while
shared-expense rules and state were kept in the screen.

The app now follows an **MVC-inspired Flutter structure with GetX**:

1. A **View** displays UI and collects user input.
2. A **Controller** coordinates an action and exposes data to the view.
3. A **Model/data layer** handles authentication, Firestore operations, and
   business rules that must be persisted atomically.

MVC is a way to separate responsibilities, not a Flutter package or a required
set of framework classes. The Flutter screens remain widgets; GetX is used for
controller registration and lookup.

## MVC responsibilities in this project

| MVC part | Project location | Responsibility |
| --- | --- | --- |
| Model / data layer | `lib/models/` | Firebase authentication and Google sign-in operations. |
| Model / data layer | `lib/database/firestore_database.dart` | Firestore reads/writes and debt/item transaction rules. |
| Model / data layer | `lib/database/local_database.dart` | SQLite database creation and local table operations. |
| Controller | `lib/controllers/` | Receives screen actions, calls model/data services, and returns streams/results. |
| View | `lib/screens/` | Flutter pages, forms, dialogs, display, and navigation. |
| Shared UI | `lib/widgets/` | Reusable visual components. |

`FirestoreDatabase` is a data service/repository rather than a traditional
object-only model. It is grouped under the model/data responsibility because it
owns persistence and domain transactions. Keeping that responsibility away from
screens is the important MVC boundary here.

## What was aligned

- Added `DebtController` so the debt UI asks its controller to add debts, record
  repayments, delete debts, and subscribe to debt/repayment streams.
- Added `BorrowedItemsController` for adding, returning, deleting, and watching
  borrowed items.
- Added `DashboardController` for the dashboard's user-profile stream.
- Added `SharedExpensesController` to own the shared-expense member and expense
  collections, duplicate-member check, and equal-share calculation. The
  `AddExpenseScreen` passes completed expense data back to its parent, which
  asks the controller to add it.
- Registered the shared Firestore data service and the feature controllers in
  the app's initial GetX binding in `lib/main.dart`.
- Moved the Firestore service to `lib/database/firestore_database.dart` and
  named it `FirestoreDatabase` to distinguish it from the SQLite `Database`
  type.

## How a request flows

### Persisted debt example

```text
DebtTrackingScreen (View)
  -> DebtController.addDebt(...)
    -> FirestoreDatabase.addDebt(...)
      -> Firestore transaction writes debt, profile totals, and activity
```

The view still owns presentation concerns such as opening a form, showing
validation messages, and rendering a stream. The database service owns
Firestore-specific writes and transactional integrity. The controller provides
the boundary and is the place to add feature-level orchestration.

### Authentication example

```text
LoginScreen (View)
  -> AuthController.login(...)
    -> AuthModel.login(...)
    -> FirestoreDatabase.saveUserProfile(...)
```

### Shared-expense prototype

```text
SharedExpensesScreen (View)
  -> SharedExpensesController.addMember/addExpense(...)
```

Shared-expense data is currently held in memory. It is lost when the page/app is
closed and is **not yet saved to Firestore or SQLite**. The Firestore service
already has group-related operations, but this prototype screen is not wired to
those operations. Connecting it to groups and adding persistent group/member/
expense models is a separate feature, not something this MVC cleanup silently
changes.

## Adding a feature using this structure

1. **Define the data.** Decide the fields, validation, and persistence format.
   Put reusable domain data/conversion rules in `lib/models/`.
2. **Add data access.** Put Firestore or SQLite operations in the relevant
   database service. Keep multi-document invariants inside a Firestore
   transaction.
3. **Add controller actions.** Add methods in `lib/controllers/` that accept
   screen inputs, call the data/model layer, and expose streams or results.
   Keep controllers independent of widget `BuildContext`.
4. **Build the view.** Add or update a screen under `lib/screens/`. It should
   display state, collect input, call controller methods, and show navigation
   or feedback. Do not construct Firestore collection paths in a screen.
5. **Register dependencies.** Register app-wide services/controllers in
   `HisabMateApp`'s `initialBinding` (`lib/main.dart`). For short-lived feature
   dependencies, prefer a route binding or explicit constructor dependency.
6. **Test and analyze.** Test the controller's validation/data decisions, then
   run the Flutter checks below.

### Example controller shape

```dart
class FeatureController extends GetxController {
  FeatureController({FirestoreDatabase? database})
      : _database = database ?? FirestoreDatabase();

  final FirestoreDatabase _database;

  Future<void> save(Map<String, dynamic> data) {
    return _database.saveFeature(data);
  }
}
```

Prefer typed model objects over `Map<String, dynamic>` when a feature's data
shape becomes stable or is used from several places.

## Project commands

Run these commands from the repository root in PowerShell, Command Prompt, or a
terminal where Flutter is on `PATH`.

### Get dependencies

```powershell
flutter pub get
```

Run this after checking out the project or changing `pubspec.yaml`.

### Run the app

```powershell
flutter run
```

To choose an available emulator/device:

```powershell
flutter devices
flutter run -d <device-id>
```

Firebase must be configured for the chosen platform. See
`DATABASE_BACKEND_GUIDE.md` for backend setup details.

### Format Dart code

Format all Dart source and tests:

```powershell
dart format lib test
```

Or format only the files you changed:

```powershell
dart format lib/controllers test
```

### Run static analysis

```powershell
flutter analyze
```

Fix errors and relevant warnings before merging.

### Run tests

```powershell
flutter test
```

Run one test file while working on a specific behavior:

```powershell
flutter test test/shared_expenses_controller_test.dart
```

### Useful Git checks

```powershell
git status --short
git diff --check
git diff
```

`git diff --check` catches whitespace errors; review the diff before committing.

## A simple MVC checklist

- Does the screen only handle UI, input collection, and presentation?
- Does a controller coordinate the screen action without depending on
  `BuildContext`?
- Are Firebase/SQLite calls kept in the data/model layer rather than screens?
- Are domain rules and transaction invariants enforced outside the view?
- Are persistent records represented consistently, preferably with typed models?
- Is the feature's persistence behavior clear to the user?

The app is now more consistently separated, but the MVC pattern should be
maintained as new screens and data flows are added.
