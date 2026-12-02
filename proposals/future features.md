# HisabMate: Future Features and Standalone Product Proposal

**Research snapshot:** 1 December 2026  
**Planning horizon:** The next 12 months after approval  
**Purpose:** Identify a focused, buildable product direction—not a checklist of features to ship all at once.

## 1. Executive recommendation

Position HisabMate as a **shared money and belongings ledger for the people you live with, travel with, and trust**.

The product should help users answer three questions reliably:

1. **What happened?** A clear record of shared expenses, loans, repayments, and lent items.
2. **Where do we stand?** An understandable balance with a traceable calculation.
3. **What can I do next?** A low-friction way to settle, remind, or record a return.

Do not try to become a digital bank, payments processor, credit scorer, or generic AI finance adviser in year one. The differentiator is reliable coordination and a calm social experience—not collecting more financial data than necessary.

### Positioning hypothesis

> **HisabMate keeps the shared-life ledger simple: expenses, IOUs, repayments, and borrowed things—clear for everyone involved.**

This is a product hypothesis, not a verified market-size claim. Before expanding beyond the current PKR-oriented experience, interview prospective users and test whether the same need and language apply to each target market.

## 2. What the current project already has—and what still needs product work

The repository includes Firebase Authentication and a [lib/database.dart](../lib/database.dart) data layer with methods for user profiles, contacts, debts, repayments, borrowed items, activity, notifications, groups, group expenses, and settlements. [DATABASE_BACKEND_GUIDE.md](../DATABASE_BACKEND_GUIDE.md) and [DATABASE_SCHEMA.md](../DATABASE_SCHEMA.md) describe this foundation.

However, a backend method is not the same as a complete customer-facing feature:

- [lib/screens/home_screen.dart](../lib/screens/home_screen.dart) currently uses sample greeting, balance, and activity data; its bottom navigation buttons are no-ops.
- [lib/screens/shared_expenses_screen.dart](../lib/screens/shared_expenses_screen.dart) currently holds members and expenses in memory instead of connecting them to the group database APIs.
- [lib/screens/add_expense_screen.dart](../lib/screens/add_expense_screen.dart) only supports equal splits and returns data to the in-memory screen.
- [lib/screens/debt_tracking_screen.dart](../lib/screens/debt_tracking_screen.dart) and [lib/screens/borrowed_items_screen.dart](../lib/screens/borrowed_items_screen.dart) are empty.
- Current sign-in flows provide a useful starting point, but do not by themselves establish complete onboarding, invitations, privacy controls, or account deletion.

**Important:** the older [FEATURES_AND_UI_ROADMAP.md](../FEATURES_AND_UI_ROADMAP.md) describes some UI/backend status differently. Reconcile that document against the current source before treating its completion claims as current.

## 3. Feature strategy: build trust and reliability before novelty

### Tier 1 — Core product (must work before launch)

#### A. Persistent personal ledger

**User benefit:** debts, repayments, and items remain available after closing the app or changing devices.

**How to build:**

- Connect debt and item forms/lists to the existing database methods and authenticated UID.
- Use typed models and repository boundaries rather than passing unvalidated `Map<String, dynamic>` values throughout the UI.
- Define validation rules once: positive amounts, valid direction/status, due-date rules, and allowable repayment amount.
- Persist a complete repayment history and make corrections auditable.
- Provide loading, empty, error, and stale/offline states. Never silently replace a failed load with zero totals.

#### B. Shared groups that work across people/devices

**User benefit:** a group member can see the same expenses and understand how balances were calculated.

**How to build:**

