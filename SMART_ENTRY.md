# AI Assistant

Open **Home → AI Assistant**, speak or type an entry, then tap **Review**. Inspect the date, amount, direction and participants. Use **Edit details** to correct any field. Each **Confirm & Save** queues one entry. Closing the sheet discards unconfirmed drafts. The feature runs in the authenticated app.

## Request lifecycle

A text edit or partial speech result invalidates the current answer and any
in-flight interpretation. Review routes the completed input once through
`AssistantSession`. Read-only questions use `FinanceQuery`. Only ambiguous,
unblocked transaction drafts can reach the optional online interpreter.
The session keeps at most eight validated responses. It checks each one
against current local evidence on reuse. A new turn can refer to the previous
question or single draft. Closing the sheet or switching accounts clears both.

| Visible state | Live data in addition to the account and local queue |
| --- | --- |
| Typing, sync status, unsupported question, personal expense | None |
| Balances or due dates | Debts |
| Outstanding items | Borrowed items |
| Group overview or shared expense | Groups, then members of a selected group |
| Loan, payment, item or unclear draft with person suggestions | Debts and accepted friends |

`SmartEntryController` owns subscriptions and request cancellation.
`AssistantRepository` captures the owner per sheet and checks that owner
before queueing a confirmed review. Manual and assistant split entry both
use `ExpenseBuilder`. `Review` owns validation and the duplicate fingerprint.
Record streams publish replacement lists. The last answer is reused while
the question, record snapshots, relevant alias, queue count and local day
match. A refresh or rebuild checks the date again.

`DatabaseHelper.watchPending` shares one queue read per active account.
Concurrent changes trigger a follow-up read and suppress stale results.
The last cancellation releases the shared snapshot. Each Firestore stream
decodes its remote rows only on remote snapshots. Local overlays use stable
operation IDs and failure state. Queue management still receives retry
metadata. A payment stays marked until the corresponding operation leaves
the queue.

## Design

* `lib/services/smart_entry/` contains a pure Dart lexicon, calendar resolver, segmenter, person and intent rules and optional hint interface. Speech is a separate plugin adapter. Parsing needs no credentials, Flutter binding, network or Firestore instance.
* `SmartDraft` represents editable evidence. `SmartEntryController` owns the review session, watches account records and delegates writes. The Home dashboard supplies the profile currency. The bottom sheet uses the existing material_ui theme and a local GetBuilder.
* The engine accepts a local reference clock. It normalizes Urdu and Arabic digits, common Urdu words, Roman spellings and numeric separators. It splits independent clauses before extracting dates and amounts. Coordinated participant names stay together. Calendar and time tokens are removed before monetary parsing. Values use two decimal places in integer minor units, bounded before multiplication. The model boundary uses the existing double contracts. Group shares use the existing controller's integer remainder distribution, with the first participants receiving the spare minor units.
* The completeness score allocates 40 points to supported intent, 30 to a valid value or item, 20 to a person or named participants and 10 to resolved timing. A blocked phrase scores zero. This is a rule score, not a probability. Complete drafts show a compact review. Incomplete drafts open controls with a targeted question. Negation and planned payments require rewording. No score authorizes a write.
* The optional provider interface takes only allowlisted action words after explicit opt-in for an unclear draft. It accepts one JSON intent enum, with a three-second timeout and failure returning no hint. This earlier action-only interface remains available. No AI output can execute a transaction.

## Examples and interpretation

| Input | Review |
| --- | --- |
| Ahmed ko 5000 rupay diye hain aglay Friday wapis lene hain | Pending loan to Ahmed with the upcoming Friday as the due date |
| علی سے ۲ ہزار ادھار لیے | Borrowed PKR 2,000 with the default PKR profile |
| Ahmed ne 1500 wapis kar diye | Choose a lent debt for a repayment received |
| Ali ko laptop diya hai Monday ko wapis lena hai | Lent laptop with a return date |
| Kal dinner par 4500 kharch hue Ahmed aur Bilal ke sath equally split krdo | Yesterday, Food, choose a group and verify three shares of 1,500 |
| Ahmed se 2 hazar liye aur Bilal ko 500 diye | Two reviews. Clarify why Bilal was paid |
| Ahmed ko 500 nahi 5000 diye | Corrected amount 5,000. Choose the purpose |
| Ali ne abhi tak paise nahi diye | Blocked |

