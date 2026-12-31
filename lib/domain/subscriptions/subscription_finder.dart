import '../categories/category_classifier.dart' show digitalServices;
import 'payee_reading.dart';
import 'subscription.dart';

/// Finds the subscriptions in [charges]. [answers] is what the owner has said
/// about a subscription's key: true, it is one; false, it is not. [byHand] is
/// whether they pay it themselves, where they have said; otherwise a last
/// payment that was sent, not taken, says so.
///
/// Payments are sorted into families by who took them, strung into chains
/// that step by a week, a month or a year at a steady price, and each chain
/// is then judged. A wrong entry costs more than a missing one, so whatever
/// is in doubt is left out.
List<Subscription> findSubscriptions(
  List<SubscriptionCharge> charges, {
  required DateTime now,
  Map<String, bool> answers = const {},
  Map<String, bool> byHand = const {},
}) {
  final today = _day(now);
  final all = [
    for (final charge in charges)
      if (charge.minor > 0 && !_day(charge.at).isAfter(today)) _Item(charge),
  ]..sort((a, b) => a.charge.at.compareTo(b.charge.at));

  final families = <String, List<_Item>>{};
  final nameless = <_Item>[];
  for (final item in all) {
    if (item.reading.isNameless) {
      if (!item.isEveryday) nameless.add(item);
    } else if (item.reading.kind != PayeeKind.credit) {
      (families[item.reading.family] ??= []).add(item);
    }
  }

  final found = <_Chain>[];
  for (final family in families.values.expand(_byName)) {
    final digital = family.where((item) => item.isDigital).toList();
    if (digital.isNotEmpty) {
      final pool = [...digital, ...nameless]
        ..sort((a, b) => a.charge.at.compareTo(b.charge.at));
      _collect(pool, found);
    }
    final rest = family.where((item) => !item.isDigital).toList();
    final plain = rest.where((item) => !item.isEveryday).toList();
    if (plain.length > 2) _collect(plain, found);
    // A busy shop may still sell one thing by the month. Only a charge that
    // keeps the same price and the same minute gives it away.
    final byPrice = <(int, String), List<_Item>>{};
    for (final item in rest) {
      (byPrice[(item.charge.minor, item.charge.currency)] ??= []).add(item);
    }
    for (final same in byPrice.values) {
      if (same.length > 1 && same.length < 40) _collectClockwork(same, found);
    }
  }
  _collect([
    for (final item in nameless)
      if (item.isDigital) item,
  ], found);

  // The longest and steadiest chain has first claim on a payment.
  found.sort((a, b) {
    final byLength = b.items.length.compareTo(a.items.length);
    if (byLength != 0) return byLength;
    final byCost = a.cost.compareTo(b.cost);
    if (byCost != 0) return byCost;
    return a.items.first.charge.at.compareTo(b.items.first.charge.at);
  });
  final taken = <_Item>{};
  final kept = <_Chain>[];
  for (final chain in found) {
    if (chain.items.any(taken.contains)) continue;
    taken.addAll(chain.items);
    kept.add(chain);
  }

  _addPlanChanges(families.values, taken, kept);
  _addSingles(families.values, taken, kept, today);
  final joined = _joinResumed(kept);
  return _finish(joined, all, answers, byHand, today);
}

/// The key [findSubscriptions] files a payee under when only its name is
/// known. Answering true to it adds a payment that was not detected.
String subscriptionKeyFor(String payee) => readPayee(payee).key;

/// Splits a family into those whose names could be one another cut short.
/// Sorted, a name is followed at once by everything that starts with it.
Iterable<List<_Item>> _byName(List<_Item> family) {
  final byProduct = <String, List<_Item>>{};
  for (final item in family) {
    (byProduct[item.reading.product] ??= []).add(item);
  }
  final groups = <List<_Item>>[];
  String? root;
  for (final product in byProduct.keys.toList()..sort()) {
    if (root == null || !product.startsWith(root)) {
      root = product;
      groups.add([]);
    }
    groups.last.addAll(byProduct[product]!);
  }
  for (final group in groups) {
    group.sort((a, b) => a.charge.at.compareTo(b.charge.at));
  }
  return groups;
}

