import '../../models/smart_transaction_draft.dart';
import 'date_parser.dart';
import 'lexicon.dart';

Iterable<String> segments(String s) sync* {
  for (final line in s.split(RegExp(r'[;\n]+'))) {
    final normalized = normalize(line);
    // A shared verb can describe multiple purchases on the same day.
    final purchases = normalized.split(RegExp(r' (?:aur|and) '));
    if (purchases.length > 1 &&
        RegExp(r'\b(spent|kharch|bought)\b').hasMatch(normalized) &&
        !RegExp(
          r'\b(split|shared|equally|nahi|not|never|will|didnt|lent|borrowed|diye|liye|paid)\b|[?؟]',
        ).hasMatch(normalized) &&
        purchases.every(
          (p) => amountPattern.hasMatch(p) && categoryOf(p) != 'Other',
        )) {
      final prefix = RegExp(r'^(kal|aaj|today|yesterday|parson)\b')
          .firstMatch(normalized)?[0];
      for (final (i, p) in purchases.indexed) {
        final date =
            i > 0 &&
                prefix != null &&
                !RegExp(r'\b(kal|aaj|today|yesterday|parson)\b').hasMatch(p)
            ? '$prefix '
            : '';
        yield '$date$p kharch';
      }
      continue;
    }
    var current = '';
    for (final part in normalized.split(
      RegExp(r'\s+(?:aur|and|then|phir)\s+'),
    )) {
      if (current.isNotEmpty &&
          (amountPattern.hasMatch(current) ||
              RegExp(r'\b(diye|liye|lent|borrowed)\b').hasMatch(current)) &&
          (amountPattern.hasMatch(part) ||
              RegExp(r'\b(diye|liye|lent|borrowed)\b').hasMatch(part)) &&
          RegExp(
            r'\b(ko|se|ne|diye|liye|lent|borrowed|paid|repaid|gave|returned)\b',
          ).hasMatch(part)) {
        yield current;
        current = '';
      }
      current = current.isEmpty ? part : '$current aur $part';
    }
    if (current.isNotEmpty) yield current;
  }
}

String displayName(String s) => s
    .trim()
    .split(' ')
    .where((w) => w.isNotEmpty)
    .map((w) => w[0].toUpperCase() + w.substring(1))
    .join(' ');

const _name = r'[a-zء-ی\u0900-\u097f]+';
String personOf(String s) {
  final cleaned = s
      .replaceAll(amountPattern, ' ')
      .replaceAll(
        RegExp(
          r'\b(maine|i|me|rs|pkr|usd|eur|gbp|udhar|hundred|partially|partial|some|money|cash|my|to me|a|an|the|on|at)\b|[$€£]',
        ),
        ' ',
      )
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  for (final pattern in [
    '^($_name(?: $_name)?) (?:ko|ne|se|paid|gave|returned|repaid|borrowed|lent|sent)\\b',
    '(?:from|to|with) ($_name(?: $_name)?)(?:\$| by | due | for | aur | on )',
    '^(?:lent|borrowed|gave|paid back|repaid|paid|loaned|returned) ($_name)',
    '^($_name) (?:ko|ne|se)\\b',
  ]) {
    final name = RegExp(pattern).firstMatch(cleaned)?[1];
    if (name != null &&
        !RegExp(
          r'\b(lent|borrowed|paid|gave|to|from|return|back|due|wapas|ko|se|ne|diye|liye|loan|received|split|laptop|book|mujhe|mujhse|us|usse|mein)\b',
        ).hasMatch(name)) {
      return displayName(name);
    }
  }
  return '';
}

List<String> participants(String s) {
  final match = RegExp(
    r'with (.+?)(?: equally| split|$)|([a-zء-ی\u0900-\u097f]+(?: aur [a-zء-ی\u0900-\u097f]+)*) ke sath',
  ).firstMatch(s);
  if (match == null) return [];
  return (match[1] ?? match[2]!)
      .split(' aur ')
      .where((w) => !['me', 'myself', 'i', 'mein'].contains(w))
      .map(displayName)
      .toSet()
      .toList();
}