Amounts include 5k, Rs. 5,000, PKR 4500, 1.5 lakh, sawa lakh, dedh lakh, dhai hazar and 2 crore. Currency defaults to the profile or PKR. No currency conversion is performed. Dates include aaj, kal, parson, next Friday, aglay hafte, 3 din baad, 2 haftay baad, mahine ke akhir mein, 15 January and next month. Kal and parson use future direction for a return and past direction for a completed event. Next weekdays mean the next occurrence strictly after today. The date picker shows local day/month/year and 24-hour time. Eid needs manual resolution.

## Persistence and recovery

* Debts and expenses use the existing FirestoreDatabase outbox methods in background mode. Items and repayments extend the same SQLite pending_writes queue. SyncService handles reconnect, resume and periodic retries. Stable document IDs and Firestore transaction existence checks protect replay. Each entry commits independently with the existing activity, summary or group updates.
* People are labels. Accepted friends and previous debts supply suggestions. No friend, member or group is created. Shared expenses require an existing group, matching currency, payer and at least two selected members. Check the displayed shares before saving.
* Repayment matching uses an exact case-insensitive name, currency, direction and positive outstanding balance. The user must select a debt, even for a single match. SQLite reserves at most one pending repayment per debt per account. Firestore verifies the debt identity and remaining amount again in the transaction. A stale or excessive payment is held for review in Smart Entry. Dismiss the rejected request and re-enter it against the current balance. Dashboard balances change after sync. Debt and item reminders use the existing in-app Reminders screen.
* The controller guards repeated taps and identical submissions for two minutes within the running process. This is separate from replay protection. Re-entering the same real-world event after a restart can create another record. Review recent activity and pending records first.

## Voice setup and privacy

On Android, if the network is connected but Groq is unavailable, select **Use Android online speech** and tap the microphone. This lets the system speech provider use its default language and send audio for recognition. The setting starts off each time the assistant opens. Leave it unchecked to request on-device recognition. If Android reports no matching installed language, the app tries the system default.

Run `flutter pub get` and rebuild the native app. Android declares microphone access and recognition service discovery. iOS and macOS include speech and microphone purpose strings. macOS also declares audio input. The local speech adapter requests on-device recognition using the system language (English or Urdu) when the platform has that locale and speech pack. Online voice is sent to Groq only after the authenticated service preflight succeeds. Offline recognition is platform-provided, not bundled; use typed input when local recognition is unavailable. The app retains no audio files. Cancel restores the text before recording.

## Online assistant and local setup

The dark green **AI Assistant** button sits above the original + action. Speech routing is automatic: when a network is available, the app makes an authenticated `/assistantStatus` preflight against Groq before recording. Only if the function is deployed, the API key is accepted and `whisper-large-v3-turbo` is listed does voice go to the transcription endpoint. If preflight or transcription fails, it requests the platform's on-device recognizer and asks the user to repeat the phrase. With no network, it requests on-device recognition using the device's English or Urdu locale when available. It does not bundle Vosk, sherpa-onnx or Whisper models, and does not promise offline recognition on Flutter Web or platforms without a usable local speech pack. Typing remains available everywhere. No OpenRouter dependency is needed.