const _everyday = {
  '',
  'Food & dining',
  'Groceries',
  'Transport',
  'Fuel',
  'Shopping',
  'Health & medical',
  'Travel',
  'Home',
  'Government & taxes',
  'Fines',
  ..._personal,
};

const _personal = {
  'Family',
  'Gifts & charity',
  'Lent out',
  'Borrowed',
  'Held for someone',
  'Cash withdrawal',
};

final _saysSubscription = RegExp(
  r'\b(subscr\w*|membership|annual|yearly)\b',
  caseSensitive: false,
);
final _saysYearly = RegExp(r'\b(annual|yearly)\b', caseSensitive: false);

class _Item {
  _Item(this.charge)
    : reading = _readingOf(charge),
      day = _day(charge.at),
      saysYearly = _saysYearly.hasMatch('${charge.payee} ${charge.hint}');

  final SubscriptionCharge charge;
  final PayeeReading reading;
  final DateTime day;
  final bool saysYearly;

  /// [day] as a plain count, for the comparisons made thousands of times.
  late final int number = _number(day);
  late final bool isMonthEnd = _addDays(day, 1).day == 1;

  bool get isKnown =>
      reading.kind == PayeeKind.subscriptions ||
      reading.kind == PayeeKind.mixed;

  late final bool saysSubscription =
      !_personal.contains(charge.category) &&
      _saysSubscription.hasMatch('${charge.payee} ${charge.hint}');

  late final bool isDigital =
      isKnown || saysSubscription || charge.category == digitalServices;

  bool get isEveryday => _everyday.contains(charge.category);

  /// How far apart two prices are, as a share of the smaller. Null across
  /// currencies: the ledger holds no rates to compare them with.
  double? priceGap(_Item other) {
    if (charge.currency != other.charge.currency) return null;
    final a = charge.minor, b = other.charge.minor;
    return (a - b).abs() / (a < b ? a : b);
  }
}

/// Reads the entry's own name, unless the alert says more: the entry has
/// none, or has the company without the product ("Company*Product"). A name
/// the owner typed over the alert's is theirs, and stands.
PayeeReading _readingOf(SubscriptionCharge charge) {
  final own = readPayee(charge.payee);
  if (charge.hint.isEmpty) return own;
  final payee = charge.payee.trim().toLowerCase();
  final hint = charge.hint.trim().toLowerCase();
  final continues =
      hint.startsWith(payee) &&
      hint.substring(payee.length).trimLeft().startsWith('*');
  return own.isNameless || continues ? readPayee(charge.hint) : own;
}

class _Chain {
  _Chain(this.items, this.cycle) {
    for (final item in items) {
      _note(item.reading);
    }
  }

  final List<_Item> items;
  final SubscriptionCycle cycle;
  double cost = 0;
  int skipped = 0;

  /// The furthest any payment fell from its day.
  int drift = 0;
  bool sure = false;

  _Item get last => items.last;

  /// The name that says most, the latest of equals.
  _Item get best {
    int weight(_Item item) => item.reading.isNameless
        ? 0
        : item.reading.key.isEmpty
        ? 1
        : item.reading.product.isEmpty
        ? 2
        : 3;
    return items.reduce((a, b) => weight(b) >= weight(a) ? b : a);
  }

  /// The fullest name so far. The others are all the start of it, so
  /// fitting this one is fitting them all.
  PayeeReading? _fullest;

  bool fits(_Item item) => _fullest?.fits(item.reading) ?? true;

  void add(_Item item) {
    items.add(item);
    _note(item.reading);
  }

