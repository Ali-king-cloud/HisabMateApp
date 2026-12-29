import '../../models/smart_transaction_draft.dart';
import 'lexicon.dart';
import 'smart_entry_engine.dart';

/// Only the current sheet owns this context. No transcript or account
/// history is included in an interpretation request.
class FinancialContext {
  final aliases = <String, String>{};
  SmartDraft? previous;
  bool canCorrect = false;
  void remember(List<SmartDraft> events, {bool saved = false}) {
    previous = events.length == 1 && !events.single.blocked
        ? events.single
        : null;
    canCorrect = !saved && previous != null;
  }

  List<SmartDraft> parse(SmartEntryEngine engine, String raw, String currency) {
    final s = normalize(raw);
    final correction = RegExp(
      r'^(?:(?:nahi|no|actually) )?(\d+(?:\.\d+)?k?) (?:nahi|not) (\d+(?:\.\d+)?k?)(?: (?:diye|liye|thay|tha|the|hain|تھے|تھا))*$',
    ).firstMatch(s);
    final prior = previous;
    if (canCorrect && prior != null && correction == null) {
      final clarified = _clarify(s, prior);
      if (clarified != null) return [clarified];
    }
    if (correction != null) {
      final d = SmartDraft(raw, languageOf(raw), engine.clock(), currency);
      if (!canCorrect ||
          prior == null ||
          prior.minor == null ||
          prior.minor != amountOf(correction[1]!) ||
          prior.intent == Intent.shared) {
        d.blocked = true;
        d.reasons.add(
          'No single matching unsaved entry. Rephrase the full transaction. Saved records cannot be corrected here.',
        );
      } else {
        d
          ..minor = amountOf(correction[2]!)
          ..date = prior.date
          ..person = prior.person
          ..intent = prior.intent
          ..currency = prior.currency
          ..category = prior.category
          ..due = prior.due
          ..reminder = prior.reminder
          ..unresolved = prior.unresolved;
        if ((s.contains('diye') && prior.intent == Intent.borrowed) ||
            (s.contains('liye') && prior.intent == Intent.lent)) {
          d.intent = Intent.unknown;
        }
        d.reasons.add(
          'Replaces the earlier draft amount (${correction[1]} → ${correction[2]}).',
        );
      }
      return [d];
    }
    final drafts = engine.parse(raw, currency: currency);
    for (final (i, d) in drafts.indexed) {
      if (d.blocked) {
        d.reasons.add('Completion could not be established from the wording.');
        continue;
      }
      if (RegExp(
        r'\b(last (week|month|year)|recently|someday|sometime|pichle|pichlay|pichli)\b|\d{1,4}[/\-]\d{1,2}[/\-]\d{1,4}',
      ).hasMatch(d.source)) {
        d.unresolved = true;
        d.reasons.add('Choose the exact transaction date.');
      }
      final ref = RegExp(
        r'^(he|she|him|her|usne|us ne|اس نے|وہ|same person)(?: |$)',
      ).firstMatch(d.source);
      if (ref != null) {
        final earlier = i > 0 ? drafts[i - 1] : prior;
        d.person = '';
        if (earlier != null && !earlier.blocked && earlier.person.isNotEmpty) {
          d.person = earlier.person;
          d.reasons.add(
            '“${ref[1]}” refers to ${earlier.person} from the previous entry. Check the name.',
          );
          if (i > 0) {
            d.relatedTo = i - 1;
          }
        }
        if (RegExp(r'\b(repaid|paid back|returned|wapas)\b')
                .hasMatch(d.source) &&
            !d.personal) {
          d.intent = Intent.received;
        }
      }
      if (d.person.isNotEmpty) {
        final name = aliases[d.person.toLowerCase()];
        if (name != null) {
          d.alias = d.person;
          d.reasons.add('Your saved name for ${d.person} is $name.');
          d.person = name;
        }
      }
      if (d.intent.payment) {
        d.reasons.add(
          'Return wording detected. Only debts matching the person, direction and currency are shown.',
        );
      }
      if (d.personal) {
        d.reasons.add(
          'Spending recorded privately in Recent Activity after sync.',
        );
      }
    }
    return drafts;
  }

