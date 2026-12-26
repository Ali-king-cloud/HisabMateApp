import '../../models/smart_transaction_draft.dart';

const weekdays = 'monday tuesday wednesday thursday friday saturday sunday';
const months =
    'january february march april may june july august september october november december';
final _date = RegExp(
  '\\b(next (?:week|hafte|haftay|month|${weekdays.replaceAll(' ', '|')})|(?:\\d+) (?:din|days?|haftay|hafte|weeks?) (?:baad|later|ago)|in \\d+ (?:days?|weeks?)|mahine ke akhir(?: mein)?|end of month|\\d{1,2} (?:${months.replaceAll(' ', '|')})(?: \\d{4})?|${weekdays.replaceAll(' ', '|')}|today|yesterday|tomorrow|aaj|kal|parson|eid)\\b',
);
String resolveDates(SmartDraft d, DateTime now) {
  final s = d.source;
  DateTime shift(int days) => DateTime(now.year, now.month, now.day + days);
  final today = shift(0);
  bool dated = false;
  final rest = s.replaceAllMapped(_date, (m) {
    final v = m[0]!;
    final before = s.substring(0, m.start);
    final after = s.substring(m.end);
    final future =
        RegExp(r'(due|by|until|return|wapas|repay)\s*(?:on\s*)?$')
            .hasMatch(before) ||
        RegExp(r'^\s*(ko |tak )?(wapas|return|due|lena|dena|lene|dene)')
            .hasMatch(after) ||
        v.startsWith('next ') ||
        v.startsWith('in ') ||
        v.endsWith('baad') ||
        v.endsWith('later') ||
        v == 'tomorrow' ||
        v.contains('month') ||
        v.startsWith('mahine');
    final weekday = weekdays.split(' ').indexOf(v.split(' ').last) + 1;
    final month =
        months.split(' ').indexOf(v.split(' ').elementAtOrNull(1) ?? '') + 1;
    DateTime day = today;
    if (v == 'eid') {
      d.unresolved = true;
      return ' ';
    }
    if (weekday > 0) {
      final delta = (weekday - now.weekday) % 7;
      day = shift(
        future || before.trim().isNotEmpty
            ? (delta == 0 ? 7 : delta)
            : delta - 7,
      );
    } else if (month > 0) {
      final parts = v.split(' ');
      final n = int.parse(parts.first);
      day = DateTime(
        parts.length == 3 ? int.parse(parts.last) : now.year,
        month,
        n,
      );
      if (parts.length == 2 &&
          day.isBefore(today) &&
          (future || before.trim().isNotEmpty)) {
        day = DateTime(now.year + 1, month, n);
      }
      if (day.month != month || day.year < 1900 || day.year > 2100) {
        d.unresolved = true;
        return ' ';
      }
    } else if (v == 'next month') {
      final end = DateTime(now.year, now.month + 2, 0);
      day = DateTime(now.year, now.month + 1, now.day.clamp(1, end.day));
    } else if (v.contains('akhir') || v == 'end of month') {
      day = DateTime(now.year, now.month + 1, 0);
    } else if (v == 'kal' || v == 'parson') {
      day = shift((future ? 1 : -1) * (v == 'kal' ? 1 : 2));
    } else if (v == 'yesterday' || v == 'tomorrow') {
      day = shift(v == 'yesterday' ? -1 : 1);
    } else if (v.contains(' ')) {
      final count = int.tryParse(RegExp(r'\d+').firstMatch(v)?[0] ?? '1');
      if (count == null || count > 3650) {
        d.unresolved = true;
        return ' ';
      }
      day = shift(
        count *
            (v.contains('haft') || v.contains('week') ? 7 : 1) *
            (v.endsWith('ago') ? -1 : 1),
      );
    }
    if (day.year > 2100) {
      d.unresolved = true;
      return ' ';
    }
    if (day.isAfter(today) || future) {
      if (d.due != null) d.unresolved = true;
      d.due = day;
    } else {
      if (dated) d.unresolved = true;
      d.date = day;
      dated = true;
    }
    return ' ';
  });
  final clean = rest.replaceAllMapped(
    RegExp(r'\b(?:at )?(\d{1,2})(?::(\d\d)\s*(am|pm)?|\s*(am|pm))\b'),
    (m) {
      var h = int.parse(m[1]!);
      final minute = int.parse(m[2] ?? '0');
      final period = m[3] ?? m[4];
      if (h > 23 || minute > 59 || period != null && (h < 1 || h > 12)) {
        d.unresolved = true;
        return ' ';
      }
      if (period != null) h = h % 12 + (period == 'pm' ? 12 : 0);
      final day = d.due ?? d.date;
      final time = DateTime(day.year, day.month, day.day, h, minute);
      if (d.due != null) {
        d.due = time;
      } else {
        d.date = time;
      }
      return ' ';
    },
  );
  d.reminder = d.due != null;
  return clean.replaceAll(RegExp(r'\s+'), ' ').trim();
}