  void _note(PayeeReading reading) {
    if (reading.isNameless) return;
    if (reading.product.length >= (_fullest?.product.length ?? 0)) {
      _fullest = reading;
    }
  }

  /// The [steps]th renewal after the last payment.
  DateTime due([int steps = 1]) {
    final last = items.last.day;
    if (cycle == SubscriptionCycle.weekly) return _addDays(last, 7 * steps);
    final months = cycle == SubscriptionCycle.monthly ? 1 : 12;
    final day = _renewalDay();
    // The renewal the last payment was for, which it may have missed by a
    // day or two either side of a month's end.
    var base = _monthDay(last.year, last.month, day);
    for (final other in [-1, 1]) {
      final near = _monthDay(last.year, last.month + other, day);
      if (_apart(near, last) < _apart(base, last)) base = near;
    }
    return _monthDay(base.year, base.month + months * steps, day);
  }

  /// The day of the month most payments fall on. A payment on the last day
  /// of a short month stands for a later day that month does not have.
  int _renewalDay() {
    // The last year of payments: a day can move, and old ones would hold it.
    final recent = items.length > 12 ? items.sublist(items.length - 12) : items;
    final latest = recent.fold(0, (a, b) => b.day.day > a ? b.day.day : a);
    final counts = <int, int>{};
    var best = items.last.day.day;
    var most = 0;
    for (final item in recent.reversed) {
      final day = item.isMonthEnd ? latest : item.day.day;
      final count = counts[day] = (counts[day] ?? 0) + 1;
      if (count > most) {
        most = count;
        best = day;
      }
    }
    return best;
  }
}

DateTime _day(DateTime at) => DateTime.utc(at.year, at.month, at.day);
DateTime _addDays(DateTime day, int days) => day.add(Duration(days: days));
int _number(DateTime day) =>
    day.millisecondsSinceEpoch ~/ Duration.millisecondsPerDay;
int _apart(DateTime a, DateTime b) => a.difference(b).inDays.abs();

DateTime _monthDay(int year, int month, int day) {
  final length = DateTime.utc(year, month + 1, 0).day;
  return DateTime.utc(year, month, day < length ? day : length);
}

void _collect(List<_Item> pool, List<_Chain> into) {
  final digital = pool.any((item) => item.isDigital);
  for (final cycle in SubscriptionCycle.values) {
    // Only a month is enough to go on when the payee is nobody known.
    if (!digital && cycle != SubscriptionCycle.monthly) continue;
    // Starting again from the middle of a long chain only finds its tail.
    final passed = <_Item>{};
    for (var i = 0; i < pool.length; i++) {
      if (passed.contains(pool[i])) continue;
      final chain = _follow(pool, i, cycle);
      if (chain == null) continue;
      if (chain.items.length > 12) passed.addAll(chain.items);
      if (_accept(chain, pool)) into.add(chain);
    }
  }
}

