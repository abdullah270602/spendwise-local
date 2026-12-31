import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollCacheExtent;

import '../../app/currencies.dart';
import '../../app/motion.dart';
import '../../app/theme.dart';
import '../../core/brands.dart';
import '../../domain/domain.dart' show CategoryClassifier, NotificationParser;
import '../../widgets/entry_mark.dart';
import '../../widgets/shape_kit.dart';
import '../dashboard/dashboard_screen.dart' show dayName;
import '../shell/spendwise_view_model.dart';
import '../transactions/entry_row.dart';
import 'category_ranking.dart' show SpentFigure;
import 'spending_analytics.dart';

/// Who [entry] was paid to, the same for every way the banks print them: one
/// company by its mark, anybody else by the name a filing rule is kept under.
///
/// Two names are not one because the first is the start of the second: that is
/// as often two people as it is a shop cut short.
String payeeOf(TransactionViewData entry) {
  if (brandAsset(entry.title) case final brand?) return brand;
  final name = NotificationParser.readableName(entry.title) ?? entry.title;
  final plain = CategoryClassifier.normalize(name);
  return plain.length < 2 ? name.trim().toLowerCase() : plain;
}

/// What a category's figure on Insights was added up from, gathered by who
/// was paid, and the place to put it right.
///
/// Not the Ledger filtered to a category, which lists it by day: here a name
/// is one line however often it was paid, because that is how a category that
/// is wrong is wrong. The figure is always the sum of the lines under it.
class CategoryEntriesScreen extends StatefulWidget {
  const CategoryEntriesScreen({
    super.key,
    required this.viewModel,
    required this.currency,
    required this.category,
    required this.resolution,
    required this.tone,
  });

  final SpendWiseViewModel viewModel;
  final String currency;
  final String category;
  final AnalyticsResolution resolution;

  /// The category's own, as it was drawn on the screen this came from.
  final Color tone;

  @override
  State<CategoryEntriesScreen> createState() => _CategoryEntriesScreenState();
}

class _CategoryEntriesScreenState extends State<CategoryEntriesScreen> {
  /// More than this at once is a different list, not a change to this one.
  static const _few = 4;

  /// Every entry there is, instead of the period Insights was on.
  bool _ever = false;

  /// Names that were opened to what was paid to them.
  final _open = <String>{};

  /// Everybody who has stood in this list, in the order they stand in, with
  /// what was paid to them. One that has left keeps its place, so that Undo
  /// puts it back there and nothing else moves meanwhile.
  var _payees = <String, Map<String, TransactionViewData>>{};

  /// The entries in it now.
  var _here = <String>{};

  SpendWiseViewModel get _model => widget.viewModel;

  void _look({required bool ever}) => setState(() {
    _ever = ever;
    _payees = {};
    _here = {};
  });

  static int _sum(Iterable<TransactionViewData> entries) =>
      entries.fold(0, (sum, item) => sum + item.amount.minorUnits.abs());

  List<TransactionViewData> _left(String payee) => [
    for (final entry in _payees[payee]!.values)
      if (_here.contains(entry.id)) entry,
  ];

