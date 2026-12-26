String languageOf(String s) {
  if (RegExp('[ء-ی]').hasMatch(s)) {
    return RegExp('[a-zA-Z]').hasMatch(s) ? 'Mixed' : 'Urdu';
  }
  return RegExp(
        r'\b(ko|se|diya|liye|udhaar|wapis|kal|hazar|rupay|ne)\b',
        caseSensitive: false,
      ).hasMatch(s)
      ? 'Roman Urdu'
      : 'English';
}

const words = {
  'آج': 'aaj',
  'کل': 'kal',
  'پرسوں': 'parson',
  'کو': 'ko',
  'سے': 'se',
  'نے': 'ne',
  'مجھے': 'mujhe',
  'میں': 'mein',
  'اور': 'aur',
  'نہیں': 'nahi',
  'نہی': 'nahi',
  'مت': 'nahi',
  'دیے': 'diye',
  'دئے': 'diye',
  'دیئے': 'diye',
  'دیا': 'diye',
  'دی': 'diye',
  'dia': 'diye',
  'diya': 'diye',
  'diay': 'diye',
  'dye': 'diye',
  'di': 'diye',
  'لیے': 'liye',
  'لئے': 'liye',
  'لیۓ': 'liye',
  'لیا': 'liye',
  'لی': 'liye',
  'lia': 'liye',
  'liya': 'liye',
  'liay': 'liye',
  'li': 'liye',
  'واپس': 'wapas',
  'wapis': 'wapas',
  'wps': 'wapas',
  'waps': 'wapas',
  'ادھار': 'udhar',
  'قرض': 'udhar',
  'qarz': 'udhar',
  'karz': 'udhar',
  'udhaar': 'udhar',
  'روپے': 'rs',
  'روپیہ': 'rs',
  'پیسے': 'rs',
  'پیسہ': 'rs',
  'rupees': 'rs',
  'rupay': 'rs',
  'rupaye': 'rs',
  'paise': 'rs',
  'paisay': 'rs',
  'ہزار': 'hazar',
  'hazaar': 'hazar',
  'hzaar': 'hazar',
  'لاکھ': 'lakh',
  'lac': 'lakh',
  'کروڑ': 'crore',
  'ڈھائی': 'dhai',
  'ڈیڑھ': 'dedh',
  'سوا': 'sawa',
  'ایک': '1',
  'دو': '2',
  'تین': '3',
  'چار': '4',
  'پانچ': '5',
  'چھ': '6',
  'سات': '7',
  'آٹھ': '8',
  'نو': '9',
  'دس': '10',
  'سو': 'hundred',
  'لینا': 'lena',
  'لینے': 'lene',
  'دینا': 'dena',
  'دینے': 'dene',
  'جمعہ': 'friday',
  'جمعے': 'friday',
  'پیر': 'monday',
  'منگل': 'tuesday',
  'بدھ': 'wednesday',
  'جمعرات': 'thursday',
  'ہفتہ': 'saturday',
  'اتوار': 'sunday',
  'اگلے': 'next',
  'اگلا': 'next',
  'aglay': 'next',
  'agle': 'next',
  'agla': 'next',
  'ہفتے': 'hafte',
  'دن': 'din',
  'بعد': 'baad',
  'عید': 'eid',
  'کھانا': 'dinner',
  'کھانے': 'dinner',
  'خرچ': 'kharch',
  'ہوئے': 'hue',
  'کے': 'ke',
  'ساتھ': 'sath',
  'برابر': 'equally',
  'تقسیم': 'split',
  'ہفتوں': 'haftay',
  'مہینے': 'mahine',
  'آخر': 'akhir',
  'اگلی': 'next',
  'لیپ': 'lap',
  'ٹاپ': 'top',
};
String normalize(String s) => s
    .toLowerCase()
    .replaceAllMapped(
      RegExp('[۰-۹٠-٩]'),
      (m) => (m[0]!.codeUnitAt(0) % 16).toString(),
    )
    .replaceAll('٬', ',')
    .replaceAll('٫', '.')
    .replaceAll('،', ',')
    .replaceAll('−', '-')
    .replaceAll(RegExp(r'\brs\.'), 'rs ')
    .replaceAllMapped(RegExp(r'([0-9])[,](?=\d{3}\b)'), (m) => m[1]!)
    .replaceAll(RegExp(r'[,](?!\d)|[!۔]|[.](?!\d)'), ' ')
    .replaceAll(RegExp(r'\s+'), ' ')
    .trim()
    .split(' ')
    .map((w) => words[w] ?? w)
    .join(' ')
    .replaceAll('lap top', 'laptop');