  SmartDraft? _clarify(String reply, SmartDraft prior) {
    // Accept a bare answer only for the missing field of one unsaved draft.
    // Keep the original time, currency and evidence through the follow-up.
    if (prior.intent == Intent.unknown && prior.person.isNotEmpty) {
      final kind = switch (reply) {
        'lent' || 'i lent' || 'udhar diye' || 'maine udhar diye' => Intent.lent,
        'borrowed' ||
        'i borrowed' ||
        'udhar liye' ||
        'maine udhar liye' => Intent.borrowed,
        'repaid' || 'wapas diye' || 'i repaid' => Intent.repaid,
        'repayment received' || 'wapas liye' => Intent.received,
        'expense' || 'personal expense' || 'kharch' => Intent.expense,
        _ => null,
      };
      if (kind == null || prior.item.isNotEmpty) return null;
      prior.intent = kind;
      if (prior.personal) prior.person = '';
      prior.suggestion = null;
    } else if (prior.intent != Intent.unknown &&
        !prior.intent.item &&
        prior.minor == null &&
        (prior.person.isNotEmpty ||
            prior.personal ||
            prior.intent == Intent.shared)) {
      final amount = amountOf(
        reply.replaceAll(RegExp(r'\brs\b'), '').trim(),
        field: true,
      );
      if (amount == null) return null;
      prior.minor = amount;
      if (reply.split(' ').contains('rs')) prior.currency = 'PKR';
    } else if (prior.person.isEmpty &&
        (prior.intent.item || prior.intent.loan || prior.intent.payment) &&
        RegExp(r'^[a-zء-ی\u0900-\u097f]+(?: [a-zء-ی\u0900-\u097f]+)?$')
            .hasMatch(reply) &&
        !RegExp(
          r'\b(cancel|nahi|no|yes|maybe|unknown|not|i|me|he|she|him|her|liye|diye|udhar|rs|hundred|stop|ok|okay|save|confirm)\b',
        ).hasMatch(reply) &&
        !amountPattern.hasMatch(reply)) {
      prior.person = aliases[reply] ?? displayName(reply);
    } else {
      return null;
    }
    prior.reasons.add('Updated the previous draft from your reply.');
    return prior;
  }

  bool needsHelp(List<SmartDraft> events) =>
      events.isNotEmpty &&
      !events.any((d) => d.blocked) &&
      events.any(
        (d) =>
            d.intent == Intent.unknown ||
            d.unresolved ||
            d.relatedTo != null ||
            d.minor == null && !d.intent.item ||
            d.person.isEmpty && !d.personal && d.intent != Intent.shared,
      );

