<div align="center">

<!-- Animated Header Banner -->
<!-- <img src="https://capsule-render.vercel.app/api?type=waving&color=0:0F2027,50:203A43,100:2C5364&height=210&section=header&text=HisabMate&fontSize=72&fontColor=FFFFFF&fontAlignY=38&animation=fadeIn&desc=Smart%20Expense,%20Debt%20%26%20Borrowed-Items%20Manager%20Built%20with%20Flutter&descAlignY=62&descSize=18" width="100%" alt="HisabMate Banner" /> -->

<!-- Animated Typing Subtitle -->
<a href="https://github.com/Ali-king-cloud/HisabMateApp">
<img src="https://readme-typing-svg.demolab.com?font=Fira+Code&weight=600&size=21&duration=3000&pause=1000&color=2C5364&center=true&vCenter=true&width=700&lines=Offline-First+Expense+%26+Debt+Tracking;Split+Shared+Group+Expenses+Effortlessly;Real-Time+Cloud+Firestore+Sync+with+SQLite+Outbox;Email+Verification+%2B+Google+Sign-In+Security;Built+with+Flutter,+GetX+%26+Firebase" alt="Typing SVG" />
</a>

<br />

<!-- Tech & Repo Badges -->
<p>
<img src="https://img.shields.io/badge/Flutter-02569B?style=for-the-badge&logo=flutter&logoColor=white" alt="Flutter" />
<img src="https://img.shields.io/badge/Dart-%5E3.13.5-0175C2?style=for-the-badge&logo=dart&logoColor=white" alt="Dart" />
<img src="https://img.shields.io/badge/Firebase-FFCA28?style=for-the-badge&logo=firebase&logoColor=black" alt="Firebase" />
<img src="https://img.shields.io/badge/GetX-%5E4.7.2-8A2BE2?style=for-the-badge&logo=flutter&logoColor=white" alt="GetX" />
<img src="https://img.shields.io/badge/SQLite-003B57?style=for-the-badge&logo=sqlite&logoColor=white" alt="SQLite" />
</p>

<div align = "center">
<p>
<img src="https://img.shields.io/badge/version-1.0.0%2B1-brightgreen?style=flat-square" alt="Version" />
<img src="https://img.shields.io/badge/architecture-MVC%20%2B%20GetX-informational?style=flat-square" alt="Architecture" />
<img src="https://img.shields.io/badge/sync-Offline--First%20Outbox-teal?style=flat-square" alt="Offline-First Sync" />
<img src="https://img.shields.io/badge/platforms-Android%20%7C%20iOS%20%7C%20Web%20%7C%20Windows%20%7C%20macOS%20%7C%20Linux-blue?style=flat-square" alt="Platforms" />
</p>
</div>

<p>
<a href="#-app-preview">Preview</a> •
<a href="#-key-features">Features</a> •
<a href="#-architecture">Architecture</a> •
<a href="#-offline-first-sync-flow">Sync Flow</a> •
<a href="#-getting-started">Getting Started</a> •
<a href="#-documentation">Docs</a>
</p>

</div>

## 📖 Overview

**HisabMate** is a cross-platform Flutter expense, debt, and borrowed-items manager powered by Firebase Authentication, Cloud Firestore, GetX, and an offline-first SQLite outbox. Designed around an MVC-inspired architecture, it keeps financial records responsive even when connectivity drops—queuing writes locally per user UID and syncing transactionally once you are back online.

For the detailed architectural breakdown, feature boundaries, and development workflow, see [documentry/MVC.md](documentry/MVC.md).

---

<a id="preview"></a>

## 📱 App Preview

| <img src="assets/splash_screen1.png" alt="HisabMate Splash Screen 1" width="240" /> | <img src="assets/splash_screen2.jpeg" alt="HisabMate Splash Screen 2" width="240" /> | <img src="assets/splash_screen3.png" alt="HisabMate Splash Screen 3" width="240" /> |
| :---: | :---: | :---: |
| *Welcome & Overview* | *Track Expenses & Debts* | *Sync Anytime, Anywhere* |

---

<a id="features"></a>

## ✨ Key Features

