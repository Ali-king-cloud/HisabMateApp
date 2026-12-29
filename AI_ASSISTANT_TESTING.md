# HisabMate Android assistant testing

## Private test build

Open **Home → AI Assistant** while signed in. The chat lasts until the screen
closes or the account changes. Check the direction and amount or quantity
before tapping **Confirm & Save**. Only the latest turn has active controls.

Build from the project copy on the drive with space. Pass the original ENV
path with `-EnvFile` when building from a separate directory.

```powershell
powershell.exe -NoProfile -ExecutionPolicy RemoteSigned -File .\tool\build_android_test.ps1 -EnvFile .\.env -Universal
```

The helper accepts GROQ_API_KEY, GEMINI_API_KEY and OPENROUTER_API_KEY,
including the existing spellings with spaces and mixed case. It passes only
those three values to Flutter at compile time. Keep the APK, build directory
and build logs private. Anyone with this APK could recover the keys.
Use a normal build without the direct test flag for the Firebase Functions path.

Tap the provider names under **AI Assistant** or the settings icon. Choose
**Gemini**, **Groq**, **OpenRouter** or **Auto** for chat, then tap **Apply**.
Gemini is the initial choice. A named provider keeps text with that provider.
Auto tries Groq first and may send the same request to Gemini and then
OpenRouter after a temporary error. OpenRouter uses its free model router.
Clear entries can be reviewed locally by disabling **Also send clear entries
for AI review**. Check the draft if the selected service is unavailable.

Choose **Gemini** (default), **Groq** or **Device** independently for speech.
The language defaults to Urdu unless the device uses Hindi. Check the transcript
before sending. Android online speech requires a separate opt-in. The app
remembers the provider choices, speech language and report sharing per account
on this device. Use synthetic data when testing.

**Use my records for answers** starts enabled. The selected chat provider
receives the question and matching report details including names, amounts,
currencies and due dates where relevant. This is a bounded report calculated
from the signed-in account. Debt reports include totals over all matching
balances and up to 30 individual debts. A report may reflect cached data.
The assistant uses references to the report to display figures and shows the
underlying report even when the AI is unavailable. Unknown question wording
can be sent for read-only classification. Schema and pending-sync reports stay
local. Disable sharing for local reports. The voice provider still receives
recordings if you choose cloud speech.

The universal output is `build/app/outputs/flutter-apk/app-release.apk`.
It includes all three supported Android architectures. Version 1.1.2 uses
code 4004 so it can update 1.1.1 and the earlier split builds.
Omit `-Universal` to generate separate APKs. Choose arm64-v8a
for a 64-bit ARM phone, armeabi-v7a for a 32-bit ARM phone, or x86_64
for a compatible Intel or AMD Android environment. The project currently
signs release-mode test APKs with the development keystore. Avoid uninstalling
the old app while any data is still waiting to sync.

The assistant now routes supported financial questions to a deterministic
read-only service before the existing transaction classifier. Transaction
interpretation, optional cloud suggestions, editable drafts and explicit
confirmation remain separate. No Firebase Functions deployment is necessary.

## Try these in chat by typing or speaking and tapping Send

