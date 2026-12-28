# HisabMate — functional testing branch
Base: Ali-king-cloud/HisabMateApp `main`, e3b3e701d7aba8edf0361b34cfa749a07b9735fd (2026-12-27).
Scope revised by owner: functional testing, not production hardening. **No Firebase rules, Functions backend, signing configuration, deployment or changes to main.**

## What changed
- Smart Entry operations use unique IDs carried through their queue entry and eventual Firestore document. SQLite stores operation receipts atomically with queue insertion; acknowledged receipts persist after queue deletion/reopen. Similar same-device confirmed inputs produce a 24-hour warning; explicit confirmation of a separate identical transaction is allowed. Existing two-minute in-memory guard is retained. Duplicate blocking is not permanent fingerprint uniqueness.
- Outbox writes share a per-account single-flight worker across database instances. Transient failures back off (30 seconds × 2^attempts, max 32 minutes), invalid/permanent writes are marked for review, and unrelated operations proceed. Repayments wait for their own queued parent debt. The assistant shows all pending entities and permits retry with the original ID or explicit local discard. Pending personal expenses appear in the dashboard activity list.
- New debt and repayment calculations use integer hundredths and preserve existing decimal fields for older readers. Home, debt tracking and profile derive per-currency outstanding amounts from debt records rather than the mixed legacy summary. Multiple currencies are displayed separately; no exchange-rate conversion. The existing two-decimal money contract is retained (not full ISO 4217 scale support).
- Shared-expense allocations use exact integer total conservation with largest-remainder percentage allocation and deterministic ties; exact splits must equal the total. Duplicate/invalid participants and stale currency/member changes are caught in the application. Firestore aggregate/notification workflow and rules are unchanged.
- Cloud speech preflight no longer cancels an active assistant operation; stale connectivity results cannot overwrite newer offline state. Cancel/leave/paused transcription does not trigger automatic fallback; genuine failure still falls back to on-device speech where supported.

## Local migration and compatibility
1. Use a disposable test Firebase project/account and keep a copy of the test device's current SQLite database and Firestore exports. Record queue IDs/counts per account and sample balances by currency. Do not clear app storage, uninstall, or delete existing queue records.
2. Check out the feature branch derived from the pinned base. Inspect the diff; `firestore.rules`, `functions/` and Android signing are intentionally unchanged. If main advances before merging, rebase and rerun all tests.
3. Build a debug APK and upgrade **in place**. SQLite version 4 adds `pending_writes.next_attempt_at` and `operation_receipts` plus an index. Upgrade from v1/v2/v3 retains existing rows and aliases. Existing pending operations retain their original IDs; new receipts are created only for new confirmed Smart Entry operations. Pre-upgrade transactions cannot be retroactively fingerprinted safely; inspect recent entries before repeating them.
4. No Firestore bulk migration is needed. Old debt/repayment decimal fields remain readable; new writes add minor-unit fields. Dashboard ignores mixed-currency legacy summary amounts, which are left for backwards compatibility; do not use those old summary amounts in new features. Existing group expenses with invalid fractional precision, negative shares or deleted members may require manual review instead of silently changing them.
5. Start offline; create a personal expense, debt, borrowed item and shared expense; force-close/reopen. Confirm they appear as queued (or in the assistant queue), reconnect, check one Firestore item per operation ID, and compare per-currency totals. Try a repeat of the same Smart Entry after restart, then explicitly confirm a legitimate separate identical transaction. Verify pending data persists through sign-out/sign-in.
6. Try a deliberately invalid queued operation followed by a valid one. Verify the latter completes, the former is shown for review and retry retains its ID. A dependent repayment should remain waiting until the parent loan syncs. Compare notification counts and group ledger balances.
7. Test split edge cases (0.04 with 15/15/15/15/15/25%; exact 10.01 + 0 for a 10.00 total; equal 10.00 / 3), multiple currencies, very small amounts, and voice on an airplane-mode transition/cancellation.
8. Rollback: stop the app and preserve the v4 database and any unsynced writes. Do **not** install older software over a v4 database without a deliberate reverse migration (the old code expects v3). Test reverting source using a fresh test profile or a verified pre-upgrade backup; any newer data must first be exported/reconciled. Do not restore a stale database over new confirmed transactions.

## Commands (local only)
```bash
git status --short
git rev-parse HEAD
flutter pub get
dart format lib test
flutter analyze
flutter test test/p0_money_test.dart test/p0_outbox_test.dart test/smart_entry_flow_test.dart
flutter test
flutter build apk --debug
```
Run the tests against the checkout with Flutter installed. No deploy commands are needed.

## Regression coverage included
- `test/p0_money_test.dart`: exact allocation, tiny splits, no negative final share, no sub-cent input, distinct currency totals.
- `test/p0_outbox_test.dart`: persistent receipts after close/reopen and acknowledgment, intentional duplicates, account isolation, failure/backoff persistence, shared single flight, poisoned-write isolation, dependent repayment waiting, v3-to-v4 preservation.
- `test/smart_entry_flow_test.dart`: delayed cloud preflight cannot override newer offline state; older confirmation/fallback tests retained.

## Scope of this verification

The patch was integrated on local main at `a56a919` with the existing voice
changes preserved. See [verification results](FINANCE_VALIDATION.md) for the
final checks and limitations. In the assistant, choose **Manage** to retry
a queued write or discard it after checking its remote status. Discarding
a queued loan requires resolving its pending repayment first. A discarded
operation retains its local receipt. Use a new operation for a genuine repeat.

Manual debt creation and repayment also use the outbox. Period totals and
budgets come from personal expense activities. Plan changes, individual bill
confirmation, expense edits and deletion require a Firestore transaction.
These operations can fail offline. Check current records before retrying.
Group settlements still follow the existing direct write path. Existing debt
and group streams load all records. Test device memory with large accounts.
