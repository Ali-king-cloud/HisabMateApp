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

## Known limitations and release gates
- Offline verification: patch applied cleanly to the hash-checked baseline files; SQLite DDL smoke test via Python sqlite3 preserved a legacy row and enforced per-user operation receipt uniqueness. This is not a Flutter runtime test.
- Flutter/Dart are unavailable in the preparation environment. Dart regression tests, analyzer, formatter, build and physical-device checks are not run. The patch is a review/test candidate, not a certified build.
- No security hardening was included at the owner's request. Direct client ledger writes remain as before; cross-device settlement concurrency and server-side authorization must be revisited before public release.
- Duplicate receipts are local to an installation and new Smart Entry flows; users may intentionally repeat transactions. No cross-device semantic duplicate guarantee or retroactive matching of historical records. Receipts persist, and the semantic warning window is 24 hours; no retention cleanup is implemented in this testing version.
- Some non-Smart-Entry manual operations (e.g., settlement recording and direct manual repayments) still use existing online write paths. Pending repayments are not optimistically subtracted from outstanding balances before remote commit.
- Firestore lists remain unpaginated; computing grouped balances from debt records is a correctness-first interim solution. Local-only initial lists may be incomplete until Firestore emits its cached/server snapshot. Full currency-scale support (e.g., JPY/KWD), historical cleanup and optimized projections are later work.
- No production credentials, user-data migration, or deployment were performed. The feature branch is for review, not main.
