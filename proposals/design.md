# HisabMate Design Proposal

**Research snapshot:** 1 December 2026  
**Purpose:** A practical visual and interaction redesign guide for making HisabMate feel trustworthy, distinctive, accessible, and ready to grow as a standalone product.

## 1. Design direction

### Product promise

**Know what is shared, what is owed, and what needs to come back.**

HisabMate should feel like a calm, dependable shared ledger—not a bank, investment app, or a wall of charts. Its strongest design opportunity is to make everyday money between people easy to understand and straightforward to settle.

### Who the first design should serve

Treat these as customer hypotheses to validate, not facts about every user:

1. **Roommates and families** keeping track of household bills and small loans.
2. **Friends travelling or sharing outings** who need simple group expense splitting.
3. **People lending or borrowing belongings** who want a clear return date and record.

Start with the Pakistan/PKR use case already visible in the app, but do not hard-code the visual system or data model to one country. Validate language, currency, and payment habits with real users before expanding.

### Experience principles

- **Trust before decoration:** show where each balance comes from and how it can be corrected.
- **One obvious next step:** prioritize “Add expense,” “Record a debt,” and “Log a return/payment.”
- **Friendly, never shaming:** use neutral, respectful wording for overdue or unsettled items.
- **Useful at a glance:** make amounts, people, due dates, and state easy to scan.
- **Quiet by default:** avoid noisy badges, excessive gradients, unexplained AI, and unnecessary notifications.
- **Works for more people and screens:** support larger text, screen readers, right-to-left layouts, tablets, and keyboard input.

## 2. Current design starting point

This assessment is based on the checked-in Flutter code and supporting project documents:

- [lib/main.dart](../lib/main.dart) initializes Firebase but uses a minimal `MaterialApp` theme.
- [lib/screens/home_screen.dart](../lib/screens/home_screen.dart) has hard-coded greeting, balances, activity examples, and navigation buttons that do not navigate.
- [lib/screens/shared_expenses_screen.dart](../lib/screens/shared_expenses_screen.dart) keeps group members and expenses in local lists, so they do not persist across screen/app restarts.
- [lib/screens/add_expense_screen.dart](../lib/screens/add_expense_screen.dart) supports an equal split only; selected participants can exclude the payer, and there is no category or editable split.
- [lib/database.dart](../lib/database.dart) already contains Firestore operations for profiles, debts, repayments, items, activities, notifications, groups, expenses, and settlements.
- [lib/screens/debt_tracking_screen.dart](../lib/screens/debt_tracking_screen.dart) and [lib/screens/borrowed_items_screen.dart](../lib/screens/borrowed_items_screen.dart) are currently empty.
- [DATABASE_BACKEND_GUIDE.md](../DATABASE_BACKEND_GUIDE.md) describes the backend work, but the current screens are not yet consistently connected to it.

**Design implication:** avoid designing polished screens around fake figures or assuming that a backend method means a user-facing flow is complete. First connect each screen to real data, then design its loading, empty, error, offline, and populated states.

## 3. Recommended visual identity

Use a recognizable, restrained identity rather than relying on generic finance-app green.

### Color and contrast

Proposed starting palette (validate contrast before implementation):

| Role | Starting value | Use |
|---|---|---|
| Brand evergreen | `#146B57` | Primary actions, selected navigation, key identity |
| Deep ink | `#172B26` | Primary text and dark surfaces |
| Warm canvas | `#F6F7F4` | Main light background |
| Surface | `#FFFFFF` | Forms, sheets, and content cards |
| Receivable | `#276B52` | Positive balance with a label/icon |
| Payable | `#9B3F42` | Amount due with a label/icon |
| Attention | `#8A5A12` | Due soon and unresolved items |

Do not communicate debt direction or state by color alone. Pair color with text and a recognizable icon. Check text and control contrast in light and dark themes; do not assume the proposed hex values pass contrast requirements without testing.

### Type, shape, and surfaces

