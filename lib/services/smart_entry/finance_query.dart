import '../../models/borrowed_item_model.dart';
import '../../models/debt_model.dart';
import '../../models/group_model.dart';
import '../money.dart';
import '../ledger.dart';

enum AssistantIntent { query, createDraft, clarify, unsupported }

enum FinanceQuestionKind {
  owedToMe,
  iOwe,
  overdue,
  dueSoon,
  items,
  groups,
  sync,
  spending,
  budgets,
  bills,
  schema,
  clarify,
  unsupported,
}

class FinanceQuestion {
  const FinanceQuestion(
    this.kind, {
    this.person,
    this.itemDirection,
    this.contact,
    this.currency,
    this.period = Period.month,
    this.previousPeriod = false,
  });
  final FinanceQuestionKind kind;
  final Period period;
  final bool previousPeriod;
  Window window(DateTime now) {
    final current = Window.at(now, period);
    final d = current.start;
    return previousPeriod
        ? Window.at(DateTime(d.year, d.month, d.day - 1), period)
        : current;
  }

  final String? person;
  final String? itemDirection, contact, currency;
  FinanceQuestion forContact(String value) =>
      FinanceQuestion(kind, person: person, contact: value, currency: currency);
}

class FinanceAnswer {
  const FinanceAnswer(this.title, this.lines, {this.choices = const []});
  final List<String> choices;
  final String title;
  final List<String> lines;
}

/// Strict, offline read-only intents. A question never becomes a write draft.
/// Unknown questions are not passed to the transaction classifier.
class FinanceQuery {
  static final _punctuation = RegExp(r'[?؟.!]+$');
  static final _space = RegExp(r'\s+');
  static final _currencySuffix = RegExp(
    r' (?:in |mein )?(rs|rupees|pkr|usd|dollars|eur|euros|gbp|روپے)$',
  );
  static final _ambiguous = RegExp(
    r'^(?:balance|my balance|debts|udhar|due soon|due next \d+ days|کتنا قرض)$',
  );
  static final _invalidName = RegExp(
    r'\b(and|or|yesterday|tomorrow|today|last|next|in|for|on|this)\b',
  );
  static final _followUp = RegExp(
    '^(?:what about|aur|and|اور) $_name\$',
    unicode: true,
  );
  static final _questionWords = RegExp(
    r'(?:^| )(?:kitne|kitna|kitni|kya|کتنے|کتنا|کتنی|کیا|how much|who owes|how many|when is|what about)(?: |$)|^(?:please )?(?:show|list|tell me|check|find|give me a summary|calculate|search|display|summarize|will|would|was|were|have i)\b',
  );
  static final _urduQuestion = RegExp(r'^(?:کیا|کتنے|کتنا|کون|کس|کیسے)(?: |$)');
  static final _questionStart = RegExp(
    r'^(?:who|what|how|when|where|why|which|can|could|should|do|does|did|is|are|kitna|kitne|kitni|kya|kaun|kis)\b',
  );
  static final _currencyCode = RegExp(r'^[A-Z]{3}$');
  static String _clean(String text) => text
      .trim()
      .toLowerCase()
      .replaceAll(_punctuation, '')
      .replaceAll(_space, ' ')
      .trim();

