# HisabMate

HisabMate is a Flutter expense and debt manager. The app uses Firebase
Authentication and GetX with a simple MVC-style structure.

## Project structure

```text
lib/
  controllers/  App actions and screen state, including authentication
  models/      Firebase Authentication and Google sign-in operations
  screens/     App screens and user interface
  widgets/     Reusable interface components
  database/    Local database setup
```

`main.dart` initializes Firebase, registers the authentication controller, and
sets up the named routes used by the authentication screens.

## Authentication

- Registration creates a Firebase account, saves the user's profile, sends a
  verification email, then signs out until the user verifies their address.
- Email/password login refreshes the Firebase user and only opens the dashboard
  after the email is verified. An unverified user is sent another verification
  email.
- Forgot password sends Firebase's password reset email.
- Logout signs out from Firebase and returns to the onboarding screen. Firebase
  handles persisting and clearing its local authentication session.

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
