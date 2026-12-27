import '../core/currency.dart';
import '../features/shell/spendwise_view_model.dart';

/// Amount without the currency code. Every dense surface shows bare figures --
/// the currency is stated once per screen, not once per row, which is what
/// lets the register sit as tight as it does.
String formatAmount(
  MoneyViewData money, {
  bool signed = false,
  bool cents = true,
}) {
  final digits = minorDigitsFor(money.currency);
  final pieces = money.majorUnits.abs().toStringAsFixed(digits).split('.');
  final grouped = pieces.first.replaceAllMapped(
    RegExp(r'\B(?=(\d{3})+(?!\d))'),
    (_) => ',',
  );
  final fraction = pieces.length == 1 ? '' : pieces.last;
  final decimals = !cents || int.tryParse(fraction) == 0 || fraction.isEmpty
      ? ''
      : '.$fraction';
  final sign = signed ? (money.minorUnits < 0 ? '−' : '+') : '';
  return '$sign$grouped$decimals';
}

String formatMinor(int minorUnits, {bool signed = false, bool cents = true}) =>
    formatAmount(MoneyViewData(minorUnits), signed: signed, cents: cents);

/// An amount with its currency named: "PKR 5,600", "−USD 20".
///
/// The one place money is written in full. The code and never a sign, because
/// "Rs" and "$" each belong to several countries and this app keeps more than
/// one of them side by side. A no-break space joins the two, so that a line
/// never ends on the code and leaves its figure to start the next.
String formatMoney(
  MoneyViewData money, {
  bool signed = false,
  bool cents = true,
}) {
  final sign = money.minorUnits < 0
      ? '−'
      : signed
      ? '+'
      : '';
  return '$sign${money.currency}\u00A0${formatAmount(money, cents: cents)}';
}

/// What two figures for the same money work out at: "works out at PKR 280 per
/// USD".
///
/// Read back from what was given and never offered as a rate, because it holds
/// whatever the bank charged and taxed on the way.
String? rateWords(MoneyViewData a, MoneyViewData b) {
  final ratio = rateBetween(a, b);
  if (ratio == null) return null;
  final (more, one) = ratio >= 1 ? (b, a) : (a, b);
  return 'works out at ${formatMoney(perOne(one, more)!)} '
      'per ${one.currency}';
}

/// What one of [one]'s currency came to in [other]'s.
MoneyViewData? perOne(MoneyViewData one, MoneyViewData other) =>
    switch (rateBetween(one, other)) {
      final rate? => MoneyViewData(
        (rate * 100).round(),
        currency: other.currency,
      ),
      null => null,
    };

/// How many of [b]'s currency one of [a]'s came to, or null when either is
/// nothing.
double? rateBetween(MoneyViewData a, MoneyViewData b) =>
    a.minorUnits == 0 || b.minorUnits == 0
    ? null
    : b.majorUnits.abs() / a.majorUnits.abs();

/// [words] as they should be read out: "−USD 20" is "minus 20 US dollars".
///
/// A screen reader spells a code letter by letter and passes over a minus.
/// Anything that is not money is left as it was, so a whole sentence can be
/// handed over.
String spoken(String words) => words
    .replaceAllMapped(_named, (match) {
      final [sign, code, figure] = match.groups([1, 2, 3]);
      final said = currencyName(code!, one: figure == '1');
      return '${sign == '−' ? 'minus ' : ''}$figure $said';
    })
    .replaceAllMapped(
      RegExp(r'\bper (PKR|USD|SAR)\b'),
      (match) => 'per ${currencyName(match[1]!, one: true)}',
    );

final _named = RegExp(r'([−+])?\b(PKR|USD|SAR)[ \u00A0](\d(?:[\d,.]*\d)?)');

/// A currency in words, "US dollars": for a screen reader, and wherever one is
/// chosen by somebody who may not know its code.
String currencyName(String code, {bool one = false}) {
  final name = switch (code) {
    'PKR' => 'Pakistani rupee',
    'USD' => 'US dollar',
    'SAR' => 'Saudi riyal',
    _ => null,
  };
  return name == null
      ? code
      : one
      ? name
      : '${name}s';
}

/// The same in one word, "dollars", for when which country's goes without
/// saying.
String currencyWord(String code, {bool one = false}) =>
    currencyName(code, one: one).split(' ').last;