  static const _name = r"([a-zà-ÿء-ی][a-zà-ÿء-ی .'-]{0,59})";
  static const _patterns = <FinanceQuestionKind, List<String>>{
    FinanceQuestionKind.budgets: [
      r'(?:(?:show|list|what are) )?(?:my )?budgets?',
      r'(?:mera|mere) budgets?(?: dikhao)?',
    ],
    FinanceQuestionKind.bills: [
      r'(?:(?:show|list|what are) )?(?:my )?(?:recurring |upcoming )?bills',
      r'mere bills(?: dikhao)?',
    ],
    FinanceQuestionKind.schema: [
      r'(?:(?:show|show me|describe|what is|list) )?(?:the |my )?(?:database |db |firestore |sqlite )?(?:schema|tables|collections)(?: dikhao)?',
      r'database ka schema(?: dikhao)?',
    ],
    FinanceQuestionKind.owedToMe: [
      r'(?:kitne (?:paise|pese) (?:mujhe |mere )?(?:milne|lene)|(?:mere|mujhe) kitne (?:paise|pese) (?:milne|lene))(?: hai| hain| he| hen)?',
      r'how much (?:is owed to me|money is owed to me|do i have to receive)',
      r'who owes me(?: money)?',
      r'(?:show |list )?(?:my )?receivables',
      r'what am i owed',
      '$_name owes me how much',
      '$_name نے (?:مجھے )?کتنے پیسے دینے ہیں',
      r'how much (?:am i owed|do people owe me)',
      r'(?:mujhe|mere) kitne (?:paise|pese) (?:milne|lene) hain',
      r'kis ne mujhe paise dene hain',
      r'مجھے کس نے پیسے دینے ہیں',
      r'مجھے کتنے پیسے لینے ہیں',
      'how much does $_name owe me',
      '$_name ne (?:mujhe )?kitne (?:paise|pese) dene hain',
    ],
    FinanceQuestionKind.iOwe: [
      'mujhe $_name ko kitn(?:a|e)(?: paise| pese)? (?:dene|dena|wapas karne) (?:hai|hain|he|hen)',
      r'(?:mere|mera) (?:total )?(?:debt|debts|qarz|karz|udhar|udhaar)(?: batao| dikhao)?',
      r'(?:(?:please |mujhe |batao |total |mera |abhi )*)(?:(?:mere|mujh) (?:pr|par|pe|per) )?(?:kitna |kitna total |total kitna )?(?:debt|qarz|qarza|karz|karza|udhaar|udhar)(?: baqi| baki| remaining)?(?: hai| he| ha| h| hai abhi)?(?: (?:mere|mujh) (?:pr|par|pe|per))?(?: hai| he| ha| h)?(?: batao)?',
      r'(?:mera |mere )(?:total )?(?:debt|qarz|qarza|karz|karza|udhaar|udhar) kitna(?: hai| he| h| ha)?',
      r'(?:what is |show |show me )?my (?:total |outstanding )?(?:debt|debts|debt balance)',
      r'how much (?:debt do i have|money do i owe|do i owe in total|do i still owe|do i owe overall|do i owe right now)',
      r'(?:مجھ|میرے) (?:پر|پہ) کتنا (?:قرض|ادھار) ہے',
      r'(?:मेरे|मुझ) (?:पर|पे) कितना (?:कर्ज|कर्ज़|उधार|डेट|डेब्ट) है',
      r'who do i owe(?: money)?',
      r'(?:show |list )?(?:my )?payables',
      'مجھے $_name کو کتنے پیسے دینے ہیں',
      r'how much do i owe',
      r'mujhe kitne (?:paise|pese) dene hain',
      r'mera kitna udhar hai',
      r'مجھے کتنے پیسے دینے ہیں',
      'how much do i owe $_name',
      'mujhe $_name ko kitne (?:paise|pese) dene hain',
    ],
    FinanceQuestionKind.overdue: [
      r'(?:show )?(?:my )?overdue (?:debts|loans)',
      r'what is overdue',
      r'کون سے قرض واجب الادا ہیں',
    ],
    FinanceQuestionKind.dueSoon: [
      r'(?:show )?(?:my )?(?:debts )?due (?:in the )?next 7 days',
      r'aglay 7 din',
      r'اگلے 7 دن',
      r'what is due (?:in the )?next 7 days',
    ],
    FinanceQuestionKind.items: [
      r'(?:show |list )?(?:my )?(?:borrowed and lent |borrowed |lent )?items',
      r'what items are outstanding',
    ],
    FinanceQuestionKind.groups: [
      r'(?:show |list )?(?:my )?groups',
      r'mere groups',
      r'میرے گروپ',
      r'group (?:overview|expenses)',
    ],
    FinanceQuestionKind.sync: [
      r'(?:show )?(?:my )?pending (?:sync|writes|transactions)',
      r'what is pending sync',
    ],
  };