- Use the platform system font initially. Establish a clear scale for page title, section title, body, labels, and tabular amounts.
- Use tabular numerals for money where available; align totals consistently.
- Use a small, consistent radius scale (for example 12/16/24 dp), not a different roundness on every component.
- Prefer flat surfaces, subtle dividers, and restrained elevation. Reserve strong color for the primary action and important state.
- Make icons consistent in stroke/weight and always provide text or semantics for meaningful actions.
- Define reusable theme tokens in one place. Avoid screen-specific green values, arbitrary inline styles, and dependency on an unknown widget package API.

## 4. Information architecture

Use four persistent destinations with one prominent create action:

1. **Home** — personal overview, immediate tasks, and recent activity.
2. **Ledger** — debts and repayments, searchable and filterable.
3. **Groups** — shared expenses, member balances, and settlement suggestions.
4. **Profile** — preferences, privacy, help, exports, and sign-out.

Use a central “+” action that opens a labelled action sheet: **Add expense**, **Record money lent/borrowed**, or **Track an item**. Put notifications in a clearly labelled inbox entry rather than an unexplained bell icon.

Keep the bottom bar to four destinations on phones. On wide layouts, use a navigation rail and a constrained content width instead of stretching phone cards across a desktop-sized window. This follows Flutter's current distinction between responsive fit and adaptive usability ([Flutter adaptive and responsive design](https://docs.flutter.dev/ui/adaptive-responsive)).

## 5. Screen-by-screen redesign

### Home: answer “what needs my attention?”

1. Header: actual profile name when available, a short supportive greeting, and a labelled notification/inbox action.
2. Main balance panel: **To receive**, **To pay**, and **Net** with selected date range/currency. Provide a hide-amount privacy toggle.
3. A compact “Needs attention” section: due soon, overdue, pending settlement, and items to return. Omit the section when empty rather than showing alarming zero-state cards.
4. Quick actions: add expense, record debt, track item.
5. Recent activity: real, chronological entries with person/group, short description, amount, and an accessible state label.
6. First-use state: one clear explanation and a single action; never show sample transactions as though they are real.

Amounts should open a breakdown that explains the records included. Provide refresh and visible stale/offline status where relevant.

### Ledger: make records easy to verify

- A summary of amounts owed to the user and by the user.
- Search by person/title and filters for active, settled, lent, borrowed, and due date.
- Each record displays original amount, paid amount, remaining amount, due date, and participant.
- Record repayment via a confirmation form; show the balance before and after and preserve an itemized history.
- Support corrections with a clear audit trail rather than quietly rewriting history.
- Design deliberate loading, no-results, permission, and offline-pending states.

### Groups: explain the math before suggesting payment

- Group list with understandable status and last activity.
- Group detail: members, expense feed, each person's net balance, and a plain-language explanation of the calculation.
- Add expense: amount, payer, participants, split type, category, date, and optional note/receipt.
- Split types: equal, exact amounts, percentages, and weighted shares. Validate totals before saving; make rounding adjustments visible.
- “Suggested settlement” is a suggestion, not a transfer. Let members review, share, and record a payment made elsewhere.
- Invitation flow must explain what invitees can see and let the owner manage/remove members.

### Items: lending without awkwardness

- Separate **I lent** and **I borrowed** filters.
- Item row shows name, person, date, due date, and status.
- Give a calm, private reminder option that users control.
- “Mark returned” asks for confirmation, then moves the record into history; accidental actions can be undone where safe.
- Do not use punitive red as the default overdue design. Use neutral language and a distinct attention state.

### Add/edit forms: reduce mistakes

- Group related fields and keep primary action visible when the keyboard is open.
- Show currency and decimal formatting consistently.
- Show inline errors next to the relevant field, not only in a transient toast.
- Confirm destructive changes and display a clear result after saving.
- For a group split, provide a continuously updated participant summary and make any remainder/rounding adjustment explicit.
- Use selectable semantic controls and visible focus; do not make a whole card the only way to reach an action.

### Profile and trust controls

- Currency, language, theme, notification schedule, and privacy preferences.
- Export and delete-account/data flows, with clear consequence and confirmation text.
- Privacy explanation in plain language: what is stored, who can see shared group data, and what happens to receipt images.
- Biometric app lock may be offered as a convenience, but do not describe it as a replacement for server authorization or data encryption.

## 6. Implementation guide

### Phase A — Observe and map (about 1 week)

