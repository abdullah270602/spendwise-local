import 'dart:math' as math;

import '../home_savings.dart';
import '../month_view.dart';

/// Where a coin can be. [air] is not in the picture.
enum Place { air, left, aside, gone }

/// One coin changing place, once, on one day.
class CoinMove {
  CoinMove({
    required this.coin,
    required this.from,
    required this.to,
    required this.fromSlot,
    required this.toSlot,
    required this.before,
  });

  final int coin;
  final Place from, to;
  final int fromSlot, toSlot;

  /// The same coin's move before this one, and the one after.
  final CoinMove? before;
  CoinMove? after;

  /// 0 not begun, 1 landed; and how fast it is going.
  double at = 0;
  double speed = 0;

  /// Seconds since it last touched down.
  double rested = 9;
}

/// What stands where on one evening, in whole coins. Together they are
/// [came], unless more has gone than there was: then [hole] is by how much.
typedef Evening = ({
  int came,
  int left,
  int aside,
  int gone,
  int marked,
  double hole,
});

const Evening nothing = (
  came: 0,
  left: 0,
  aside: 0,
  gone: 0,
  marked: 0,
  hole: 0,
);

/// The month in coins: so many for everything that came in, and every move
/// one of them makes, in order.
class MonthCoins {
  /// Every day of the period.
  MonthCoins(MonthView view) : this._(_count(view));

  /// Only the way from how it stood to how it stands.
  MonthCoins.told(Evening from, Evening to)
    : this._([_whole(from), _whole(to)]);

  static Evening _whole(Evening e) => (
    came: math.max(e.hole > 0 ? e.came : 0, e.left + e.aside + e.gone),
    left: e.left,
    aside: e.aside,
    gone: e.gone,
    marked: e.marked,
    hole: e.hole,
  );

  MonthCoins._(this.evenings) {
    final piles = {for (final place in Place.values) place: <int>[]};
    final last = <int, CoinMove>{};
    var coins = 0, arrived = 0;
    for (final evening in evenings) {
      void move(Place from, Place to) {
        final fromSlot = piles[from]!.length - 1;
        final coin = from == Place.air ? coins++ : piles[from]!.removeLast();
        final next = CoinMove(
          coin: coin,
          from: from,
          to: to,
          fromSlot: from == Place.air ? 0 : fromSlot,
          toSlot: piles[to]!.length,
          before: last[coin],
        );
        last[coin]?.after = next;
        last[coin] = next;
        moves.add(next);
        if (to != Place.air) piles[to]!.add(coin);
      }

      final left = piles[Place.left]!;
      final want = {Place.aside: evening.aside, Place.gone: evening.gone};
      // What came in lands on the left first, even if it leaves the same day.
      while (arrived < evening.came) {
        move(Place.air, Place.left);
        arrived++;
      }
      for (final MapEntry(key: place, value: count) in want.entries) {
        while (piles[place]!.length > count) {
          move(place, Place.left);
        }
      }
      for (final MapEntry(key: place, value: count) in want.entries) {
        while (piles[place]!.length < count) {
          move(left.isEmpty ? Place.air : Place.left, place);
        }
      }
      while (left.length > evening.left) {
        move(Place.left, Place.air);
      }
      while (left.length < evening.left) {
        move(Place.air, Place.left);
      }
      ends.add(moves.length);
    }
  }

  /// Coins the largest amount of the period is counted in. Enough to show a
  /// twentieth, few enough to be seen as coins.
  static const count = 20;

  final List<Evening> evenings;
  final moves = <CoinMove>[];

  /// How many moves have been made by the end of each day.
  final ends = <int>[];

  static List<Evening> _count(MonthView view) {
    var most = math.max(1, view.wholeOf(view.on(null)));
    for (final at in view.evenings) {
      most = math.max(most, math.max(view.wholeOf(at), at.spent));
    }
    // Rounding may not empty a place that has something in it.
    int coins(int minor) =>
        minor <= 0 ? 0 : math.max(1, (minor * count / most).round());
    return [
      for (final at in view.evenings)
        () {
          final kept = view.leftOf(at);
          final came = coins(view.wholeOf(at));
          var aside = coins(view.asideOf(at)), gone = coins(at.spent);
          var left = 0;
          if (kept >= 0) {
            // What is left is whatever the others leave of what came in, so
            // the places always add up to it.
            left = came - aside - gone;
            while (left < (kept > 0 ? 1 : 0) && (aside > 1 || gone > 1)) {
              aside > gone ? aside-- : gone--;
              left++;
            }
            if (kept == 0 && left > 0) {
              aside > gone ? aside += left : gone += left;
              left = 0;
            }
            left = math.max(left, kept > 0 ? 1 : 0);
          }
          return (
            came: came,
            left: left,
            aside: aside,
            gone: gone,
            marked: view.style == HomeSavingsStyle.divided
                ? math.min(left, coins(math.min(at.saved, at.kept)))
                : 0,
            hole: view.hasShare ? math.max(0, -kept) * count / most : 0.0,
          );
        }(),
    ];
  }
}