  static final _rules = _patterns.map(
    (kind, patterns) => MapEntry(kind, [
      for (final pattern in patterns) RegExp('^$pattern\$', unicode: true),
    ]),
  );
  static final _spending = RegExp(
    r'^(?:(?:how much (?:did i spend|have i spent)|(?:show |list )?(?:my )?(?:spending|expenses)(?: for)?) (today|yesterday|(?:this|last) (?:week|month))|(aaj|kal|is hafte|is mahine|pichle hafte|pichle mahine|آج|کل|اس مہینے|پچھلے مہینے|आज|इस महीने|पिछले महीने) (?:(?:maine|main ne|mera|میں نے|मैंने) )?(?:kitna kharch(?:a)?(?: kiya| hua)?|kharcha|کتنا خرچ کیا|कितना खर्च किया))$',
  );
  static FinanceQuestion? parse(String raw, {FinanceQuestion? previous}) {
    final s = _clean(raw)
        .replaceAll('paisay', 'paise')
        .replaceAll('۷', '7')
        .replaceAll(RegExp(r'\bkitn[ae]y?\b(?= debt)'), 'kitna');
    final spending = _spending.firstMatch(s);
    if (spending != null) {
      final when = spending[1] ?? spending[2]!;
      return FinanceQuestion(
        FinanceQuestionKind.spending,
        period: when.endsWith('week') || when.endsWith('hafte')
            ? Period.week
            : [
                'today',
                'yesterday',
                'aaj',
                'kal',
                'آج',
                'کل',
                'आज',
              ].contains(when)
            ? Period.day
            : Period.month,
        previousPeriod: RegExp(
          r'^(last |yesterday|kal|pichle |کل|پچھلے |पिछले )',
        ).hasMatch(when),
      );
    }
    final filter = _currencySuffix.firstMatch(s);
    if (filter != null) {
      final head = s.substring(0, filter.start);
      final q = parse(head, previous: previous);
      if (q?.currency != null &&
          !head.startsWith('what about') &&
          head != 'same person') {
        return const FinanceQuestion(FinanceQuestionKind.clarify);
      }
      if (q != null &&
          [
            FinanceQuestionKind.owedToMe,
            FinanceQuestionKind.iOwe,
            FinanceQuestionKind.overdue,
            FinanceQuestionKind.dueSoon,
          ].contains(q.kind)) {
        final code = switch (filter[1]) {
          'rs' || 'rupees' || 'روپے' => 'PKR',
          'dollars' => 'USD',
          'euros' => 'EUR',
          _ => filter[1]!.toUpperCase(),
        };
        return FinanceQuestion(
          q.kind,
          person: q.person,
          contact: q.contact,
          currency: code,
        );
      }
    }
    if (s == 'same person' || s == 'usi shakhs' || s == 'وہی شخص') {
      return previous?.person == null
          ? const FinanceQuestion(FinanceQuestionKind.clarify)
          : previous;
    }
    if ((_ambiguous.hasMatch(s) && s != 'due next 7 days') ||
        const {
          'debt',
          'qarz',
          'qarza',
          'karza',
          'karz',
          'udhaar',
        }.contains(s)) {
      return const FinanceQuestion(FinanceQuestionKind.clarify);
    }
    final hasQuestion = raw.contains('?') || raw.contains('؟');
    if (s == 'mujhe kitne paise dene hain' ||
        s == 'mujhe kitne pese dene hain') {
      return const FinanceQuestion(FinanceQuestionKind.iOwe);
    }
    for (final entry in _rules.entries) {
      for (final pattern in entry.value) {
        final match = pattern.firstMatch(s);
        if (match != null) {
          if (entry.key == FinanceQuestionKind.items) {
            return FinanceQuestion(
              entry.key,
              itemDirection: s.contains('borrowed and lent')
                  ? null
                  : s.contains('borrowed items')
                  ? 'borrowed'
                  : s.contains('lent items')
                  ? 'lent'
                  : null,
            );
          }
          final person = match.groupCount == 0 ? null : match[1];
          if (person != null && _invalidName.hasMatch(person)) {
            return const FinanceQuestion(FinanceQuestionKind.clarify);
          }
          return FinanceQuestion(entry.key, person: person);
        }
      }
    }
    final follow = _followUp.firstMatch(s);
    if (follow != null &&
        (previous?.kind == FinanceQuestionKind.owedToMe ||
            previous?.kind == FinanceQuestionKind.iOwe)) {
      return FinanceQuestion(
        previous!.kind,
        person: follow[1],
        currency: previous.currency,
      );
    }
    if (hasQuestion ||
        _questionWords.hasMatch(s) ||
        _urduQuestion.hasMatch(s) ||
        RegExp(
          r'(?:^| )(?:कितना|कितने|कितनी|क्या|कौन|किसने|किसको|کس|کون)(?: |$)',
        ).hasMatch(s) ||
        _questionStart.hasMatch(s)) {
      return const FinanceQuestion(FinanceQuestionKind.unsupported);
    }
    return null;
  }