1. Walk through sign-up, login, home, group expense, debt, and item flows on a real phone.
2. List every visible element as real, placeholder, or non-functional.
3. Conduct short usability sessions with target users; ask them to add an expense, explain a balance, and find an overdue item without coaching.
4. Record task success, confusion points, and terminology; use that evidence to finalize information architecture.

### Phase B — Establish the design system (about 1–2 weeks)

1. Create centralized `ThemeData` and semantic color/type/spacing tokens.
2. Build reusable buttons, text fields, amount rows, status chips, cards, empty states, and confirmation sheets.
3. Define light/dark modes and test large text, display scaling, and contrast.
4. Replace literal screen styling incrementally, beginning with Home and one complete workflow.

### Phase C — Complete the core screens (about 2–4 weeks)

1. Wire screens to the existing `Database` APIs and authenticated user.
2. Make bottom navigation functional and preserve tab state.
3. Replace sample dashboard data with real database summaries and activity.
4. Implement debt and item list/detail forms, including empty/error/loading states.
5. Connect shared expenses to persisted groups and expenses; do not claim a save succeeded before the database confirms it.

### Phase D — Validate polish and accessibility (continuous)

- Test small phones, large text, landscape, tablets, and web/desktop if those platforms are supported.
- Verify screen-reader names, reading order, visible focus, touch target size, keyboard navigation, and contrast. Use [WCAG 2.2](https://www.w3.org/TR/WCAG22/) as a useful testable baseline, alongside native platform conventions.
- Follow [Apple's Human Interface Guidelines](https://developer.apple.com/design/human-interface-guidelines/) for iOS platform fit; do not simply copy Android navigation conventions to every platform.
- Add widget tests for navigation and form validation, plus integration tests for one complete expense, repayment, and item-return flow.
- Run usability testing again after the redesign; visual preference alone is not evidence that the flow is clearer.

Flutter's official architecture guidance recommends intentional separation that improves maintainability and testability ([Flutter app architecture](https://docs.flutter.dev/app-architecture)). Keep widget composition in screens, business rules in testable domain/service code, and reads/writes behind repositories or the existing database boundary.

## 7. Motion, responsive behavior, and states

- Use brief transitions to confirm navigation or completion; avoid decorative animation that delays money-entry tasks.
- Support reduced-motion preferences and avoid flashing effects.
- Establish breakpoints from available width and content needs, not device brand/model assumptions.
- On narrow windows, keep phone navigation and stacked cards. On larger windows, use a rail, wider tables/lists, and a two-column detail view where it helps.
- Define a shared vocabulary for **loading**, **offline**, **pending sync**, **saved**, **failed**, **empty**, and **permission denied**.
- If an offline write is not yet confirmed by the server, label it pending instead of implying it is fully settled.

## 8. Success measures

Set baselines before redesign. Then measure:

- Percentage of first-time users who create a valid first expense/debt/item without help.
- Time and error rate to add an expense and record a partial repayment.
- Percentage of users who can correctly explain a displayed balance.
- Successful task completion with screen reader and enlarged text.
- Crash-free sessions and failed/duplicate transaction rates.
- Qualitative trust feedback and return usage, segmented by cohort.

Do not optimize for time spent in the app. A successful ledger helps people finish the task and leave.

## 9. Research sources

- [Flutter: Adaptive and responsive design](https://docs.flutter.dev/ui/adaptive-responsive) — layouts should both fit available space and remain usable with the available input method.
- [Flutter: App architecture](https://docs.flutter.dev/app-architecture) — architecture guidance for maintainable, testable Flutter apps.
- [Material Design 3](https://m3.material.io/) — component and design-system reference for the Flutter app's Android-oriented surfaces.
- [Apple Human Interface Guidelines](https://developer.apple.com/design/human-interface-guidelines/) — platform accessibility, layout, color, typography, and interaction guidance.
- [W3C WCAG 2.2](https://www.w3.org/TR/WCAG22/) — current W3C accessibility recommendation and testable success criteria.
- [Google Play User Data policy](https://support.google.com/googleplay/android-developer/answer/10144311) — user data transparency, handling, consent, and account/data deletion considerations for distribution.

