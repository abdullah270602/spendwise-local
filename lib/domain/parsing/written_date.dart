const _months = [
  'jan',
  'feb',
  'mar',
  'apr',
  'may',
  'jun',
  'jul',
  'aug',
  'sep',
  'oct',
  'nov',
  'dec',
];

const _month = r'(jan|feb|mar|apr|may|jun|jul|aug|sep|oct|nov|dec)[a-z]*\.?';

/// The ways a bank writes a day, each with where its parts are.
final _dates = [
  // 2026-12-08
  (
    RegExp(r'(?<!\d)(\d{4})[-/.](\d{1,2})[-/.](\d{1,2})(?!\d)'),
    (year: 1, month: 2, day: 3),
  ),
  // 08-12-2026, 8/12/26
  (
    RegExp(r'(?<![\d.,])(\d{1,2})([-/.])(\d{1,2})\2(\d{4}|\d{2})(?![\d,])'),
    (year: 4, month: 3, day: 1),
  ),
  // 8 Dec 2026, 08-DEC-26, 8 December
  (
    RegExp(
      '(?<!\\d)(\\d{1,2})(?:st|nd|rd|th)?[-/ ,]{0,2}$_month'
      '(?:[-/ ,]{1,2}(\\d{4}|\\d{2})(?![\\d:]))?',
      caseSensitive: false,
    ),
    (year: 3, month: 2, day: 1),
  ),
  // Dec 8, 2026
  (
    RegExp(
      '\\b$_month[ -]?(\\d{1,2})(?:st|nd|rd|th)?(?![\\d:])'
      '(?:[, -]{1,2}(\\d{4})(?!\\d))?',
      caseSensitive: false,
    ),
    (year: 3, month: 1, day: 2),
  ),
];

final _time = RegExp(
  r'(?<![\d:])([01]?\d|2[0-3]):([0-5]\d)(?::[0-5]\d)?\s*([ap])?\.?(?:m\b)?',
  caseSensitive: false,
);

/// The day a message says it is about, with its time where one is written, or
/// null when it names none.
///
/// A day still to come is a due date or an expiry, and one long gone is not
/// about this payment, so neither is taken. Numbers alone are read day first,
/// unless only month first makes a day of them.
DateTime? readWrittenDate(String text, DateTime now) {
  final found = <(int, DateTime)>[];
  for (final (pattern, at) in _dates) {
    for (final match in pattern.allMatches(text)) {
      final day = _day(
        match.group(at.year),
        match.group(at.month)!,
        match.group(at.day)!,
        now,
      );
      if (day != null) found.add((match.start, day));
    }
  }
  if (found.isEmpty) return null;
  found.sort((a, b) => a.$1.compareTo(b.$1));
  final day = found.first.$2;
  final (hour, minute) = _clock(text) ?? (12, 0);
  final at = DateTime(day.year, day.month, day.day, hour, minute);
  // Written about today, before the hour it was given stands for.
  return at.isAfter(now) ? now : at;
}

DateTime? _day(String? year, String month, String day, DateTime now) {
  final named = _months.indexWhere(month.toLowerCase().startsWith);
  var m = named >= 0 ? named + 1 : int.parse(month);
  var d = int.parse(day);
  if (named < 0 && m > 12 && d <= 12) (m, d) = (d, m);
  DateTime? on(int y) {
    final date = DateTime(y, m, d);
    // The 31st of June is no day at all.
    if (date.month != m || date.day != d) return null;
    if (date.isAfter(now) || now.difference(date).inDays > 730) return null;
    return date;
  }

  if (year == null) return on(now.year) ?? on(now.year - 1);
  return on(int.parse(year) + (year.length == 2 ? 2000 : 0));
}

(int, int)? _clock(String text) {
  final match = _time.firstMatch(text);
  if (match == null) return null;
  var hour = int.parse(match.group(1)!);
  switch (match.group(3)?.toLowerCase()) {
    case 'p' when hour < 12:
      hour += 12;
    case 'a' when hour == 12:
      hour = 0;
  }
  return (hour, int.parse(match.group(2)!));
}