  static FinanceAnswer answer(
    FinanceQuestion question, {
    required DateTime now,
    List<DebtModel>? debts,
    List<BorrowedItemModel>? items,
    List<GroupModel>? groups,
    int? pendingCount,
    Map<String, String> aliases = const {},
  }) {
    const unavailable = [
      'Records are loading or unavailable. Try again after synchronization.',
    ];
    switch (question.kind) {
      case FinanceQuestionKind.spending:
        return const FinanceAnswer('Personal spending', unavailable);
      case FinanceQuestionKind.budgets:
      case FinanceQuestionKind.bills:
        return const FinanceAnswer('Budgets & bills', unavailable);
      case FinanceQuestionKind.schema:
        return const FinanceAnswer('Database schema', [
          'Firestore • app collections and key fields',
          'users/{uid} → profile, friends and notifications',
          'users/{uid}/debts → personName, direction, totalAmount, paidAmount, currency, dueDate. Each debt has repayments.',
          'users/{uid}/borrowed_items → itemName, quantity, personName, direction, expectedReturnDate, status',
          'users/{uid}/activities → type, title, amountMinor, currency, spentAt',
          'users/{uid}/plans → category, minor, currency, period, threshold, anchor, index',
          'groups/{id} → name, memberUids, currency, totalExpensesAmount. Subcollections include members, expenses and settlements.',
          'userDirectory and friendships → contact discovery and accepted connections',
        ]);
      case FinanceQuestionKind.clarify:
        return const FinanceAnswer('Which records?', [
          'Choose money owed to you, money you owe, or a due date range.',
        ]);
      case FinanceQuestionKind.unsupported:
        return const FinanceAnswer('Try a supported question', [
          'Who owes me? • How much do I owe? • Overdue debts • Due next 7 days',
          'Show items • My groups • Pending sync',
          'My spending this month • My budgets • My bills • Database schema',
          'Describe completed transactions separately.',
        ]);
      case FinanceQuestionKind.sync:
        return FinanceAnswer(
          'Pending synchronization',
          pendingCount == null
              ? unavailable
              : ['$pendingCount operation(s) in the local queue.'],
        );
      case FinanceQuestionKind.items:
        if (items == null) {
          return const FinanceAnswer('Outstanding items', unavailable);
        }
        final active = items
            .where(
              (i) =>
                  i.status != 'returned' &&
                  i.returnedDate == null &&
                  (question.itemDirection == null ||
                      i.direction == question.itemDirection),
            )
            .toList();
        return FinanceAnswer(
          'Outstanding ${question.itemDirection ?? 'borrowed and lent'} items',
          active.isEmpty
              ? ['No outstanding items in the loaded records.']
              : active
                    .map(
                      (i) =>
                          '${i.itemName} × ${i.quantity} — ${i.direction == 'lent' ? 'lent to' : 'borrowed from'} ${i.personName}',
                    )
                    .toList(),
        );
      case FinanceQuestionKind.groups:
        if (groups == null) {
          return const FinanceAnswer('Group overview', unavailable);
        }
        try {
          return FinanceAnswer(
            'Group overview (total group spending)',
            groups.isEmpty
                ? ['No groups in the loaded records.']
                : groups
                      .map(
                        (g) =>
                            '${g.name} — ${g.currency} ${_amount(moneyMinor(g.totalExpensesAmount))} • ${g.expensesCount} expenses',
                      )
                      .toList(),
          );
        } on ArgumentError {
          return const FinanceAnswer('Group overview', [
            'Some group totals need review. Open Groups to check them.',
          ]);
        }
      default:
        return _debts(question, now, debts, aliases, pendingCount);
    }
  }

