# HisabMate

HisabMate is a Flutter expense and debt manager. The app uses Firebase
Authentication, Firestore, and GetX in an MVC-inspired structure. Read
[`documentry/MVC.md`](documentry/MVC.md) for the architecture overview, current
feature boundaries, and development commands.

## Project structure

```text
lib/
  controllers/  Screen actions, state, and coordination
  models/       Authentication model/service operations
  screens/      User interface (views)
  widgets/      Reusable interface components
  database/     Firestore data service and local SQLite setup
```

`main.dart` initializes Firebase, registers the shared controllers and
Firestore data service, and sets up the named routes used by the authentication
screens.

## Authentication

- Registration creates a Firebase account, saves the user's profile, sends a
  verification email, then signs out until the user verifies their address.
- Email/password login refreshes the Firebase user and only opens the dashboard
  after the email is verified. An unverified user is sent another verification
  email.
- Forgot password sends Firebase's password reset email.
- Logout signs out from Firebase and returns to the onboarding screen. Firebase
  handles persisting and clearing its local authentication session.

Debt records and shared-group expenses are first written to the SQLite
`pending_writes` outbox. The app applies them to Firestore in transactions,
retries when connectivity returns, and keeps queued records visible in the live
lists until they sync. Queue entries are scoped to the signed-in Firebase UID.

Before testing, enable **Email/Password** in Firebase Console under
**Authentication → Sign-in method**. Configure the project's email templates
and make sure Firestore rules allow authenticated users to save their own
profile documents.

## Run and test

```sh
flutter pub get
flutter run
flutter test
```