Intent classify(String s, SmartDraft d) {
  bool has(String p) => RegExp('\\b($p)\\b').hasMatch(s);
  if (RegExp(r'^[a-zء-ی]+ lent me\b').hasMatch(s)) {
    return d.item.isEmpty ? Intent.borrowed : Intent.itemBorrowed;
  }
  if (RegExp(r'^[a-zء-ی]+ borrowed .+from me\b').hasMatch(s)) {
    return d.item.isEmpty ? Intent.lent : Intent.itemLent;
  }
  if (RegExp(
    r'^(?!i )[a-zء-ی]+ (?:lent|borrowed|gave|paid|repaid) .+\b(?:to|from) (?!me\b)[a-zء-ی]+',
  ).hasMatch(s)) {
    return Intent.unknown;
  }
  if (has('split|equally|shared|baant')) return Intent.shared;
  if (has('spent|kharch|bought')) return Intent.expense;
  // "Ali ne mujhse liye" and "maine Ali se liye" reverse the roles.
  if (has('ne') && has('se|ko') || has('diye') && has('liye')) {
    return Intent.unknown;
  }
  if (has('ne') && has('liye')) {
    if (!has('mujhse')) return Intent.unknown;
    if (has('wapas')) return d.item.isEmpty ? Intent.repaid : Intent.unknown;
    return d.item.isEmpty ? Intent.lent : Intent.itemLent;
  }
  final incoming =
      has('ne|from|mujhe|se') ||
      !s.startsWith('i ') &&
          RegExp('^$_name (paid|repaid|returned|gave)').hasMatch(s);
  final back =
      has('repaid|paid back|returned|repayment|back') ||
      has('wapas') && !has('lena|lene|dena|dene') && d.due == null;
  if (back) {
    if (d.item.isNotEmpty) return Intent.unknown;
    if (incoming || has('received|liye')) return Intent.received;
    if (has('ko|to|repaid|paid back|diye|returned')) return Intent.repaid;
    return Intent.unknown;
  }
  if (has('paid|repayment')) return Intent.unknown;
  final loan =
      has('udhar|loan|lend|lent|loaned|borrowed|lena|lene|dena|dene') ||
      d.due != null ||
      d.item.isNotEmpty;
  if (has('lent') &&
      !s.startsWith('i ') &&
      RegExp('^$_name lent').hasMatch(s)) {
    return Intent.unknown;
  }
  if (has('lent') && incoming) return Intent.unknown;
  if (has('borrowed') &&
      !s.startsWith('i ') &&
      !has('from') &&
      RegExp('^$_name borrowed').hasMatch(s)) {
    return Intent.unknown;
  }
  if (has('borrowed') ||
      has('liye') && incoming ||
      incoming && loan && has('diye|gave')) {
    return d.item.isEmpty ? Intent.borrowed : Intent.itemBorrowed;
  }
  if (has('lent|loaned') && !incoming ||
      loan && has('diye|gave') && !incoming) {
    return d.item.isEmpty ? Intent.lent : Intent.itemLent;
  }
  return Intent.unknown;
}

final _object = RegExp(
  r'(?:^|\s)(laptops?|books?|phones?|bikes?|cars?|chargers?|cameras?|watches|watch|pens?|mobiles?|keys?|bags?|pencils?|notebooks?|کتاب|موبائل|گاڑی|فون)(?=\s|$)',
);

void _readValue(String s, SmartDraft draft) {
  final objects = _object.allMatches(s).toList();
  if (objects.isEmpty ||
      RegExp(r'\b(spent|bought|kharch|split|shared|equally)\b').hasMatch(s)) {
    draft.minor = amountOf(s);
    return;
  }
  // A count is attached to the object, never a currency amount. Reject
  // mixtures such as "two pens for Rs 100" until the user clarifies.
  final match = objects.first;
  final prefix = s.substring(0, match.start).trim();
  final count = amountPattern.allMatches(prefix).lastOrNull;
  final counted = count != null && count.end == prefix.length;
  final rest = counted ? s.replaceRange(count.start, count.end, '') : s;
  if (objects.length != 1 ||
      RegExp(
        r'[$€£₨₹]|\d|\b(rs|pkr|usd|money|cash|hundred|hazar|lakh|crore|or|ya|about|around)\b',
      ).hasMatch(rest) ||
      amountPattern.hasMatch(rest)) {
    draft.quantity = 0;
    draft.reasons.add(
      'Separate the item and the payment, or clarify the quantity.',
    );
  } else if (counted) {
    final n = count[1]!;
    draft.quantity = count[2] == null ? int.tryParse(numbers[n] ?? n) ?? 0 : 0;
  }
  draft.item = displayName(match[1]!);
}