<table>
  <tr>
    <td width="50%" valign="top">
      <h3>🔐 Secure Authentication &amp; Onboarding</h3>
      <ul>
        <li>3-step animated splash &amp; onboarding experience</li>
        <li>Email/password signup with mandatory email verification</li>
        <li>Google Sign-In integration (<code>google_sign_in</code>)</li>
        <li>Forgot-password email reset &amp; Firebase session persistence</li>
        <li>Profile management and clean logout flow</li>
      </ul>
    </td>
    <td width="50%" valign="top">
      <h3>💸 Expenses &amp; Shared Groups</h3>
      <ul>
        <li>Quick expense creation (<code>add_expense_screen.dart</code>)</li>
        <li>Shared group expenses with member split tracking</li>
        <li>Dedicated group, member, and split data models</li>
        <li>Real-time updates via Cloud Firestore &amp; GetX</li>
        <li>Clean dashboard with summary and activity cards</li>
      </ul>
    </td>
  </tr>
  <tr>
    <td width="50%" valign="top">
      <h3>📊 Debt &amp; Borrowed-Items Tracking</h3>
      <ul>
        <li>Dedicated debt tracking screen and controller</li>
        <li>Track personal borrowed items separately from cash debts</li>
        <li>Friends management &amp; searchable user directory</li>
        <li>Friendship status modeling for shared workflows</li>
      </ul>
    </td>
    <td width="50%" valign="top">
      <h3>⚡ Offline-First Sync &amp; Notifications</h3>
      <ul>
        <li>Writes queued first in SQLite <code>pending_writes</code> outbox</li>
        <li>Queue entries scoped strictly to signed-in Firebase UID</li>
        <li>Automatic retry when connectivity returns (<code>connectivity_plus</code>)</li>
        <li>Cross-platform SQLite (Mobile, Desktop FFI, Web FFI)</li>
        <li>Push &amp; local notifications via FCM and <code>flutter_local_notifications</code></li>
      </ul>
    </td>
  </tr>
</table>

---

<a id="architecture"></a>

## 🏗 Architecture

HisabMate follows an MVC-inspired architecture powered by GetX for state management, dependency registration, and named routing.

```mermaid
flowchart TB
    subgraph UI["Presentation Layer (Views)"]
        Screens["Screens<br/>(home, debt, shared_expenses,<br/>borrowed_items, friends, auth, profile)"]
        Widgets["Reusable Widgets<br/>(summary_card, activity_card)"]
    end

    subgraph State["Controller Layer (GetX)"]
        AuthC["AuthController"]
        DashC["DashboardController"]
        DebtC["DebtController"]
        SharedC["SharedExpensesController"]
        BorrowC["BorrowedItemsController"]
        FriendsC["FriendsController"]
    end

    subgraph Domain["Model Layer"]
        Models["Data Models &amp; Auth Services<br/>(UserProfile, Debt, Expense, Group,<br/>GroupMember, MemberSplit, BorrowedItem,<br/>Friendship, GoogleAuth, AuthModel)"]
    end

    subgraph Data["Data, Sync &amp; Services Layer"]
        LocalDB["Local SQLite DB<br/>(pending_writes outbox)"]
        Sync["SyncService<br/>(+ connectivity_plus)"]
        Firestore["Cloud Firestore<br/>(Transactions &amp; Live Streams)"]
        FBAuth["Firebase Auth"]
        FCM["FCM &amp; Local Notifications"]
    end

    Screens --> Widgets
    Screens --> AuthC & DashC & DebtC & SharedC & BorrowC & FriendsC
    AuthC & DashC & DebtC & SharedC & BorrowC & FriendsC --> Models
    AuthC --> FBAuth
    AuthC --> Firestore
    DebtC & SharedC --> LocalDB
    LocalDB --> Sync
    Sync --> Firestore
    DashC & BorrowC & FriendsC --> Firestore
    Firestore -.->|Live Updates| Screens
```

---

## 🔄 Authentication & Verification Flow

```mermaid
flowchart LR
    Start([App Launch]) --> Splash[Splash & Onboarding]
    Splash --> Choice{Auth Method}

    Choice -->|Register| Signup[Create Firebase Account]
    Signup --> SaveProfile[Save Profile to Firestore]
    SaveProfile --> SendVerify[Send Verification Email]
    SendVerify --> SignOutWait[Sign Out Until Verified]
    SignOutWait --> Login

    Choice -->|Sign In| Login[Email & Password Login]
    Login --> CheckVerified{Email Verified?}
    CheckVerified -->|No| Resend[Resend Verification Email]
    Resend --> Login
    CheckVerified -->|Yes| Dashboard([Dashboard / Home])

    Choice -->|Google| GoogleAuth[Google Sign-In]
    GoogleAuth --> Dashboard

    Choice -->|Forgot Password| Reset[Firebase Password Reset Email]
    Reset --> Login

    Dashboard -->|Logout| SignOut[Firebase Sign Out]
    SignOut --> Splash
```