1. Tap the mic and speak. The assistant captures up to 30 seconds of mono 16 kHz PCM16 in memory. Stop sends it to the assistant server for [Groq Whisper transcription](https://console.groq.com/docs/speech-to-text), which detects the language when supported. The time limit also stops and sends the recording. Cancel before upload to discard. Pausing the app cancels an active recording. The app keeps the returned transcript for comparison during the session. Edits leave the original available. Closing the sheet discards the session.
2. Review runs deterministic parsing first. Only unresolved, incomplete or linked events are sent for [Gemini structured interpretation](https://ai.google.dev/gemini-api/docs/structured-output). Only the current input is sent. Previous drafts, aliases, account records and balances stay outside the model request. Data typed into the current input does travel with that request. A cancelled request may already have reached the provider.
3. Each suggestion must include exact evidence from the input. The server and app check event order, coverage, field types, allowed values and backward references. Dates and amounts are resolved locally. Model disagreement prompts review. Planned or negated events block saving. AI suggestions cannot call database methods. The cache holds up to eight validated responses keyed by the exact text for this sheet, and applies the current local context again on reuse.
4. **New entry or follow-up** starts another turn. A pronoun can refer to one earlier person. After an unsaved Ahmed draft for 500, “Nahi, 500 nahi 5000 diye thay” replaces that draft's amount if the original matches. It cannot rewrite a saved transaction. Multiple prior drafts require an explicit reference. “Us mein se” links the second event to the first and asks for direction. The link is a review aid. A saved repayment still needs an explicitly chosen outstanding debt.
5. After editing a name and saving, choose **Remember** to teach a local alias. It is scoped to the current UID in SQLite version 3. A subsequent matched entry offers **Forget** after saving. SQL migrations preserve the existing pending writes. Personal spending such as “Kal 300 petrol pe aur 500 khanay pe kharch kiye” produces two separate private activity records after sync. Each uses the existing outbox with a stable document ID. This does not change group totals or debt balances.
6. Cloud transcription failures trigger a device-speech fallback that requires the user to repeat the phrase; if the platform or local language pack is unavailable, the error offers typing instead. Gemini failures leave the deterministic offline parse available for review and retry. Connection status is only a network signal, not proof that Groq is reachable. Confidence describes locally identified fields. Generated explanations can be wrong, so review the evidence.

### Run locally on Windows

Use Node 22, Flutter and the existing Firebase authentication setup. Rotate both credentials shared in chat before using them. Never put provider keys in Flutter assets, source files, Dart defines or command-line arguments. The server asks for them through masked prompts unless already supplied in its environment. Use a trusted computer.

From the project directory in PowerShell, run the following commands.

```powershell
flutter pub get
npm.cmd --prefix functions ci
npm.cmd --prefix functions test
.\start-assistant.ps1
```

Leave the server running. It binds to 127.0.0.1 port 5001. It verifies Firebase ID tokens for hisaabmateapp and keeps local rate counters in memory. No Firebase deployment is required. The client still uses its usual authenticated Firebase database. Use a test account for real saves. Groq and Gemini calls require internet access and can incur charges even when running the server locally.

For Android, make sure Flutter points to an installed JDK 17 and the Android SDK contains platforms 34, 36 and 37. The development machine had a stale Android Studio JBR path. Its working JDK was at `C:\Program Files\Java\jdk-17`. Use Android SDK Manager to install missing platforms.

For an Android debug device, use another terminal. USB debugging or an emulator is required. The adb reverse command maps the device loopback port to the development computer. The debug-only Android network configuration permits HTTP for loopback. Use a normal HTTPS deployment for production.

```powershell
& "$env:LOCALAPPDATA\Android\sdk\platform-tools\adb.exe" reverse tcp:5001 tcp:5001
flutter run --dart-define=ASSISTANT_EMULATOR=true
```

The debug flag permits a fixed loopback endpoint only. Without it the assistant uses the project's us-central1 HTTPS endpoints. If those endpoints are unavailable the app falls back to device speech where supported, otherwise typing remains available. A release build always uses HTTPS. Stop the local server with Ctrl+C.

### Deployment instructions for later

No deployment or cloud secret changes were made. Before deploying, check billing, budgets, provider retention and user consent. Use a Firebase CLI login authorized for the intended project. Use [Firebase secret management](https://firebase.google.com/docs/functions/config-env) and supply newly rotated values at the CLI prompts. Run the following from the project root only when ready to deploy.

```powershell
firebase functions:secrets:set GROQ_API_KEY --project hisaabmateapp
firebase functions:secrets:set GEMINI_API_KEY --project hisaabmateapp
firebase deploy --only functions:assistant --project hisaabmateapp
```

All three endpoints require a valid Firebase ID token. Transcription binds the Groq secret; interpretation binds the Gemini secret; status binds Groq. The server limits each account to eight requests per minute and 80 per UTC day across endpoints. Deployed functions use server-owned counters in the top-level _assistantUsage collection. Existing rules must deny client access to those counters. The local runner enforces only the minute limit. Set additional provider quotas and consider App Check before broad distribution. Test authentication, wrong-account access, cancellation, microphone permission denial, reconnects and multi-device repayments in staging.

### File and dependency guide

| File | Responsibility |
| --- | --- |
| lib/services/smart_entry/voice_capture.dart and speech_orchestrator.dart | The record plugin supplies bounded raw audio in memory for Whisper. The orchestrator checks network/provider availability and selects the existing on-device speech adapter when appropriate. |
| lib/services/smart_entry/assistant_api.dart | The http package sends authenticated cancellable requests and validates response sizes. |
| lib/services/smart_entry/financial_context.dart | Session references, corrections, aliases, evidence validation and safe merging with deterministic drafts. |
| lib/controllers/smart_entry_controller.dart and lib/screens/smart_entry_screen.dart | Manage review and capture states, errors, cancellation, caching, explanations and explicit saves. |
| functions/index.js | Node 22 Firebase HTTPS functions, authentication, secret bindings and usage limits. firebase-admin verifies identity and stores counters. firebase-functions exposes the endpoints. |
| functions/providers.js | Creates a WAV container, sends Whisper multipart data, requests Gemini JSON and validates evidence. Uses Node's native fetch with timeouts. |
| functions/local.js and start-assistant.ps1 | Express development adapter and masked credential launcher. Neither is deployed. |
| functions/package.json and package-lock.json | Node dependencies and reproducible resolution. The database-types override retains a Node 22 compatible Firebase utility version. |
| android/settings.gradle.kts and android/app/build.gradle.kts | Android Gradle plugin 9.1.1 meets the installed Flutter minimum. Compile SDK 37 and Java library desugaring support the existing notifications package. |
| firebase.json, functions/.gitignore and android/app/src/debug/res/xml/assistant_network.xml | Isolate the assistant codebase, exclude local artifacts and restrict debug HTTP to loopback. |
| test/assistant_test.dart, test/smart_entry_flow_test.dart and test/smart_entry_outbox_test.dart | Transcript fixtures, consent, relationship checks, retry, cancellation, correction UI and per-user alias isolation. |
| functions/providers.test.js | Mocked provider transport, schema, audio bounds and unauthorized requests. |
| tool/assistant_benchmark.dart and functions/benchmark.js | Evaluate offline intent sequences and optionally measure the paid provider path on consented samples. |

### Evaluation

Run `dart run tool/assistant_benchmark.dart` for a small deterministic diagnostic. This is a curated sample, not a representative accuracy study. On the development PC 15 of 17 intent sequences matched. “I fronted Sara 45 for her trip” and “I covered 100 for groceries” needed clarification. The warm median was 1.046 ms and p95 was 2.985 ms over 340 parses. Five of 17 would request Gemini when opted in. The benchmark ran locally with no API cost.

No live recordings or provider calls were used to obtain those numbers. Word error rate, provider intent accuracy, provider latency and real billed cost remain unmeasured. For an optional provider comparison use an external JSON file containing at most 20 entries. Give each entry a relative path to signed little-endian 16 kHz mono PCM16, the expected transcript, language and ordered intent labels.

```json
[{"file":"sample.pcm","reference":"Ali se 500 udhaar liye","language":"auto","intents":["borrowed"]}]
```

Only with consent to upload those clips and pay for the requests, run `node functions/benchmark.js --send-consented-audio PATH_TO_MANIFEST` in an environment with both server secrets. It measures both providers for each clip, independent of the app's conditional routing. It prints metrics without printing transcripts. The estimates use [Groq's Whisper Turbo rate and 10-second minimum](https://console.groq.com/docs/speech-to-text) and [Gemini 3.1 Flash-Lite text rates](https://ai.google.dev/gemini-api/docs/pricing). Update rates before comparing to invoices. Hosting, storage and network costs are excluded.

## Earlier verification before the intelligent assistant branch

Ran `dart format .` and preserved the pre-existing formatting of unrelated files. `flutter analyze` reported no issues. The full `flutter test` run passed 278 tests, including 205 parser cases and the new assistant, flow and SQLite coverage. All 18 Node tests passed, including a loopback HTTP test with stubbed authentication and provider responses. A local HTTP request without a Firebase token returned 401. The widget harness uses a 350-pixel viewport and an isolated persistence adapter. The SQLite test uses a temporary database. The Android ARM64 Flutter debug bundle compiled with the local assistant flag. APK packaging remains unverified. The offline Gradle build reported a missing Android 34 SDK for cloud_firestore and the Android 36 SDK download was incomplete. No real account, microphone or live Firestore server was exercised.

## Earlier limitations and next steps

Rules cover common wording only. Unrecognized names, item types, compound numbers, code switching and speech errors can need edits. Existing contacts, debts and group members need cached or online snapshots. Splits are equal and repayment method is unspecified. Future work includes additional dialect fixtures, explicit exchange-rate handling, physical-device speech testing and multi-client Firestore emulator tests for races and reconnects. Measure entry time on representative devices before claiming a five-second target.

## Intelligent assistant branch

See [question examples and device checklist](AI_ASSISTANT_TESTING.md),
[SQLite migration and rollback](P0_FUNCTIONAL_TESTING.md) and
[verification results](FINANCE_VALIDATION.md). Supported financial questions
are routed through local records before transaction interpretation.
Personal expenses, budgets, recurring bills and mobile receipt review are
available from **Home → My expenses**.
