import 'dart:math' as math;

import '../../dashboard/home_savings.dart';
import '../month_view.dart';

/// Where a coin can be. [air] is not in the picture.
enum Place { air, left, saved, gone }

/// One coin changing place, once, on one day.
class CoinMove {
  CoinMove({
    required this.coin,
    required this.day,
    required this.from,
    required this.to,
    required this.fromSlot,
    required this.toSlot,
    required this.before,
  });

  final int coin, day;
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

  bool sameAs(CoinMove other) =>
      coin == other.coin &&
      day == other.day &&
      from == other.from &&
      to == other.to &&
      fromSlot == other.fromSlot &&
      toSlot == other.toSlot;
}

/// What stands where on one evening, in whole coins.
///
/// Left and gone do not always make [came]: money lent out is neither.
typedef Evening = ({
  int came,
  int left,
  int saved,
  int gone,
  int marked,
  double hole,
});

/// The month in coins: so many for everything that came in, and every move
/// one of them makes, in order.
class MonthCoins {
  /// Every day of the period.
  MonthCoins(MonthView view) : this._(_count(view));

  /// Only how it stands now: what came in, then what was spent of it. Money
  /// that is neither left nor gone is not counted in to be taken out again.
  MonthCoins.told(MonthCoins whole)
    : this._([
        if (whole.evenings.isNotEmpty)
          () {
            final now = whole.evenings.last;
            return (
              came: now.hole > 0 ? now.came : now.left + now.saved + now.gone,
              left: now.left,
              saved: now.saved,
              gone: now.gone,
              marked: now.marked,
              hole: now.hole,
            );
          }(),
      ]);

  MonthCoins._(this.evenings) {
    final piles = {for (final place in Place.values) place: <int>[]};
    final last = <int, CoinMove>{};
    var coins = 0, arrived = 0;
    for (final (day, evening) in evenings.indexed) {
      void move(Place from, Place to) {
        final fromSlot = piles[from]!.length - 1;
        final coin = from == Place.air ? coins++ : piles[from]!.removeLast();
        final next = CoinMove(
          coin: coin,
          day: day,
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
      final want = {Place.saved: evening.saved, Place.gone: evening.gone};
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

  /// Takes over from [told], coin for coin, wherever each has got to.
  void takeOver(MonthCoins told) {
    final from = {
      for (final move in told.moves)
        if (move.after == null) (move.to, move.toSlot): move,
    };
    for (final move in moves) {
      move.at = 1;
    }
    for (final move in moves) {
      if (move.after != null || move.to == Place.air) continue;
      final was = from[(move.to, move.toSlot)];
      if (was == null) continue;
      move
        ..at = was.at
        ..speed = was.speed
        ..rested = was.rested;
      move.before?.at = was.before?.at ?? 1;
    }
  }

  static int _most(MonthView view) {
    var received = 0, spent = 0, most = math.max(1, view.figures.received);
    for (final day in view.trail) {
      received += day.received;
      spent += day.spent;
      most = math.max(most, math.max(received, spent));
    }
    return most;
  }

  static int _coins(int minor, int most) =>
      minor <= 0 ? 0 : math.max(1, (minor * count / most).round());

  static List<Evening> _count(MonthView view) {
    final most = _most(view);
    var received = 0, spent = 0;
    return [
      for (final day in view.trail)
        () {
          received += day.received;
          spent += day.spent;
          final saved = day.saved.clamp(0, math.max(0, day.kept)).toInt();
          final aside = view.style.setsSavingAside ? saved : 0;
          final kept = day.kept - aside;
          final came = _coins(received, most);
          final away = _coins(aside, most);
          var gone = _coins(spent, most);
          // Rounding may not empty a place that has something in it, nor
          // make more coins than came in.
          var left = _coins(kept, most);
          if (kept >= 0) {
            gone = math.min(
              gone,
              math.max(gone > 0 ? 1 : 0, came - away - left),
            );
            left = math.min(
              left,
              math.max(left > 0 ? 1 : 0, came - away - gone),
            );
          }
          return (
            came: came,
            left: left,
            saved: view.style.namesTheSaving ? away : 0,
            gone: gone,
            marked: view.style == HomeSavingsStyle.divided
                ? math.min(left, _coins(saved, most))
                : 0,
            hole: view.hasShare ? math.max(0, -kept) * count / most : 0.0,
          );
        }(),
    ];
  }
}