| Input | Expected result |
| --- | --- |
| Who owes me? | Outstanding receivables grouped by currency, with individual records |
| How much do I owe? | Outstanding payables grouped by currency |
| Kitna debt he mere pr? | Outstanding borrowed amount after recorded repayments, per currency |
| Aur Ali? | Same previous debt direction filtered to Ali |
| How much does Ahmed owe me? | Exact person-name match, including configured aliases |
| What about Ali? | Same previous receivable/payable query, new person |
| Ali ne kitne paise dene hain? | Ali's outstanding receivables |
| Mujhe kitne paise dene hain? | Outstanding payables |
| مجھے کتنے پیسے لینے ہیں؟ | Outstanding receivables |
| Overdue debts | Debts due before today's local date, both directions |
| Due next 7 days | Today through six days from today, both directions |
| Show borrowed items | Active borrowed items only |
| Show lent items | Active lent items only |
| My groups | Total spending per group, not the user's personal share |
| Pending sync | Number of locally queued operations |
| How much did I spend last month? | Previous calendar month by category and currency, including pending and partial markers |
| Is mahine maine kitna kharch kiya? | Current calendar month of personal spending |
| My budgets / My bills | Budget limits and alert thresholds or next recurring bill dates |
| Database schema | Firestore collection overview and local SQLite column definitions |
| Maine Ali se sau rupay liye | You borrowed PKR 100 from Ali |
| Ali ne mujh se sau rupay liye | You lent PKR 100 to Ali |
| Maine Ahmed se ek pen liya | You borrowed one pen from Ahmed. No money value |
| Ali ko 100 diye, then reply udhar diye | Clarify purpose, then show an unsaved loan |
| Dinner 900 split with Ali and Ahmed | Choose the existing group and verify the payer, matched names and shares |
| I lent Ahmed 500 | Existing editable transaction draft; save requires confirmation |

The supported language patterns are intentionally limited. Never assume an
unrecognized question has been answered. Questions are answered from loaded
records (potentially cached) and never submitted to Gemini for transaction
interpretation. Speech transcription itself may still use the existing cloud
voice path. Pending repayments are marked and deducted only after commit.
When the same name has different contact identifiers, choose the intended
contact. Older unlinked records with identical names remain indistinguishable.
Try “Who owes me in USD?”, “What about Ali?” and “same person”. Verify that
changing accounts clears the answer, contact choice, aliases and draft.

## Verification before merge

Use a Flutter SDK matching the repository's existing Dart SDK constraint
(`^3.13.5` in pubspec.yaml); do not downgrade it silently. Use the normal
Android tooling and an existing Firebase test account.

    flutter doctor -v
    flutter pub get
    flutter analyze
    flutter test test/finance_query_test.dart test/assistant_test.dart
    flutter test
    flutter build apk --debug

APK: `build/app/outputs/flutter-apk/app-debug.apk`.

Device tests: compare answers against known debt/group records, test
English/Roman Urdu/Urdu questions, switch person using a follow-up, verify an
unknown/mixed question creates no draft, force airplane mode after records
load, reconnect and observe updates, switch accounts and verify the new data,
then create a transaction and confirm only one write. Follow the separate
P0_FUNCTIONAL_TESTING.md for the SQLite migration and sync tests.

## Functional checks for the new modules

Use only disposable accounts with known balances. See [verification results](FINANCE_VALIDATION.md).

- Open **Home → My expenses**. Choose a day, Monday-based week or month and
  use the calendar to move between periods. Check a month with more than
  60 expenses. Load every page. Totals should remain partial when offline.
  Test search, currency chips and edit or delete after sync. Change a record
  on a second device and verify that the first device rejects a stale edit.
- Open **Budgets & bills** from the calendar-note icon. Enter a budget
  for the exact category and currency. Check its threshold in Notifications.
  Add a monthly bill dated January 31. Check February and March previews,
  change one payment, skip the next, then change or cancel the series.
  Reopen after payment and verify a single expense for the occurrence.
- Record two loans for the same person. Choose one before repaying.
  Queue a partial payment offline and restart. Verify the original balance
  and pending marker until sync. A second payment must wait for sync.
- Open a shared group and preview equal, exact and percentage shares.
  Check each currency separately. Apply a known settlement, then verify
  that the net credits and debits still sum to zero. Remove a participant
  before queued sync and check for a reviewable failure.
- On Android or iOS use **Scan receipt** or **Choose photo** in My expenses.
  Deny permissions, cancel and retry. Try a blurry image and conflicting
  totals. Review the merchant, items, category, date, code and amount.
  Cancel once and verify that nothing was queued. Confirm, then scan the
  same receipt again and verify the duplicate prompt on this installation.