---

<a id="sync-flow"></a>

## 📶 Offline-First Sync Flow

Debt records and shared-group expenses are never lost offline. Every write is first persisted to a local SQLite `pending_writes` outbox scoped to the signed-in Firebase UID, kept visible in live lists, and committed to Cloud Firestore inside transactions when connectivity returns.

```mermaid
sequenceDiagram
    actor User
    participant Screen as Flutter Screen
    participant Ctrl as GetX Controller
    participant SQLite as Local SQLite (pending_writes)
    participant Net as Connectivity Monitor
    participant Sync as SyncService
    participant FS as Cloud Firestore

    User->>Screen: Add / update debt or shared expense
    Screen->>Ctrl: Submit record
    Ctrl->>SQLite: Enqueue write (scoped to Firebase UID)
    SQLite-->>Ctrl: Confirm local write
    Ctrl-->>Screen: Show queued item immediately in live list

    alt Device is Online
        Sync->>SQLite: Read pending_writes for UID
        Sync->>FS: Apply write inside Firestore transaction
        FS-->>Sync: Commit confirmed
        Sync->>SQLite: Remove synced queue entry
    else Device is Offline
        Note over SQLite,Net: Entry stays safely queued locally
        Net-->>Sync: Connectivity restored
        Sync->>SQLite: Retry pending_writes for UID
        Sync->>FS: Apply writes inside Firestore transactions
        FS-->>Sync: Commit confirmed
        Sync->>SQLite: Clear synced entries
    end

    FS-->>Screen: Live stream reflects synced state
```

---

## 📂 Project Structure

```text
HisabMateApp/
├── assets/
│   ├── splash_screen1.png
│   ├── splash_screen2.jpeg
│   └── splash_screen3.png
├── documentry/
│   └── MVC.md
├── lib/
│   ├── controllers/
│   │   ├── auth_controller.dart
│   │   ├── borrowed_items_controller.dart
│   │   ├── dashboard_controller.dart
│   │   ├── debt_controller.dart
│   │   ├── friends_controller.dart
│   │   └── shared_expenses_controller.dart
│   ├── database/
│   │   ├── firestore_database.dart
│   │   ├── local_database.dart
│   │   ├── sqflite_initializer.dart
│   │   ├── sqflite_initializer_io.dart
│   │   ├── sqflite_initializer_stub.dart
│   │   ├── sqflite_initializer_web.dart
│   │   └── sync_service.dart
│   ├── models/
│   │   ├── auth_model.dart
│   │   ├── borrowed_item_model.dart
│   │   ├── debt_model.dart
│   │   ├── expense_model.dart
│   │   ├── friendship_model.dart
│   │   ├── google_auth_model.dart
│   │   ├── group_member_model.dart
│   │   ├── group_model.dart
│   │   ├── member_split_model.dart
│   │   ├── user_directory_model.dart
│   │   └── user_profile_model.dart
│   ├── screens/
│   │   ├── add_expense_screen.dart
│   │   ├── borrowed_items_screen.dart
│   │   ├── debt_tracking_screen.dart
│   │   ├── forgot_password_screen.dart
│   │   ├── friends_screen.dart
│   │   ├── home_screen.dart
│   │   ├── login_screen.dart
│   │   ├── onboarding_screen.dart
│   │   ├── profile_screen.dart
│   │   ├── shared_expenses_screen.dart
│   │   ├── signup_screen.dart
│   │   └── splash_screen.dart
│   ├── widgets/
│   │   ├── activity_card.dart
│   │   └── summary_card.dart
│   ├── firebase_options.dart
│   └── main.dart
├── proposals/
│   ├── design.md
│   └── future features.md
├── test/
│   ├── authentication_form_test.dart
│   ├── data_models_test.dart
│   ├── shared_expenses_controller_test.dart
│   └── widget_test.dart
├── android/  ios/  linux/  macos/  web/  windows/
├── DATABASE_BACKEND_GUIDE.md
├── DATABASE_SCHEMA.md
├── FEATURES_AND_UI_ROADMAP.md
├── firebase.json
├── firestore.indexes.json
├── firestore.rules
└── pubspec.yaml
```

---

## 🛠 Tech Stack