/// Strings together the payments that follow [start] at [cycle]'s pace.
_Chain? _follow(List<_Item> pool, int start, SubscriptionCycle cycle) {
  final chain = _Chain([pool[start]], cycle);
  final slack = switch (cycle) {
    SubscriptionCycle.weekly => 1,
    SubscriptionCycle.monthly => 3,
    SubscriptionCycle.yearly => 7,
  };
  var from = start + 1;
  while (true) {
    int? bestIndex;
    var bestCost = double.infinity;
    var bestDrift = 0;
    var bestSteps = 1;
    for (var steps = 1; steps <= 2 && bestIndex == null; steps++) {
      // Measured from the usual day and from the last payment, whichever is
      // kinder: a plan of thirty days slides, one that ran late does not.
      final due = chain.due(steps);
      final last = chain.last.day;
      final after = switch (cycle) {
        SubscriptionCycle.weekly => due,
        SubscriptionCycle.monthly => _monthDay(
          last.year,
          last.month + steps,
          last.day,
        ),
        SubscriptionCycle.yearly => _monthDay(
          last.year + steps,
          last.month,
          last.day,
        ),
      };
      final dueOn = _number(due), afterOn = _number(after);
      final latest = (dueOn > afterOn ? dueOn : afterOn) + slack;
      final earliest = _firstOn(
        pool,
        (dueOn < afterOn ? dueOn : afterOn) - slack,
      );
      for (var i = earliest < from ? from : earliest; i < pool.length; i++) {
        final item = pool[i];
        if (item.number > latest) break;
        final a = (item.number - dueOn).abs();
        final b = (item.number - afterOn).abs();
        final drift = a < b ? a : b;
        if (drift > slack) continue;
        final price = _priceCost(chain, item, drift);
        if (price == null || !chain.fits(item)) continue;
        final cost = price + drift + (steps - 1) * 4;
        if (cost < bestCost) {
          bestIndex = i;
          bestCost = cost;
          bestDrift = drift;
          bestSteps = steps;
        }
      }
    }
    if (bestIndex == null) break;
    chain
      ..add(pool[bestIndex])
      ..cost += bestCost
      ..skipped += bestSteps - 1;
    if (bestDrift > chain.drift) chain.drift = bestDrift;
    from = bestIndex + 1;
  }
  return chain.items.length > 1 ? chain : null;
}

/// The index of the first payment on or after [day].
int _firstOn(List<_Item> pool, int day) {
  var low = 0, high = pool.length;
  while (low < high) {
    final middle = (low + high) >> 1;
    if (pool[middle].number < day) {
      low = middle + 1;
    } else {
      high = middle;
    }
  }
  return low;
}

/// How much [item]'s price counts against it following [chain], or null when
/// it cannot be the same subscription.
double? _priceCost(_Chain chain, _Item item, int drift) {
  final before = chain.items.reversed
      .where((own) => own.charge.currency == item.charge.currency)
      .firstOrNull;
  // ponytail: a change of currency is taken on trust, resting on the name and
  // the day. Compare properly if the ledger ever stores exchange rates.
  if (before == null) {
    final trusted =
        item.isDigital &&
        !item.reading.isNameless &&
        !chain.last.reading.isNameless;
    return trusted && drift <= 2 ? 3 : null;
  }
  final gap = before.priceGap(item)!;
  if (item.reading.isNameless || before.reading.isNameless) {
    return gap <= .015 ? 1 + gap * 50 : null;
  }
  if (gap <= .08) return gap * 50;
  if (drift > 2) return null;
  final only = item.reading.kind == PayeeKind.subscriptions;
  if (gap <= .6 && (only || chain.items.length > 2)) return 5 + gap;
  // A trial's token first charge.
  final rose = item.charge.minor > before.charge.minor;
  return only && rose && chain.items.length == 1 ? 8 : null;
}