class SmartEntryEngine {
  SmartEntryEngine({DateTime Function()? clock})
    : clock = clock ?? DateTime.now;
  final DateTime Function() clock;
  List<SmartDraft> parse(String raw, {String currency = 'PKR'}) {
    final now = clock();
    final seen = <String>{};
    final parts = segments(
      raw.replaceAll(
        RegExp(
          r'us mein se|us main se|out of that|of which|اس میں سے',
          caseSensitive: false,
        ),
        ';related ',
      ),
    );
    final drafts = parts.map((part) {
      final settled = RegExp(
        r'\bwapas\b.*\b(diye|liye)\b|\b(repaid|returned|paid back)\b',
      ).hasMatch(part);
      final text = settled
          ? part.replaceAll(RegExp(r'\b(baqi|baki|baaki|باقی)\b'), '')
          : part;
      final s = text.replaceAll(
        RegExp(r'\b\d+(?:\.\d+)?(?:k)?\s+(?:nahi|not)\s+(?=\d)'),
        '',
      );
      final d = SmartDraft(s, languageOf(raw), now, currencyOf(s, currency));
      final cleaned = resolveDates(d, now);
      _readValue(cleaned, d);
      d.person = personOf(cleaned);
      if (cleaned.contains(' aur ') &&
          !RegExp(r'\b(shared|split|equally)\b').hasMatch(cleaned)) {
        d.person = '';
      }
      d.category = categoryOf(s);
      d.duplicate = !seen.add(s);
      final completed = RegExp(
        r'\b(lent|loaned|borrowed|gave|paid|repaid|received|returned|diye|liye|kharch|spent|split|shared)\b',
      ).hasMatch(s);
      d.blocked =
          RegExp(
            r"\b(nahi|nahin|nai|nhi|na|not|never|didn't|didnt|haven't|hasn't|won't|will|plan|planning|should|would|might|if|maybe|cancel|cancelled|mat|dena tha|dene thay)\b|\?",
          ).hasMatch(s) ||
          !completed &&
              RegExp(
                r'\b(dena|dene|lena|lene|pay|give|lend|borrow|tomorrow|due)\b',
              ).hasMatch(s);
      if (RegExp(
            r"\b(dont|don't|didn’t|hasn’t|won’t|haven’t|could|owe|owing|unpaid|pending|intend|going to|need to|have to|want to|expected|promised|baki|baqi|baaki|nah|ni)\b|نہیں|نہ |؟",
          ).hasMatch(s) ||
          RegExp(r'^(tomorrow|next \w+) ').hasMatch(s) &&
              !RegExp(r'\b(due|wapas|return)\b').hasMatch(s)) {
        d.blocked = true;
      }
      if (RegExp(
            r"\b(not yet|yet to|was supposed|going to|scheduled|due to pay|to be paid|will|didn t|dena hai|lene thay|dena tha|dunga|dun ga|dega|de ga|doonga|karunga|karun ga|karna hai|karenge|hoga|kharch karna|irāda)\b|نہیں|نہ |دوں گا|دے گا|کرنا ہے|کرے گا",
          ).hasMatch(s) &&
          !RegExp(r'\b(diye|liye)\b.*\bwapas\b.*\b(dena|lena|lene|dene)\b')
              .hasMatch(s)) {
        d.blocked = true;
      }
      if (RegExp(r'\b(spent|kharch|bought)\b').hasMatch(s) &&
          RegExp(r'\b(tomorrow|next|baad|later)\b').hasMatch(s)) {
        d.blocked = true;
      }
      if (d.blocked) return d;
      d.intent = classify(cleaned, d);
      if (d.personal) {
        d.person = '';
      }
      if (s.contains('related ')) {
        d.person = '';
      }
      if (RegExp(
        r'\b(or|ya|either|around|about|approximately|maybe|roughly)\b|یا |تقریباً',
      ).hasMatch(s)) {
        d.minor = null;
        d.reasons.add(
          'An alternative or estimate was mentioned. Enter an exact amount.',
        );
        if (RegExp(r'\b(kal|today|tomorrow|next|yesterday)\b').hasMatch(s)) {
          d.unresolved = true;
        }
      }
      if (RegExp(r'\b(lent|loaned)\b').hasMatch(s) &&
          RegExp(r'\b(borrowed|repaid)\b').hasMatch(s)) {
        d.intent = Intent.unknown;
        d.reasons.add(
          'Conflicting directions. Separate or clarify the events.',
        );
      }
      if (d.intent == Intent.shared) {
        d.people = participants(cleaned);
        d.person = '';
      }
      if (d.due != null &&
          (d.intent.payment || d.intent == Intent.shared || d.personal)) {
        d.unresolved = true;
        d.due = null;
        d.reminder = false;
      }
      return d;
    }).toList();
    for (final (i, d) in drafts.indexed) {
      if (i > 0 && d.source.startsWith('related ')) {
        d.relatedTo = i - 1;
        d.person = drafts[i - 1].person;
        d.intent = Intent.unknown;
        d.reasons.add(
          'Related to entry $i. Check who returned the money. No balances have been combined.',
        );
      }
    }
    return drafts;
  }
}