| Category | Technology / Package | Version | Purpose |
| :--- | :--- | :--- | :--- |
| Framework | Flutter | SDK | Cross-platform Material UI |
| Language | Dart | `^3.13.5` | Application language |
| State & Routing | `get` (GetX) | `^4.7.2` | Controllers, DI, named routes |
| Firebase Core | `firebase_core` | `^5.2.0` | Firebase initialization |
| Authentication | `firebase_auth` | `^7.1.0` | Email/password & verification |
| Google Sign-In | `google_sign_in` | `^7.2.0` | OAuth sign-in flow |
| Cloud Database | `cloud_firestore` | `^7.2.0` | Real-time cloud persistence |
| Local Database | `sqflite` | `^2.4.6` | Mobile offline outbox DB |
| Desktop SQLite | `sqflite_common_ffi` | `^2.4.8` | Desktop SQLite support |
| Web SQLite | `sqflite_common_ffi_web` | `^1.3.2` | Web SQLite support |
| Connectivity | `connectivity_plus` | `^6.1.4` | Network state monitoring |
| Push Messaging | `firebase_messaging` | `^17.1.0` | Firebase Cloud Messaging (FCM) |
| Local Alerts | `flutter_local_notifications` | `^23.0.4` | Device notifications |
| Utilities | `path`, `cupertino_icons` | `^1.9.1`, `^2.0.0` | File paths & iOS-style icons |
| Testing & Lint | `flutter_test`, `flutter_lints` | SDK, `^6.0.0` | Automated tests & code quality |

---

<a id="getting-started"></a>

## 🚀 Getting Started

### Prerequisites

- Flutter SDK compatible with Dart `^3.13.5`
- Firebase project configured with `firebase.json` and `lib/firebase_options.dart` (currently linked to project ID `hisaabmateapp`)
- In the Firebase Console:
  1. Go to **Authentication → Sign-in method** and enable **Email/Password** (and **Google** if testing Google Sign-In).
  2. Configure your project's email templates for verification and password reset.
  3. Deploy or verify `firestore.rules` and `firestore.indexes.json` so authenticated users can read/write their own profile and scoped data.

### Installation & Run

```bash
# 1. Clone the repository
git clone https://github.com/Ali-king-cloud/HisabMateApp.git
cd HisabMateApp

# 2. Install dependencies
flutter pub get

# 3. Run the app on a connected device or emulator
flutter run

# 4. Run static analysis and automated tests
flutter analyze
flutter test
```

### Try Demo Mode

From the sign-in screen, choose **Explore demo mode** to open the app without an account. Demo mode includes sample shared bills, debts, and borrowed items; you can add an expense, record a repayment, and mark items returned. All changes are temporary, stored only in the open demo session, and never reach Firebase. Use **Reset** to restore the sample data or the exit icon to return to sign-in.

### Included Tests

| Test File | Scope |
| :--- | :--- |
| `test/authentication_form_test.dart` | Authentication form validation & flows |
| `test/data_models_test.dart` | Serialization & behavior of app models |
| `test/shared_expenses_controller_test.dart` | Shared expenses controller logic |
| `test/demo_mode_screen_test.dart` | Demo sample data & repayment interaction |
| `test/widget_test.dart` | Widget rendering checks |

---

<a id="docs"></a>

## 📚 Documentation

- [documentry/MVC.md](documentry/MVC.md) — Architecture overview, feature boundaries, and dev commands
- [DATABASE_BACKEND_GUIDE.md](DATABASE_BACKEND_GUIDE.md) — Backend integration and database guide
- [DATABASE_SCHEMA.md](DATABASE_SCHEMA.md) — Firestore and data schema documentation
- [FEATURES_AND_UI_ROADMAP.md](FEATURES_AND_UI_ROADMAP.md) — Feature & UI roadmap
- [proposals/design.md](proposals/design.md) — Design proposal notes
- [proposals/future features.md](proposals/future%20features.md) — Planned future enhancements

---

## 🤝 Contributing

1. Fork the repository.
2. Create a feature branch: `git checkout -b feature/your-feature`
3. Commit your changes: `git commit -m "feat: add your feature"`
4. Push to the branch: `git push origin feature/your-feature`
5. Open a Pull Request.

---

<div align="center">

<!-- Apna existing Footer Banner URL yahan paste karo -->
<!-- <img src="YOUR_FOOTER_BANNER_URL" alt="Footer Banner" width="100%" /> -->
<div align="center">

<img src="https://capsule-render.vercel.app/api?type=waving&color=0:2C5364,50:203A43,100:0F2027&height=120&section=footer" width="100%" alt="Footer Banner" />

</div>
<div>
Built with Flutter, Firebase &amp; GetX • Maintained by [@Ali-king-cloud](https://github.com/Ali-king-cloud)</div>