/// Whether [chain] is a subscription, given everything else in [pool].
bool _accept(_Chain chain, List<_Item> pool) {
  final n = chain.items.length;
  final best = chain.best;
  final digital = chain.items.any((item) => item.isDigital);
  if (chain.skipped * 2 >= n) return false;
  if (chain.items.any((item) => item.saysYearly) &&
      chain.cycle != SubscriptionCycle.yearly) {
    return false;
  }
  if (chain.cycle == SubscriptionCycle.weekly && n < 4) return false;
  if (best.reading.isNameless && (n > 2 ? chain.drift > 2 : chain.drift > 1)) {
    return false;
  }

  // The same payee's other payments. A second charge of the same size within
  // days is a double charge, once; more of them are purchases.
  final from = chain.items.first.number - 31;
  final until = _number(chain.due(2));
  final own = chain.items.toSet();
  var alike = 0, others = 0, doubled = 0;
  for (var i = _firstOn(pool, from); i < pool.length; i++) {
    final item = pool[i];
    if (item.number > until) break;
    if (own.contains(item)) continue;
    if (item.reading.isNameless != best.reading.isNameless) continue;
    if (!chain.fits(item)) continue;
    if (item.reading.product == best.reading.product) others++;
    if ((chain.last.priceGap(item) ?? 1) > .08) continue;
    final isDouble = chain.items.any(
      (own) =>
          (own.number - item.number).abs() <= 3 &&
          (own.priceGap(item) ?? 1) <= .01,
    );
    if (isDouble && doubled == 0) {
      doubled++;
    } else {
      alike++;
      if (alike * 3 > n) return false;
    }
  }
  if (best.reading.isStore &&
      best.reading.product.isNotEmpty &&
      others * 2 > n) {
    return false;
  }

  if (digital) {
    // Two payments a month apart happen by chance to anyone who buys often,
    // or whose company also sells things once.
    if (n == 2 && others > n) return false;
    if (n == 2 && best.reading.kind != PayeeKind.subscriptions) {
      final gap = chain.items.first.priceGap(chain.last) ?? 0;
      if (chain.drift > 2 || gap > .03) return false;
    }
    chain.sure = !best.reading.isNameless && (n > 2 || chain.drift < 2);
    return true;
  }
  // Nobody known. It has to look like a machine did it: a person paying a
  // person picks round figures and any hour of the day.
  if (best.reading.isNameless || n < 3) return false;
  if (chain.drift > 2 || others * 3 > n) return false;
  final round = chain.items.every((item) => item.charge.minor % 10000 == 0);
  if (round && !_sameClock(chain.items, 120)) return false;
  chain.sure = n > 3 && best.charge.category != 'Other';
  return true;
}

void _collectClockwork(List<_Item> same, List<_Chain> into) {
  if (same.any((item) => _personal.contains(item.charge.category))) return;
  final groups = <String, List<_Item>>{};
  for (final item in same) {
    (groups[item.reading.key] ??= []).add(item);
  }
  for (final group in groups.values) {
    if (group.length < 2 || !_sameClock(group, 10)) continue;
    final chain = _follow(group, 0, SubscriptionCycle.monthly);
    if (chain == null ||
        chain.items.length != group.length ||
        chain.skipped > 0 ||
        chain.drift > 1) {
      continue;
    }
    chain.sure = group.length > 2;
    into.add(chain);
  }
}

/// Whether every payment came within [minutes] of the first by the clock.
/// Midnight is what an entry with no time carries, so it proves nothing.
bool _sameClock(List<_Item> items, int minutes) {
  int clock(_Item item) => item.charge.at.hour * 60 + item.charge.at.minute;
  final first = clock(items.first);
  return items.every((item) {
    final gap = (clock(item) - first).abs();
    return clock(item) != 0 && (gap < 720 ? gap : 1440 - gap) <= minutes;
  });
}

int _grace(SubscriptionCycle cycle) => switch (cycle) {
  SubscriptionCycle.weekly => 2,
  SubscriptionCycle.monthly => 4,
  SubscriptionCycle.yearly => 10,
};

