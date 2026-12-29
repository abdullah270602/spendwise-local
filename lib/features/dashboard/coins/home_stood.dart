import 'dart:convert';

import 'package:flutter/scheduler.dart';

import '../../shell/spendwise_view_model.dart';
import '../month_view.dart';
import 'month_coins.dart';

/// How Home last stood in one currency, so that the next look at it begins
/// there and shows only what has happened since.
class HomeStood {
  const HomeStood(this.stretch, this.sum, this.coins);

  /// The period it was a picture of. Another one is not what this became.
  final String stretch;
  final MonthSum sum;
  final Evening coins;

  /// What is not in the ledger yet, by currency. All of this belongs to the
  /// ledger that was open, never to the app: after an erase there is another
  /// one, and nothing seen of the last is known of it.
  static final _loose = Expando<Map<String, HomeStood>>();

  /// The ledger that has been on Home since the app was opened, by whose.
  static final _shown = Expando<Object>();

  static bool shownBefore(MonthView view) =>
      view.memory != null && identical(_shown[view.memory!], view.book);
  static void showing(MonthView view) {
    if (view.memory case final whose?) _shown[whose] = view.book;
  }

  static String _key(String currency) => 'home_stood_$currency';

  /// How [view] was when it was last looked at, or null when it never was.
  static HomeStood? of(MonthView view) {
    final whose = view.memory, book = view.book;
    if (whose == null || book == null) return null;
    final currency = view.figures.currency;
    var last = _loose[book]?[currency];
    if (last == null && whose is SpendWiseViewModel) {
      last = _read(whose.uiViewPreference(_key(currency)));
    }
    return last?.stretch == view.stretch ? last : null;
  }

  /// Keeps this as what was last seen of [view], once the frame is over.
  void keepFor(MonthView view) {
    final book = view.book;
    if (book == null) return;
    (_loose[book] ??= {})[view.figures.currency] = this;
    SchedulerBinding.instance.addPostFrameCallback((_) => keep(view));
  }

  /// Puts what is still loose in the ledger. A view model that has none to put
  /// it in holds on to it here.
  static void keep(MonthView view) {
    final whose = view.memory, book = view.book;
    if (whose is! QuietLedger || book == null) return;
    final loose = _loose[book];
    _loose[book] = null;
    loose?.forEach(
      (currency, stood) => _write(whose, book, currency, stood._words),
    );
  }

  /// There is nothing on Home now, so what comes next comes to an empty table.
  static void forget(SpendWiseViewModel whose, String currency) {
    final book = whose.uiBook;
    _loose[book]?.remove(currency);
    if (whose is! QuietLedger ||
        (whose.uiViewPreference(_key(currency)) ?? '').isEmpty) {
      return;
    }
    SchedulerBinding.instance.addPostFrameCallback(
      (_) => _write(whose as QuietLedger, book, currency, ''),
    );
  }

  static void _write(
    QuietLedger whose,
    Object book,
    String currency,
    String words,
  ) {
    try {
      whose.keepQuietly(_key(currency), words, book: book);
    } catch (_) {
      // The ledger is being erased or closed. All that is lost is where the
      // next look would have begun.
    }
  }

  String get _words => jsonEncode([
    stretch,
    [sum.received, sum.spent, sum.kept, sum.saved, sum.exchanged],
    [coins.came, coins.left, coins.aside, coins.gone, coins.marked],
    coins.hole,
  ]);

  static HomeStood? _read(String? words) {
    if (words == null || words.isEmpty) return null;
    try {
      final [String stretch, List sum, List coins, num hole] =
          jsonDecode(words) as List;
      final [int received, int spent, int kept, int saved, int exchanged] = sum;
      final [int came, int left, int aside, int gone, int marked] = coins;
      // More than any month can be counted in is not one that was counted.
      const most = MonthCoins.count * 2;
      if (coins.any((it) => it as int < 0 || it > most) ||
          !(hole >= 0 && hole <= most)) {
        return null;
      }
      return HomeStood(
        stretch,
        (
          received: received,
          spent: spent,
          kept: kept,
          saved: saved,
          exchanged: exchanged,
        ),
        (
          came: came,
          left: left,
          aside: aside,
          gone: gone,
          marked: marked,
          hole: hole.toDouble(),
        ),
      );
    } catch (_) {
      return null;
    }
  }
}