  /// Takes [entries] in, and answers whether too much changed to be shown
  /// changing.
  bool _take(List<TransactionViewData> entries) {
    final first = _payees.isEmpty, was = _here;
    final before = {
      for (final payee in _payees.keys)
        if (_left(payee).isNotEmpty) payee,
    };
    final byPayee = <String, List<TransactionViewData>>{};
    for (final entry in entries) {
      (byPayee[payeeOf(entry)] ??= []).add(entry);
    }
    if (!byPayee.keys.every(_payees.containsKey)) {
      final sums = byPayee.map((payee, own) => MapEntry(payee, _sum(own)));
      _payees = {
        for (final payee
            in byPayee.keys.toList()
              ..sort((a, b) => sums[b]!.compareTo(sums[a]!)))
          payee: _payees[payee] ?? {},
      };
    }
    _here = {for (final entry in entries) entry.id};
    for (final MapEntry(key: payee, value: known) in _payees.entries) {
      final own = {for (final it in byPayee[payee] ?? const []) it.id: it};
      // One that was renamed has gone to stand under its new name.
      known.removeWhere((id, _) => _here.contains(id) && !own.containsKey(id));
      final all = [
        ...{...known, ...own}.values,
      ]..sort((a, b) => b.occurredAt.compareTo(a.occurredAt));
      known
        ..clear()
        ..addEntries(all.map((it) => MapEntry(it.id, it)));
    }
    if (first) return true;
    var lines = 0;
    for (final payee in _payees.keys) {
      final here = byPayee.containsKey(payee);
      if (here != before.contains(payee)) {
        lines++;
      } else if (here && _open.contains(payee)) {
        lines += _payees[payee]!.keys
            .where((id) => _here.contains(id) != was.contains(id))
            .length;
      }
    }
    return lines > _few;
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(widget.category)),
    body: AnimatedBuilder(animation: _model, builder: _list),
  );

  Widget _list(BuildContext context, Widget? _) {
    // Asked again each time, so an entry filed elsewhere from here leaves.
    final all = SpendingAnalytics.everSpentOn(
      widget.category,
      _model.transactions,
      widget.currency,
    );
    final period = SpendingAnalytics.calculate(
      transactions: _model.transactions,
      currency: widget.currency,
      resolution: widget.resolution,
      category: widget.category,
    ).entriesFor(widget.category, all);
    final entries = _ever ? all : period;
    final still = _take(entries);
    final marks = EntryMarks(_model);
    final payees = _payees.keys.toList();
    return ListView.builder(
      key: ValueKey(_ever),
      // What is out of sight is not built, so it cannot move what is in it.
      scrollCacheExtent: const ScrollCacheExtent.pixels(0),
      padding: EdgeInsets.fromLTRB(
        SpendWiseTheme.gutter,
        4,
        SpendWiseTheme.gutter,
        32 + MediaQuery.viewPaddingOf(context).bottom,
      ),
      itemCount: payees.length + 2,
      itemBuilder: (context, index) {
        if (index == 0) return _lead(entries, more: all.length - period.length);
        if (index > payees.length) return _nothing(entries.isEmpty, still);
        final payee = payees[index - 1];
        return _Room(
          key: ValueKey(payee),
          here: _left(payee).isNotEmpty,
          still: still,
          child: _payee(payee, marks, still),
        );
      },
    );
  }

  Widget _lead(List<TransactionViewData> entries, {required int more}) {
    final period = widget.resolution.shortLabel.toLowerCase();
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Eyebrow(_ever ? 'Spent, all time' : 'Spent, $period'),
          const SizedBox(height: 4),
          SpentFigure(
            _sum(entries),
            currency: _model.keepsManyCurrencies ? widget.currency : null,
          ),
          if (_ever || more > 0)
            TextButton(
              style: TextButton.styleFrom(
                padding: EdgeInsets.zero,
                alignment: Alignment.centerLeft,
                foregroundColor: SpendWiseColors.fg,
              ),
              onPressed: () => _look(ever: !_ever),
              child: Text(
                _ever
                    ? 'Show only ${widget.resolution.within}'
                    : 'Show all ${entries.length + more} entries',
              ),
            ),
        ],
      ),
    );
  }

  Widget _nothing(bool empty, bool still) => _Room(
    here: empty,
    still: still,
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Nothing is left in ${widget.category}.',
            style: SpendWiseType.statement,
          ),
          const SizedBox(height: 20),
          FilledButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Back to Insights'),
          ),
        ],
      ),
    ),
  );

  String _day(TransactionViewData entry) {
    final at = entry.occurredAt.toLocal();
    return at.year == DateTime.now().year
        ? dayName(at)
        : '${dayName(at)} ${at.year}';
  }

  static String _meta(List<String> parts) =>
      parts.where((part) => part.isNotEmpty).join(' · ');

  /// Somebody paid once is that entry. Somebody paid more often is a line that
  /// opens to them, and stays one while they are filed one by one.
  Widget _payee(String payee, EntryMarks marks, bool still) {
    final known = _payees[payee]!.values.toList();
    if (known case [final only]) {
      return EntryRow(
        viewModel: _model,
        entry: only,
        marks: marks,
        tone: widget.tone,
        meta: _meta([_day(only), only.accountName]),
      );
    }
    final left = _left(payee);
    // Leaving, it is still drawn as it was.
    final own = left.isEmpty ? known : left;
    final open = _open.contains(payee);
    return Column(
      children: [
        Semantics(
          expanded: open,
          child: RegisterRow(
            name: own.first.title,
            meta: own.length == 1 ? '1 payment' : '${own.length} payments',
            amount: _model.wordsFor(
              MoneyViewData(_sum(own), currency: widget.currency),
            ),
            amountColor: SpendWiseColors.spend,
            mark: marks.of(_faceOf(own), widget.tone),
            onTap: () =>
                setState(() => open ? _open.remove(payee) : _open.add(payee)),
          ),
        ),
        _Room(
          here: open,
          child: Padding(
            padding: const EdgeInsets.only(left: 54, bottom: 10),
            child: Column(
              children: [
                for (final entry in known)
                  _Room(
                    key: ValueKey(entry.id),
                    here: left.isEmpty || _here.contains(entry.id),
                    still: still,
                    child: EntryRow(
                      viewModel: _model,
                      entry: entry,
                      name: _day(entry),
                      meta: _meta([
                        if (entry.title != own.first.title) entry.title,
                        entry.accountName,
                      ]),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  /// The newest of [own], without its bank when they were not all paid from
  /// there.
  static TransactionViewData _faceOf(List<TransactionViewData> own) {
    final it = own.first;
    if (own.every((other) => other.accountId == it.accountId)) return it;
    return TransactionViewData(
      id: it.id,
      title: it.title,
      subtitle: it.subtitle,
      amount: it.amount,
      kind: it.kind,
      occurredAt: it.occurredAt,
      category: it.category,
    );
  }
}

/// [child] with its room, which closes up when it is not [here] and opens
/// again when it is: the words go before the room and come after it, as they
/// do in the Ledger.
class _Room extends StatefulWidget {
  const _Room({
    super.key,
    required this.here,
    this.still = false,
    required this.child,
  });

  final bool here;

  /// Changes at once.
  final bool still;
  final Widget child;

  @override
  State<_Room> createState() => _RoomState();
}

class _RoomState extends State<_Room> with SingleTickerProviderStateMixin {
  late final _clock = AnimationController(
    vsync: this,
    duration: Motion.base,
    reverseDuration: Motion.base + const Duration(milliseconds: 60),
    value: widget.here ? 1 : 0,
  );
  late final _room = CurvedAnimation(
    parent: _clock,
    curve: Motion.curve,
    reverseCurve: Interval(0, 5 / 6, curve: Motion.curve.flipped),
  );
  late final _ink = CurvedAnimation(
    parent: _clock,
    curve: const Interval(.27, .8),
    reverseCurve: const Interval(2 / 3, 1),
  );

  @override
  void didUpdateWidget(_Room oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.here == oldWidget.here) return;
    if (widget.still || Motion.reduced(context)) {
      _clock.value = widget.here ? 1 : 0;
    } else {
      widget.here ? _clock.forward() : _clock.reverse();
    }
  }

  @override
  void dispose() {
    _room.dispose();
    _ink.dispose();
    _clock.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => IgnorePointer(
    ignoring: !widget.here,
    child: ExcludeSemantics(
      excluding: !widget.here,
      child: AnimatedBuilder(
        animation: _clock,
        builder: (context, _) => _clock.isDismissed
            ? const SizedBox(width: double.infinity)
            : ClipRect(
                clipBehavior: _clock.isCompleted ? Clip.none : Clip.hardEdge,
                child: Align(
                  alignment: Alignment.topCenter,
                  heightFactor: _room.value,
                  child: Opacity(opacity: _ink.value, child: widget.child),
                ),
              ),
      ),
    ),
  );
}