/// A plan moved up or down is the same subscription at another price, and
/// moving up in the middle of a month moves the day as well. The payments then
/// keep neither a price nor a day, which is all a chain has to go on.
///
/// Only for a company known to sell subscriptions. One that also sells things
/// once can look like this by chance, so there it is asked, not told.
void _addPlanChanges(
  Iterable<List<_Item>> families,
  Set<_Item> taken,
  List<_Chain> kept,
) {
  for (final family in families) {
    final byKey = <String, List<_Item>>{};
    for (final item in family) {
      if (item.isKnown && !item.reading.isStore) {
        (byKey[item.reading.key] ??= []).add(item);
      }
    }
    for (final MapEntry(:key, value: items) in byKey.entries) {
      final own = [
        for (final chain in kept)
          if (chain.items.any((item) => item.reading.key == key)) chain,
      ];
      if (own.any((chain) => chain.cycle != SubscriptionCycle.monthly)) {
        continue;
      }
      _Chain? longest;
      for (var i = 0; i < items.length; i++) {
        final chain = _followPlans(items, i);
        if (chain != null &&
            chain.items.length > (longest?.items.length ?? 0)) {
          longest = chain;
        }
      }
      if (longest == null) continue;
      // What was found by price and day is only ever added to.
      final all = longest.items.toSet();
      if (own.any((chain) => !chain.items.every(all.contains)) ||
          own.any((chain) => chain.items.length == all.length) ||
          longest.items.any(
            (item) =>
                taken.contains(item) &&
                !own.any((chain) => chain.items.contains(item)),
          )) {
        continue;
      }
      // Somebody who buys often has two a month apart without meaning to.
      final from = longest.items.first.number;
      final among = items.where((item) => item.number >= from).length;
      if (among > longest.items.length * 2) continue;
      longest.sure =
          own.any((chain) => chain.sure) ||
          items.last.reading.kind == PayeeKind.subscriptions;
      kept
        ..removeWhere(own.contains)
        ..add(longest);
      taken.addAll(longest.items);
    }
  }
}

/// Follows a plan from payment [start], through every change of price: on to
/// the next month's day, or failing that to a dearer payment before it, from
/// which the days are counted anew. Null unless it opens with a full month
/// and changes at least once; an unchanging one is found by price.
_Chain? _followPlans(List<_Item> items, int start) {
  var latest = _Chain([items[start]], SubscriptionCycle.monthly);
  final earlier = <_Item>[];
  var changed = false;
  var from = start + 1;
  while (true) {
    final due = _number(latest.due());
    final last = latest.last.charge;
    int? renewal, move;
    for (var i = from; i < items.length; i++) {
      final item = items[i];
      if (item.number > due + 2) break;
      if (item.number >= due - 2) {
        final apart = (item.number - due).abs();
        if (renewal == null || apart < (items[renewal].number - due).abs()) {
          renewal = i;
        }
      } else if (item.charge.currency == last.currency &&
          item.charge.minor > last.minor * 1.08 &&
          (move == null || item.charge.minor > items[move].charge.minor)) {
        move = i;
      }
    }
    final next = renewal ?? move;
    if (next == null) break;
    if (renewal == null && earlier.isEmpty && latest.items.length < 2) {
      return null;
    }
    if ((latest.last.priceGap(items[next]) ?? 0) > .08) changed = true;
    if (renewal != null) {
      latest.add(items[renewal]);
    } else {
      earlier.addAll(latest.items);
      latest = _Chain([items[next]], SubscriptionCycle.monthly);
    }
    from = next + 1;
  }
  if (!changed) return null;
  return earlier.isEmpty
      ? latest
      : _Resumed(_Chain(earlier, SubscriptionCycle.monthly), latest);
}

/// One payment so far, to a company that sells little else or with a text
/// that says what it is. Dropped once its renewal fails to come.
void _addSingles(
  Iterable<List<_Item>> families,
  Set<_Item> taken,
  List<_Chain> kept,
  DateTime today,
) {
  for (final family in families) {
    final byKey = <String, List<_Item>>{};
    for (final item in family) {
      (byKey[item.reading.key] ??= []).add(item);
    }
    for (final items in byKey.values) {
      final last = items.last;
      if (taken.contains(last)) continue;
      final yearly = last.saysYearly && last.isDigital;
      final likely =
          last.saysSubscription ||
          last.reading.kind == PayeeKind.subscriptions ||
          // Most of what Apple bills a card for renews, and it never says.
          last.reading.name == 'Apple';
      if (!likely) continue;
      final chain = _Chain([
        last,
      ], yearly ? SubscriptionCycle.yearly : SubscriptionCycle.monthly);
      if (today.isAfter(_addDays(chain.due(), _grace(chain.cycle)))) continue;
      final crowded = items.any((item) {
        if (item == last || taken.contains(item)) return false;
        if (_apart(item.day, last.day) > 50) return false;
        // A trial's token charge a few days before the real one.
        return last.reading.kind != PayeeKind.subscriptions ||
            (item.priceGap(last) ?? 0) < 3 ||
            item.charge.minor > last.charge.minor;
      });
      final running = kept.any(
        (own) =>
            own.best.reading.key == last.reading.key &&
            !last.day.isAfter(_addDays(own.due(), _grace(own.cycle))),
      );
      if (!crowded && !running) kept.add(chain);
    }
  }
}

