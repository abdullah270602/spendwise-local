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

  /// What could not be put in the ledger yet, by whose it is and in what
  /// currency.
  static final _loose = Expando<Map<String, HomeStood>>();

  /// Whose Home has been on the screen since the app was opened.
  static final _shown = Expando<bool>();

  static bool shownBefore(Object? whose) =>
      whose != null && _shown[whose] == true;
  static void showing(Object? whose) {
    if (whose != null) _shown[whose] = true;
  }

  static String _key(String currency) => 'home_stood_$currency';

  /// How [view] was when it was last looked at, or null when it never was.
  static HomeStood? of(MonthView view) {
    final whose = view.memory;
    if (whose == null) return null;
    final currency = view.figures.currency;
    var last = _loose[whose]?[currency];
    if (last == null && whose is SpendWiseViewModel) {
      last = _read(whose.uiViewPreference(_key(currency)));
    }
    return last?.stretch == view.stretch ? last : null;
  }

  /// Keeps this as what was last seen, once the frame is over.
  void keepFor(Object whose, String currency) {
    (_loose[whose] ??= {})[currency] = this;
    SchedulerBinding.instance.addPostFrameCallback((_) => keep(whose));
  }

  /// Puts what is still loose in the ledger.
  static void keep(Object whose) {
    if (whose is! SpendWiseViewModel) return;
    _loose[whose]?.removeWhere(
      (currency, stood) => _write(whose, currency, stood._words),
    );
  }

  /// There is nothing on Home now, so what comes next comes to an empty table.
  static void forget(SpendWiseViewModel whose, String currency) {
    _loose[whose]?.remove(currency);
    if ((whose.uiViewPreference(_key(currency)) ?? '').isEmpty) return;
    SchedulerBinding.instance.addPostFrameCallback(
      (_) => _write(whose, currency, ''),
    );
  }

  static bool _write(SpendWiseViewModel whose, String currency, String words) {
    try {
      return whose.uiKeepQuietly(_key(currency), words);
    } catch (_) {
      // The ledger is being erased or closed. All that is lost is where the
      // next look would have begun.
      return true;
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
