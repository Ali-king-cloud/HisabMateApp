# Smart Entry — intelligent assistant testing candidate

The assistant now routes supported financial questions to a deterministic
read-only service before the existing transaction classifier. Transaction
interpretation, optional cloud suggestions, editable drafts and explicit
confirmation remain separate. No Firebase Functions deployment is necessary.

## Try these in Smart Entry (type or speak, then Review)

| Input | Expected result |
| --- | --- |
| Who owes me? | Outstanding receivables grouped by currency, with individual records |
| How much do I owe? | Outstanding payables grouped by currency |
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
| How much did I spend last month? | Supported-question guidance, not made-up spending |
| I lent Ahmed 500 | Existing editable transaction draft; save requires confirmation |

The supported language patterns are intentionally limited. Never assume an
unrecognized question has been answered. Questions are answered from loaded
records (potentially cached) and never submitted to Gemini for transaction
interpretation. Speech transcription itself may still use the existing cloud
voice path. Pending repayments are not yet deducted until committed. An exact
name match can include multiple debts for the same displayed name; identities
with identical display names cannot currently be distinguished in questions.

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

No Flutter/Dart/Android SDK build can be run in the preparation environment.
The branch is a source-level candidate, and its Dart tests remain unexecuted.

## Next implementation priorities (not included yet)

1. Typed date-range and category queries backed by a paginated, complete
   personal-expense ledger, not the dashboard's recent-activity sample.
2. Clarification chips for unknown intent, ambiguous person identity,
   currency, date and repayment target; context expires on account change.
3. Budget goals, recurring transactions, upcoming bills and monthly cashflow.
4. Exact group member net balances and suggested settlement explanations;
   per-currency grouping and invariant checks.
5. Receipt OCR with editable line items, currency/date validation, explicit
   duplicate checks and a separate confirm action.
6. Extend the intent interface to additional paraphrases based on a
   multilingual evaluation corpus, with a structured cloud fallback for
   read-only intent selection only; the app computes all financial values.
7. Profile and optimize list queries and widget rebuilds on test devices,
   add integration tests for large ledgers, offline conflict and restoration.