/// A subscription stopped and taken up again, or moved to another day, is
/// one subscription with a gap in it.
List<_Chain> _joinResumed(List<_Chain> chains) {
  chains.sort(
    (a, b) => a.items.first.charge.at.compareTo(b.items.first.charge.at),
  );
  final joined = <_Chain>[];
  for (final chain in chains) {
    final reading = chain.best.reading;
    final at = joined.indexWhere(
      (own) =>
          reading.key.isNotEmpty &&
          chain.items.first.isKnown &&
          own.best.reading.key == reading.key &&
          own.cycle == chain.cycle &&
          own.last.day.isBefore(chain.items.first.day),
    );
    if (at < 0) {
      joined.add(chain);
      continue;
    }
    final earlier = joined[at];
    // Dated from the later run alone: the day may have moved.
    joined[at] = _Resumed(earlier, chain)..sure = earlier.sure || chain.sure;
  }
  return joined;
}

class _Resumed extends _Chain {
  _Resumed(_Chain earlier, this.latest)
    : super([...earlier.items, ...latest.items], latest.cycle);

  final _Chain latest;

  @override
  DateTime due([int steps = 1]) => latest.due(steps);
}

/// Every payment for one thing the owner pays themselves. They pay early, late
/// or not at all, so there is no pace to follow: the next is due a week, a
/// month or a year after the last.
class _HandPaid extends _Chain {
  _HandPaid(super.items, super.cycle);

  factory _HandPaid.of(List<_Item> own) {
    // A bottle of water from the same gym is not its membership.
    final last = own.last;
    final dearest = own
        .where(
          (item) =>
              item.charge.currency == last.charge.currency &&
              _apart(item.day, last.day) < 100,
        )
        .fold(0, (most, i) => i.charge.minor > most ? i.charge.minor : most);
    final paid = [
      for (final item in own)
        if (item.charge.currency == last.charge.currency &&
            item.charge.minor * 2 >= dearest)
          item,
    ];
    final gaps = [
      for (var i = 1; i < paid.length; i++) paid[i].number - paid[i - 1].number,
    ]..sort();
    final usual = gaps.isEmpty ? 30 : gaps[gaps.length ~/ 2];
    return _HandPaid(
      paid,
      paid.last.saysYearly || usual > 200
          ? SubscriptionCycle.yearly
          : usual < 11 && paid.length > 3
          ? SubscriptionCycle.weekly
          : SubscriptionCycle.monthly,
    );
  }

  @override
  DateTime due([int steps = 1]) => switch (cycle) {
    SubscriptionCycle.weekly => _addDays(last.day, 7 * steps),
    SubscriptionCycle.monthly => _monthDay(
      last.day.year,
      last.day.month + steps,
      last.day.day,
    ),
    SubscriptionCycle.yearly => _monthDay(
      last.day.year + steps,
      last.day.month,
      last.day.day,
    ),
  };
}