const factors = {
  'k': 1000,
  'hazar': 1000,
  'thousand': 1000,
  'lakh': 100000,
  'crore': 10000000,
  'hundred': 100,
};
const numbers = {
  'sawa': '1.25',
  'dedh': '1.5',
  'dhai': '2.5',
  'one': '1',
  'two': '2',
  'three': '3',
  'four': '4',
  'five': '5',
  'six': '6',
  'seven': '7',
  'eight': '8',
  'nine': '9',
  'ten': '10',
  'aik': '1',
  'ek': '1',
  'do': '2',
  'teen': '3',
  'char': '4',
  'paanch': '5',
};
final amountPattern = RegExp(
  r'(?<![a-z0-9])(-?\d+(?:\.\d+)?|sawa|dedh|dhai|one|two|three|four|five|six|seven|eight|nine|ten|aik|ek|do|teen|char|paanch)(?:\s*(k|hazar|thousand|lakh|crore|hundred))?\b',
);
int? amountOf(String s, {bool field = false}) {
  s = s.replaceAllMapped(
    RegExp(r'\b(rs|pkr|usd|eur|gbp)(?=\d)'),
    (m) => '${m[1]} ',
  );
  if (RegExp(r'\d,|\.\d+\.\d|(?:^|\s)\.\d|[-+]\s*\d|\d[/\-]\d|\d+[a-z]+[0-9]')
      .hasMatch(s)) {
    return null;
  }
  if (RegExp(
    r'\b(hundered|hunderd|thousan|thousend|lak|hzar|hazr|thous|kroor|minus|negative)\b|\(\d',
  ).hasMatch(s)) {
    return null;
  }
  final hits = amountPattern
      .allMatches(s)
      .where((m) => m[1] != 'do' || m[2] != null)
      .toList();
  if (RegExp(r'\d+\s*(?:hundred|hazar|thousand|lakh|crore)\s+(?:and |aur )?\d')
      .hasMatch(s)) {
    return null;
  }
  if (hits.length != 1) return null;
  final m = hits.single;
  if (field && m[0] != s.trim()) return null;
  final parts = (numbers[m[1]] ?? m[1]!).split('.');
  if (parts.first.length > 12 || parts.length == 2 && parts.last.length > 2) {
    return null;
  }
  final base =
      int.parse(parts.first) * 100 +
      (parts.length == 1 ? 0 : int.parse(parts.last.padRight(2, '0')));
  final factor = factors[m[2]] ?? 1;
  if (base <= 0 || base > 99999999999999 ~/ factor) return null;
  return base * factor;
}

String currencyOf(String s, String fallback) {
  final codes = {
    if (RegExp(r'\b(rs|pkr|rupee)\b|₨|rs\d').hasMatch(s)) 'PKR',
    if (RegExp(r'\b(usd|dollars?)\b|\$').hasMatch(s)) 'USD',
    if (s.contains('€') || s.contains('eur')) 'EUR',
    if (s.contains('£') || s.contains('gbp')) 'GBP',
    for (final code in ['aed', 'sar', 'inr', 'cad', 'aud'])
      if (s.split(' ').contains(code)) code.toUpperCase(),
  };
  return codes.isEmpty
      ? fallback
      : codes.length == 1
      ? codes.first
      : '';
}

String categoryOf(String s) {
  for (final e in {
    'Food':
        'dinner|food|lunch|pizza|breakfast|chai|restaurant|khanay|khana|khane',
    'Transport': 'taxi|fuel|petrol|uber|bus',
    'Groceries': 'groceries|grocery|rashan',
    'Bills': 'bill|rent|electricity|gas',
    'Travel': 'hotel|trip|travel',
  }.entries) {
    if (RegExp('\\b(${e.value})\\b').hasMatch(s)) return e.key;
  }
  return 'Other';
}