  List<SmartDraft> merge(
    String input,
    Map<String, dynamic> response,
    List<SmartDraft> local,
    SmartEntryEngine engine,
    String currency,
  ) {
    if (response.length != 2 ||
        response['requires_confirmation'] != true ||
        local.any((d) => d.blocked)) {
      throw const FormatException();
    }
    final events = response['transactions'] as List;
    if (events.isEmpty || events.length > 8) {
      throw const FormatException();
    }
    var offset = 0;
    const strings = [
      'source',
      'person',
      'amount',
      'date',
      'intent',
      'status',
      'category',
      'ambiguity',
      'explanation',
    ];
    for (final (i, e) in events.indexed) {
      if (e is! Map ||
          e.length != 10 ||
          strings.any(
            (k) =>
                e[k] is! String ||
                (e[k] as String).length > (k == 'source' ? 500 : 160),
          ) ||
          ![
            'completed',
            'planned',
            'negated',
            'unclear',
            'correction',
          ].contains(e['status']) ||
          ![
            'Other',
            'Food',
            'Transport',
            'Bills',
            'Groceries',
            'Travel',
          ].contains(e['category']) ||
          !Intent.values.any((v) => v.name == e['intent']) ||
          e['relatedTo'] is! int ||
          e['relatedTo'] < -1 ||
          e['relatedTo'] >= i) {
        throw const FormatException();
      }
      final source = e['source'] as String;
      final start = input.indexOf(source, offset);
      if (start < 0 ||
          input.substring(offset, start).trim().isNotEmpty ||
          source.trim().isEmpty ||
          ['amount', 'person', 'date'].any((k) => !source.contains(e[k]))) {
        throw const FormatException();
      }
      offset = start + source.length;
    }
    if (input.substring(offset).trim().isNotEmpty) {
      throw const FormatException();
    }
    var drafts = local;
    if (events.length != local.length) {
      if (local.length != 1 ||
          local.first.minor != null ||
          local.first.unresolved ||
          RegExp(r'\b(or|ya|nahi|not|instead|actually|no|either)\b|یا |نہیں')
              .hasMatch(normalize(input))) {
        throw const FormatException();
      }
      drafts = [
        for (final e in events) parse(engine, e['source'], currency).single,
      ];
      if (drafts.any((d) => d.minor == null || d.blocked)) {
        throw const FormatException();
      }
      for (final d in drafts) {
        d.unresolved = true;
        d.reasons.add('AI separated events. Confirm the date for each one.');
      }
    }
    for (final (i, d) in drafts.indexed) {
      final e = events[i];
      final status = e['status'];
      final source = normalize(e['source']);
      if (['planned', 'negated', 'correction'].contains(status)) {
        d.blocked = true;
        d.reasons.add('AI flagged this as $status. Rephrase before recording.');
        continue;
      }
      if (e['relatedTo'] >= 0) {
        d.relatedTo = e['relatedTo'];
      }
      final proposed = Intent.values.byName(e['intent']);
      if ((d.personal || d.intent == Intent.shared) &&
          d.category == 'Other' &&
          e['category'] != 'Other') {
        d.category = e['category'];
        d.reasons.add('AI suggested the category. Check it before saving.');
      }
      final evidence = normalize(e['amount'])
          .replaceAll(RegExp(r'\b(?:rs|pkr|usd|eur|gbp)\b|[$₨£€]'), '')
          .trim();
      final amount = amountOf(evidence, field: true);
      if (!d.intent.item &&
          e['amount'] != '' &&
          (amount == null || amount != d.minor)) {
        d.minor = null;
        d.reasons.add('Amounts disagree. Check the exact amount.');
      }
      final person = (e['person'] as String).trim();
      if (person.isNotEmpty &&
          d.alias == null &&
          !d.personal &&
          d.intent != Intent.shared &&
          RegExp(r'^[a-zA-Zء-ی\u0900-\u097f ]{1,60}$').hasMatch(person)) {
        if (d.person.isEmpty &&
            source.contains(person.toLowerCase()) &&
            d.source.contains(person.toLowerCase())) {
          d.person = person;
        } else if (d.person.toLowerCase() != normalize(person)) {
          d.person = '';
          d.reasons.add('Person unclear. Choose the correct name.');
        }
      }
      if (e['date'] != '' &&
          d.due == null &&
          !RegExp(r'\b(aaj|today|kal|yesterday|parson)\b')
              .hasMatch(normalize(e['date']))) {
        d.unresolved = true;
      }
      final completeItem =
          d.intent.item && d.question == null && status == 'completed';
      // A missing optional price or return date does not undo an explicit
      // item transfer. A conflicting direction still needs clarification.
      final noItemOpinion = completeItem && proposed == Intent.unknown;
      if (proposed != d.intent && !noItemOpinion ||
          status == 'unclear' ||
          e['ambiguity'] != '' && !completeItem) {
        d.intent = Intent.unknown;
        if (proposed != Intent.unknown) {
          d.suggestion = proposed;
        }
      }
      if (e['ambiguity'] != '') {
        d.reasons.add('Check · ${e['ambiguity']}');
      }
      d.reasons.add('AI suggestion · ${e['explanation']}');
    }
    return drafts;
  }
}