- Turn the in-memory member and expense flow into create/join/leave group, invite, participant, expense, and settlement flows using the existing Firestore group methods.
- Use stable member IDs/UIDs for real accounts; display names alone are not safe identity keys.
- Add role/membership checks for every group read and write. Invite tokens should be unguessable, revocable, time-bounded, and limited to the intended action.
- Explain the difference between a suggested settlement and an actual money transfer. Initially record an off-app payment; do not imply that HisabMate moved money.
- Test security rules with both authorized and unauthorized users. Firebase notes that every mobile/web request is evaluated against Firestore Security Rules ([Firestore Security Rules](https://firebase.google.com/docs/firestore/security/get-started)).

#### C. Fair and flexible expense splitting

**User benefit:** expenses can reflect real arrangements, not only equal shares.

**First release:** equal, exact amount, and percentage splits. Add weighted shares only when user research shows demand.

**How to build:**

- Keep split computation in a pure, unit-tested domain function.
- Validate that participant shares sum to the total; show the user how any smallest-unit rounding remainder is assigned.
- Store monetary values as integer minor units with an explicit ISO currency code, not binary floating-point values. Format for display using locale/currency rules.
- Handle payer participation explicitly and explain whether the payer is included in the split.
- Recalculate group balances from the canonical expense/settlement records or through a tested, idempotent server-side projection; avoid drifting totals from multiple client-side increments.

#### D. Clear settlement and repayment workflow

**User benefit:** both sides can see what has been paid and what remains.

**How to build:**

- Preserve the existing transaction-based repayment path in [lib/database.dart](../lib/database.dart); test concurrent/duplicate submission and overpayment.
- Give every write an idempotency key or equivalent deduplication strategy so retries do not create duplicate financial records.
- Show a confirmation summary before recording payment and a receipt/history afterward.
- For groups, show a simple “who pays whom and why” explanation plus a shareable suggestion.
- Separate **suggested**, **recorded**, and **verified** states. Do not label an off-platform transfer as verified unless both parties confirm it or a payment provider supplies that confirmation.

#### E. Helpful borrowed/lent item tracking

**User benefit:** track a physical item, person, and expected return date.

**How to build:**

- Add, edit, return, and archive flows backed by the existing item collection.
- Offer optional, user-controlled reminders with quiet hours and snooze.
- Keep personal reminders private unless explicitly shared with group members.

### Tier 2 — Retention and daily usefulness (after core reliability)

#### F. Offline-aware capture and synchronization

**User benefit:** add a record when connectivity is unreliable and see when it has synced.

**How to build:**

- Firestore supports cached reads/writes on supported mobile platforms, with changes synchronized on reconnect; multiple writes to the same document use last-write-wins behavior ([Firestore offline persistence](https://firebase.google.com/docs/firestore/manage-data/enable-offline)).
- This built-in cache is a helpful start, not a complete conflict-resolution/product guarantee. Give records a visible pending-sync state and test airplane-mode, restart, retry, and multi-device conflicts.
- For critical money actions, do not claim a repayment/settlement is committed until the server confirms the transaction. Queue safe drafts or expense captures locally if necessary; replay with idempotency protection.
- If a separate local database is introduced, put it behind repositories as the source for UI reads and writes, following Flutter's [offline-first architecture guidance](https://docs.flutter.dev/app-architecture/design-patterns/offline-first). Choose a maintained storage package after a small platform and migration proof-of-concept; do not add a second database without a concrete need.

#### G. Search, filters, and useful activity history

**User benefit:** find “electricity,” “Ali,” or an old trip without scrolling through everything.

**How to build:** index by owner/group, timestamp, status, and category where query patterns require it; add pagination and date range filters. Keep a chronological activity trail that says what changed and by whom, without exposing unrelated private records.

#### H. User-controlled reminders

**User benefit:** a gentle prompt before a due date or expected item return.

**How to build:** preference-controlled reminders, per-record opt-in, configurable quiet hours, snooze, and deduplication. Use local notifications for device-specific reminders and/or a server scheduler for cross-device reminders, based on the required behavior. Test time zones and daylight-saving transitions.

#### I. Export and respectful sharing

**User benefit:** share a clear request or keep a copy of personal records.

**How to build:** use the platform share sheet for a minimal plain-text settlement summary and generate CSV/PDF export from records the user is authorized to access. Preview before sharing, avoid including more personal data than needed, and clearly label exports as user-generated records rather than bank statements.

### Tier 3 — Differentiation experiments (validate before committing)

#### J. Receipt capture with on-device text recognition

**User benefit:** take a bill photo, review suggested details, and avoid retyping.

**How to build:**

1. Take/select an image only after user action.
2. Run on-device OCR and extract candidate merchant/date/total values.
3. Show editable suggestions with a confidence cue; never silently book a transaction.
4. Let the user discard the image and extracted text.
5. Ask explicit consent before any receipt or extracted data is uploaded or used for cloud AI.

Google ML Kit Text Recognition v2 supports text blocks, lines, and scripts including Latin and Devanagari, and names receipts as a data-entry use case ([ML Kit Text Recognition v2](https://developers.google.com/ml-kit/vision/text-recognition/v2)). OCR is not guaranteed to understand local receipt layouts, currency, discounts, or totals correctly; measure correction rates before promoting the feature.

#### K. Monthly insights, not an intimidating “AI coach”

**User benefit:** understand spending patterns without presenting the app as a financial adviser.

**First version:** deterministic, explainable summaries such as “Dining was 18% higher than last month,” with date range and underlying records accessible.

**Possible later experiment:** a user-invoked assistant that answers questions about their own ledger, cites the records/date range it used, can be corrected, and never initiates a payment or changes a record. Keep it optional and off by default until privacy, cost, accuracy, and user demand are proven.

**Privacy condition:** financial records are sensitive. Minimize data collection, disclose processing and third-party SDK use, and obtain meaningful consent before sending any ledger or receipt content to an external AI service. Google Play's [User Data policy](https://support.google.com/googleplay/android-developer/answer/10144311) makes developers responsible for disclosures and data handling, including third-party AI integrations.

#### L. Localization and multi-currency support

**User benefit:** use familiar language, number formatting, and currency.

**How to build:** localize interface strings, support Urdu and right-to-left layout, and test mixed-script names and numbers. Store each group's currency. If a group has expenses in multiple currencies, record the original amount/currency and a user-confirmed conversion rate/date; never silently change historical records based on today's rate.

#### M. Privacy and abuse protections

**User benefit:** know who can see shared financial details and control their data.

**How to build:**

- Apply least-privilege Firestore rules and test group membership changes, deleted members, invite expiry, and unauthorized access.
- Evaluate Firebase App Check to reduce abuse by unauthorized clients; Firebase explicitly notes it is complementary to Authentication and does not eliminate all abuse ([Firebase App Check](https://firebase.google.com/docs/app-check)).
- Provide privacy policy, account deletion, data export, notification controls, and a clear retention/deletion policy.
- Keep analytics minimal and avoid logging names, exact amounts, receipt contents, or tokens.
- Assess platform-specific legal and payment obligations before handling actual transfers, account linking, credit assessment, or financial advice.

## 4. Architecture that makes the product maintainable

Continue with Flutter and Firebase while the product is early; focus on reliable boundaries rather than switching stacks preemptively.

```text
Flutter screens and view state
          |
Use cases / pure business rules
          |
Repositories (single app-facing data boundary)
       /          \
Local cache     Firebase adapters
                Auth + Firestore
                trusted server functions when needed
```

Recommended implementation sequence:

1. Keep widgets focused on display and input; move split math, validation, and balance calculation into tested functions.
2. Add typed domain models and repositories around the existing `Database` API; migrate screen-by-screen.
3. Use server-enforced Firestore security rules for authorization and validation; client-side checks improve UX but are not a security boundary.
4. Keep server-only or scheduled logic in Cloud Functions when the operation needs trusted execution, cross-user coordination, or scheduled delivery. Firebase documents Cloud Functions for event-, HTTPS-, and scheduler-triggered backend work ([Cloud Functions](https://firebase.google.com/docs/functions)).
5. Add Firestore rules tests and integration tests using the Firebase Emulator Suite before production data migration.
6. Add monitoring for failed writes, sync delays, duplicated submissions, and rule denials without logging sensitive payloads.

### Data integrity rules to decide before implementation

- Canonical currency and minor-unit representation.
- Whether a payer is included among expense participants.
- How ties/remainder cents are assigned in splits.
- What counts as a settled debt or confirmed group payment.
- Whether a record can be edited/deleted after repayment; keep an audit history.
- Group ownership, roles, invite behavior, and what removed members retain access to.
- Offline semantics for drafts versus committed money events.

Write these as testable rules before changing Firestore document formats. Back up/export and plan any migration; do not silently change existing users' data shape.

## 5. Twelve-month delivery plan

Timing is indicative for a small team and should be adjusted after a technical spike and user validation. Ship coherent increments, not all features in one release.

| Timing | Outcome | Scope and exit condition |
|---|---|---|
| **Months 0–2: Make the core real** | Trustworthy first release | Real dashboard data; persisted personal debts, repayments, and items; group screen connected to Firestore; usable navigation; validation, error states, rules tests, and account/privacy basics. Exit when representative users complete core tasks without sample data or duplicate writes. |
| **Months 3–4: Make sharing work** | Cross-device group ledger | Stable member identity, group invite/join/remove, flexible splits, balance explanation, settlement suggestions, audit/history, and tested access control. Exit when two accounts can complete a group expense and independently see the same correct result. |
| **Months 5–6: Make it dependable** | Offline-aware, searchable, inclusive product | Pending sync and retry UX; test network loss/reconnect; search/filter; user-controlled reminders; Urdu/RTL and larger text pass; exports and account deletion are documented and testable. |
| **Months 7–9: Add low-risk delight** | Less manual entry | Pilot receipt OCR with confirmation and on-device processing; add deterministic insights and activity filters. Ship only if user trials show acceptable correction rates and repeat use. |
| **Months 10–12: Validate growth and revenue** | Standalone product fit | Test household/trip onboarding, invitation loop, pricing interviews, and an opt-in paid tier. Consider multi-currency/AI only if evidence, privacy review, and support readiness justify it. |

## 6. Market and business model

### Initial customer focus

Start by testing three narrow use cases separately: shared household expenses, small-group trips/outings, and personal IOUs/items. Pick one primary use case from interviews and observed task success; avoid marketing to “everyone who uses money.”

### Potential revenue, in order of low risk

1. **Free core:** personal records, basic groups, normal expense splits, and manual settlement tracking.
2. **Optional Pro:** larger group limits, advanced exports, receipt history, recurring templates, and richer reports.
3. **Later household/team plan:** shared administration for a household or small community, only if interviews validate the need.

Do not monetize by selling personal financial data or injecting ads into sensitive transaction screens. Validate pricing with interviews and a small landing-page/waitlist experiment before building billing. Clearly distinguish product subscription from any financial service; do not charge transaction fees if no payment service is actually provided.

### Standalone-product checklist

- Distinct app identity, onboarding, app-store screenshots, and a plain-language “who it is for.”
- Support contact and help content for split mistakes, duplicate payments, account recovery, and data removal.
- Published privacy policy and data-retention practices that match actual SDK/data flows.
- Crash/error monitoring and a release rollback plan.
- Accessibility and localization review.
- Terms that clarify HisabMate records and suggests; it does not verify cash or off-app transfers.
- Pricing and support costs validated before committing to recurring cloud/OCR/AI costs.

## 7. Product metrics and experiments

Establish a baseline before setting numerical targets. Measure by cohort and use case:

- **Activation:** user creates their first real record or creates/joins a group.
- **Core task success:** expense saved, split understood, repayment correctly recorded, item returned.
- **Collaboration:** invite accepted; both sides open the same shared record.
- **Outcome:** share of debts/groups that reach a recorded settlement; time to resolve.
- **Reliability:** failed/duplicate writes, sync delay, stale dashboard, crash-free sessions.
- **Trust:** balance comprehension, correction rate, support contacts, privacy-setting use.
- **Retention:** meaningful ledger action in later weeks—not session duration.
- **Business:** paid conversion, cancellation, support cost, and infrastructure cost per active group.

Use small, consented usability tests and feature flags. If receipt OCR is frequently corrected, if an AI summary is not trusted, or if invitations do not lead to shared records, improve the underlying flow rather than adding more novelty.

## 8. Risks and explicit non-goals for year one

| Risk | Mitigation |
|---|---|
| Users assume a suggested/recorded settlement is an actual transfer | Distinguish suggestion, user-recorded payment, and externally verified payment in wording and state. |
| Inconsistent balances from rounding or concurrent writes | Integer minor units, pure split tests, idempotency, server transactions/projections, and balance reconciliation. |
| An invite exposes a group's private financial history | Least privilege, expiring/revocable invites, rule tests, and clear membership controls. |
| Offline writes appear settled when the backend has not accepted them | Separate pending and confirmed states; test restart/retry/conflict behavior. |
| OCR or AI creates confident-looking wrong financial data | Human confirmation, source transparency, edit/discard, opt-in processing, measured error rates. |
| Too many features create a confusing product | Keep the core promise and quarterly exit criteria; defer weakly validated features. |
| Financial regulation/support burden from expanding scope | No bank linking, credit scoring, money movement, or financial advice until separately researched and legally reviewed. |

## 9. Research basis and source notes

The technology recommendations below are based on current official documentation accessed for this proposal. They explain technical feasibility, not product-market demand; demand must be validated with users.

- [Flutter app architecture](https://docs.flutter.dev/app-architecture) — maintainability, testability, and app structure.
- [Flutter offline-first support](https://docs.flutter.dev/app-architecture/design-patterns/offline-first) — repository boundary and combining local/remote data.
- [Firestore offline persistence](https://firebase.google.com/docs/firestore/manage-data/enable-offline) — mobile cache and synchronization behavior, including last-write-wins caveat.
- [Firestore Security Rules](https://firebase.google.com/docs/firestore/security/get-started) — authorization and validation of client requests.
- [Firebase App Check](https://firebase.google.com/docs/app-check) — app/device attestation as an abuse-reduction layer, complementary to Authentication.
- [Cloud Functions for Firebase](https://firebase.google.com/docs/functions) — trusted event/HTTP/scheduled backend work.
- [ML Kit Text Recognition v2](https://developers.google.com/ml-kit/vision/text-recognition/v2) — on-device-capable OCR building blocks and supported scripts.
- [Google Play User Data policy](https://support.google.com/googleplay/android-developer/answer/10144311) — transparency, consent, SDK responsibility, and sensitive data requirements.
- [W3C WCAG 2.2](https://www.w3.org/TR/WCAG22/) — accessibility baseline for measurable experience checks.