List<Subscription> _finish(
  List<_Chain> chains,
  List<_Item> all,
  Map<String, bool> answers,
  Map<String, bool> byHand,
  DateTime today,
) {
  final result = <Subscription>[];
  final used = <String>{};

  void add(_Chain chain, String key) {
    used.add(key);
    final answer = answers[key];
    final next = chain.due();
    final hand = byHand[key] ?? chain.last.charge.sent;
    // Another whole renewal gone by; for a yearly one, six weeks is enough.
    final over = chain.cycle == SubscriptionCycle.yearly
        ? _addDays(next, 45)
        : chain.due(2);
    final state = !today.isBefore(over)
        ? SubscriptionState.ended
        : today.isAfter(hand ? next : _addDays(next, _grace(chain.cycle)))
        ? SubscriptionState.late
        : SubscriptionState.active;
    final sure = answer ?? chain.sure;
    // Nobody needs asking about a guess that has already stopped.
    if (answer == false || !sure && state == SubscriptionState.ended) return;
    result.add(
      Subscription(
        key: key,
        name: chain.best.reading.name,
        cycle: chain.cycle,
        state: state,
        charges: List.unmodifiable([
          for (final item in chain.items) item.charge,
        ]),
        nextAt: DateTime(next.year, next.month, next.day),
        sure: sure,
        byHand: hand,
      ),
    );
  }

  // What the owner said is one, and pays themselves, is read from all its
  // payments. A chain would keep only those that came on time.
  final handPaid = <String, List<_Item>>{};
  for (final MapEntry(:key, :value) in answers.entries) {
    if (!value || key.isEmpty) continue;
    final own = all.where((item) => item.reading.key == key).toList();
    if (own.isNotEmpty && (byHand[key] ?? own.last.charge.sent)) {
      handPaid[key] = own;
    }
  }
  chains.removeWhere((chain) => handPaid.containsKey(chain.best.reading.key));

  // Whichever was recognised first keeps the plain key, so a second product
  // from the same company cannot take it over when it turns up.
  chains.sort((a, b) {
    DateTime seen(_Chain chain) =>
        chain.items[chain.items.length > 1 ? 1 : 0].charge.at;
    return seen(a).compareTo(seen(b));
  });
  for (final chain in chains) {
    final named = chain.items
        .map((item) => item.reading)
        .where((reading) => reading.key.isNotEmpty);
    final first = chain.items.first.day.toIso8601String().substring(0, 10);
    final family = named.firstOrNull?.family ?? chain.best.reading.family;
    // An answer given while a payment's product was still unsaid was filed
    // under the date, and has to be found again once it is said.
    final keys = [
      for (final reading in named) reading.key,
      '${family.isEmpty ? 'unnamed' : family}~$first',
    ].where((key) => !used.contains(key)).toList();
    if (keys.isEmpty) continue;
    add(chain, keys.where(answers.containsKey).firstOrNull ?? keys.first);
  }

  // What the owner says is one and the finder would not have said.
  for (final MapEntry(:key, :value) in answers.entries) {
    if (!value || key.isEmpty || used.contains(key)) continue;
    if (handPaid[key] case final own?) {
      add(_HandPaid.of(own), key);
      continue;
    }
    final own = all.where((item) => item.reading.key == key).toList();
    if (own.isEmpty) continue;
    _Chain? longest;
    for (final cycle in SubscriptionCycle.values) {
      for (var i = 0; i < own.length; i++) {
        final chain = _follow(own, i, cycle);
        if (chain == null ||
            chain.items.length <= (longest?.items.length ?? 1) ||
            cycle == SubscriptionCycle.weekly && chain.items.length < 4) {
          continue;
        }
        longest = chain;
      }
    }
    final yearly = own.last.saysYearly;
    add(
      longest ??
          _Chain([
            own.last,
          ], yearly ? SubscriptionCycle.yearly : SubscriptionCycle.monthly),
      key,
    );
  }

  int rank(Subscription item) => item.state.index;
  return result..sort((a, b) {
    final byState = rank(a).compareTo(rank(b));
    if (byState != 0) return byState;
    final byDay = a.nextAt.compareTo(b.nextAt);
    return byDay != 0 ? byDay : a.key.compareTo(b.key);
  });
}
