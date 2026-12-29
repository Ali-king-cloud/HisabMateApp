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
