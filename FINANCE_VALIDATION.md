# HisabMate verification

The feature branch starts from local main at `a56a919`, including the
existing voice work. The prepared patch applied with a three-way merge in
`2e50002`. See [Smart Entry](SMART_ENTRY.md) for the request lifecycle and
[the device checklist](AI_ASSISTANT_TESTING.md) for manual coverage.

## Reproduction

Run from the Flutter project root. Chrome tests require a separate disposable
Firestore emulator at 127.0.0.1 port 8188 with project ID `demo-hisabmate`.
The Chrome test uses dummy Firebase options and is excluded from VM discovery.

```powershell
flutter pub get
flutter analyze --no-pub
flutter test --no-pub --concurrency=2 -r expanded
flutter test --no-pub -r expanded tool/assistant_workload_test.dart
dart run tool/assistant_benchmark.dart
flutter test --no-pub -r expanded tool/finance_volume_test.dart
flutter test --no-pub --platform chrome test/repayment_emulator.dart -r expanded
flutter build apk --debug --no-pub
```

## Environment and checks

Windows host, Flutter 3.50 and Dart 3.14. No production writes, rules changes,
Functions deployment or signing configuration changes. No live speech or
interpretation provider was called for validation.

- Static analysis reported no issues. All 319 Flutter tests passed, including
  the SQLite v3 upgrade, offline queue recovery, account isolation, stream
  cancellation, malformed suggestions and narrow-screen review.
- The Functions folder's installed modules lacked `jose`. In a clean temporary
  copy of the same JavaScript files and lockfile, `npm ci --no-audit --no-fund --ignore-scripts --prefer-offline`
  followed by `npm test` passed all 19 tests. The host used Node 23.7.
  The deployment target is Node 22.
- Both Chrome tests passed against the local Firestore emulator. Concurrent
  bill confirmations produced one expense, stale expense edits failed, and
  repayment retries and concurrent payments respected the remaining balance.
  The standard Flutter test runner on this Windows host returned HTTP 404
  for CanvasKit assets and timed out. For this run a temporary copy of
  `flutter_tools` used `request.url.path` in `_localCanvasKitHandler` to
  keep URL separators intact. The installed SDK was left unchanged.
- The Android debug build succeeded in a separate workspace on drive D
  with offline pub resolution and a temporary Gradle repository for the
  matching installed Flutter engine's native libraries. The first clean
  build took about 20 minutes and the final incremental build took 64.3 s.
  Gradle, Android Gradle Plugin, Kotlin and Android SDK tooling warnings
  remain. The SDK command-line tools and license status need checking
  before release. All 75 Dart source files matched the local workspace.
  `apksigner verify --verbose` verified the APK's v2 signature.
  The copy at `build/app/outputs/flutter-apk/app-debug.apk` is local only.
  Its SHA-256 is `DB3CEC10B423C65190C27DCA4E649BBAC9F36C4CEB402AAF4B7DAEAB32AD8B8F`.

## Host workload

The comparison uses the same workload at `2bcf279` and after the refactor.
Each run discards the first pass and takes the median of six warm passes.
The ten reads include constructing the answer once. The 12,000 synthetic
records all match and their total is asserted on every read.

| Workload | Before | After |
| --- | --- | --- |
| 500 question classifications | 29.51 ms | 14.72 ms |
| Ten reads of one 12,000-debt answer | 266.84 ms | 19.66 ms |

The separate transaction sample matched 15 of 17 exact intent sequences
both times. Five inputs would request online assistance if enabled. Median
local parse time was 714 µs before and 781 µs after, with p95 at 2,003 and
2,238 µs respectively. The measured gains are in routing and repeated reads.
Typing and partial speech updates no longer parse transactions. The sample
does not establish accuracy for real conversations.

The ledger workload took 12.985–25.439 ms to append, order, filter and total
12,000 synthetic rows. A group workload with 5,000 expenses, 50,000 shares
and 100 members took 31.896–62.469 ms to compute and apply settlements.
Residuals were zero. Both ranges cover ten warm runs. Host timing varies
with CPU load. These checks do not measure phone frame rates, device memory,
Firestore billing, OCR accuracy or cloud latency.

## Migration, rollback and remaining checks

SQLite v4 preserves the v3 outbox and adds durable operation receipts.
Before a device upgrade, preserve a verified backup. Test restart and sync
on disposable accounts. If reverting, preserve the v4 database including
unacknowledged operations, reconcile transactions created after the backup,
and use a fresh test profile or a verified compatible backup. Opening v4
with the old v3 client can lose data. See [the migration checklist](P0_FUNCTIONAL_TESTING.md).

There was no attached phone or configured Android virtual device. Voice,
camera permissions, receipt recognition, reconnect after device restart,
real account access rules and memory on a large account still need device
testing. Debt and group questions still read their full matching streams.
Personal expenses use 60-row pages. Cached or partial totals are labeled.