  static FinanceAnswer _debts(
    FinanceQuestion question,
    DateTime now,
    List<DebtModel>? debts,
    Map<String, String> aliases,
    int? pendingCount,
  ) {
    final kind = question.kind;
    final person = question.person == null
        ? null
        : _clean(aliases[question.person] ?? question.person!);
    final heading = switch (kind) {
      FinanceQuestionKind.owedToMe => 'Money owed to you',
      FinanceQuestionKind.iOwe => 'Money you owe',
      FinanceQuestionKind.overdue => 'Overdue debts (both directions)',
      _ => 'Debts due in the next 7 days (both directions)',
    };
    final title = [heading, ?question.currency].join(' · ');
    if (debts == null) {
      return FinanceAnswer(title, ['Debt records are loading or unavailable.']);
    }
    final today = DateTime(now.year, now.month, now.day);
    final end = DateTime(now.year, now.month, now.day + 7);
    String contact(DebtModel d) => d.personContact?.trim() ?? '';
    if (person != null && question.contact == null) {
      final ids = debts
          .where((d) => _clean(d.personName) == person)
          .map(contact)
          .toSet();
      if (ids.length > 1) {
        return FinanceAnswer('Choose a contact', [
          'More than one record matches $person.',
        ], choices: ids.toList()..sort());
      }
    }
    final selected = debts.where((d) {
      if (person != null && _clean(d.personName) != person) return false;
      if (question.contact != null && contact(d) != question.contact) {
        return false;
      }
      if (question.currency != null &&
          d.currency.trim().toUpperCase() != question.currency) {
        return false;
      }
      if (d.status == 'paid') return false;
      if (kind == FinanceQuestionKind.owedToMe) return d.direction == 'lent';
      if (kind == FinanceQuestionKind.iOwe) return d.direction == 'borrowed';
      final due = d.dueDate?.toLocal();
      if (due == null) return false;
      final date = DateTime(due.year, due.month, due.day);
      return kind == FinanceQuestionKind.overdue
          ? date.isBefore(today)
          : !date.isBefore(today) && date.isBefore(end);
    });
    try {
      final totals = <String, int>{};
      final lines = <String>[];
      var count = 0;
      for (final d in selected) {
        final amount = moneyMinor(
          d.remainingAmount ?? d.totalAmount - d.paidAmount,
        );
        if (amount < 0) throw ArgumentError('Negative balance');
        if (amount == 0) continue;
        final currency = d.currency.trim().toUpperCase();
        if (!_currencyCode.hasMatch(currency)) {
          throw ArgumentError('Invalid currency');
        }
        if (d.direction != 'lent' && d.direction != 'borrowed') {
          throw ArgumentError('Invalid direction');
        }
        final direction = d.direction == 'lent' ? 'Receivable' : 'Payable';
        final key = '$direction • $currency';
        totals[key] = (totals[key] ?? 0) + amount;
        if (++count > 30) continue;
        final due = d.dueDate?.toLocal();
        final date = due == null
            ? ''
            : ' • due ${due.year}-${due.month.toString().padLeft(2, '0')}-${due.day.toString().padLeft(2, '0')}';
        lines.add(
          '${d.personName} — $currency ${_amount(amount)} • $direction$date${d.paymentPending
              ? ' • payment pending'
              : d.isPendingSync
              ? ' • pending sync'
              : ''}',
        );
      }
      final keys = totals.keys.toList()..sort();
      return FinanceAnswer(person == null ? title : '$title — $person', [
        if (kind == FinanceQuestionKind.overdue)
          'Before ${today.toIso8601String().split('T').first}',
        if (kind == FinanceQuestionKind.dueSoon)
          '${today.toIso8601String().split('T').first} through ${DateTime(today.year, today.month, today.day + 6).toIso8601String().split('T').first}',
        if (lines.isEmpty)
          'No matching outstanding debts in the loaded records.',
        for (final key in keys) '$key ${_amount(totals[key]!)}',
        ...lines,
        if (count > 30) 'Showing first 30 of $count matching debts.',
        if (pendingCount == null || pendingCount > 0)
          'Pending operations may not yet be reflected in these balances.',
      ]);
    } on ArgumentError {
      return FinanceAnswer(title, [
        'Some matching balances need review. Open Debt Tracking to check them.',
      ]);
    }
  }

  static String _amount(int minor) =>
      '${minor ~/ 100}.${(minor % 100).toString().padLeft(2, '0')}';
}
