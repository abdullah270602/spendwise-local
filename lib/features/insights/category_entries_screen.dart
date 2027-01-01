import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollCacheExtent;

import '../../app/currencies.dart';
import '../../app/motion.dart';
import '../../app/theme.dart';
import '../../core/brands.dart';
import '../../domain/domain.dart' show CategoryClassifier, NotificationParser;
import '../../widgets/choosing.dart';
import '../../widgets/currency_kit.dart' show typeStacks;
import '../../widgets/entry_mark.dart';
import '../../widgets/shape_kit.dart';
import '../dashboard/dashboard_screen.dart' show dayName;
import '../shell/spendwise_view_model.dart';
import '../transactions/entry_row.dart';
import '../transactions/filing.dart';
import '../transactions/filing_wheel.dart';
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
/// is wrong is wrong. The figure is always the sum of the lines under it, and
/// only what is one of them can be filed from here.
class CategoryEntriesScreen extends StatefulWidget {
  const CategoryEntriesScreen({
    super.key,
    required this.viewModel,
    required this.currency,
    required this.category,
    required this.resolution,
    this.dates,
    required this.tone,
  });

  final SpendWiseViewModel viewModel;
  final String currency;
  final String category;
  final AnalyticsResolution resolution;
  final DateSpan? dates;

  /// The category's own, as it was drawn on the screen this came from.
  final Color tone;

  @override
  State<CategoryEntriesScreen> createState() => _CategoryEntriesScreenState();
}

class _CategoryEntriesScreenState extends State<CategoryEntriesScreen> {
  InsightsPeriod get _period =>
      (resolution: widget.resolution, dates: widget.dates);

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

  late final _marks = _PayeeMarks(
    (payee) => _payees[payee]?.keys.where(_here.contains),
  );

  SpendWiseViewModel get _model => widget.viewModel;

  @override
  void dispose() {
    _marks.dispose();
    super.dispose();
  }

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

  /// What is marked and still in the list.
  List<TransactionViewData> get _marked => [
    for (final own in _payees.values)
      for (final entry in own.values)
        if (_here.contains(entry.id) && _marks.has(entry.id)) entry,
  ];

  /// Holding a line: [id] is its own, a payee's or an entry's.
  void _file(String id, List<TransactionViewData> entries) => askAndFile(
    context,
    _model,
    entries,
    onMore: () {
      _marks.start();
      _marks.toggle(id, TransactionKind.expense);
    },
  );

  Future<void> _fileMarked() async {
    if (await askAndFile(context, _model, _marked) && mounted) _marks.stop();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: Listenable.merge([_model, _marks]),
    builder: (context, _) {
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
        dates: widget.dates,
        category: widget.category,
      ).entriesFor(widget.category, all);
      final entries = _ever ? all : period;
      final still = _take(entries);
      _marks.offered = {for (final entry in entries) entry.id: entry.kind};
      return PopScope(
        canPop: !_marks.on,
        onPopInvokedWithResult: (left, _) => left ? null : _marks.stop(),
        child: Scaffold(
          extendBody: true,
          appBar: AppBar(
            title: Text(widget.category),
            actions: [
              if (entries.isNotEmpty && !_marks.on)
                TextButton(
                  style: TextButton.styleFrom(
                    foregroundColor: SpendWiseColors.fg,
                  ),
                  onPressed: _marks.start,
                  child: const Text('Choose'),
                ),
              const SizedBox(width: SpendWiseTheme.gutter - 12),
            ],
          ),
          bottomNavigationBar: IgnorePointer(
            ignoring: !_marks.on,
            child: AnimatedOpacity(
              opacity: _marks.on ? 1 : 0,
              duration: Motion.of(context, Motion.base),
              child: FloatingFoot(
                child: ChoosingBar(
                  on: _marks.on,
                  count: _marked.length,
                  all: _marks.hasAll,
                  onAll: _marks.toggleAll,
                  onFile: _fileMarked,
                  onLeave: _marks.stop,
                ),
              ),
            ),
          ),
          // Its own context, which knows how tall the bar is.
          body: Builder(
            builder: (context) =>
                _list(context, entries, all.length - period.length, still),
          ),
        ),
      );
    },
  );

  static const _side = EdgeInsets.symmetric(horizontal: SpendWiseTheme.gutter);

  Widget _list(
    BuildContext context,
    List<TransactionViewData> entries,
    int more,
    bool still,
  ) {
    final marks = EntryMarks(_model);
    final payees = _payees.keys.toList();
    return ListView.builder(
      key: ValueKey(_ever),
      // What is out of sight is not built, so it cannot move what is in it.
      scrollCacheExtent: const ScrollCacheExtent.pixels(0),
      padding: EdgeInsets.only(
        top: 4,
        bottom: 16 + MediaQuery.paddingOf(context).bottom,
      ),
      itemCount: payees.length + 2,
      itemBuilder: (context, index) {
        if (index == 0) {
          return Padding(
            padding: _side,
            child: _lead(entries, more: more),
          );
        }
        if (index > payees.length) {
          return Padding(
            padding: _side,
            child: _foot(entries.isEmpty, more, still),
          );
        }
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
    final period = _period.inLine;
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
          if (_ever ? entries.isNotEmpty : more > 0)
            TextButton(
              style: TextButton.styleFrom(
                padding: EdgeInsets.zero,
                alignment: Alignment.centerLeft,
                foregroundColor: SpendWiseColors.fg,
              ),
              onPressed: () => _look(ever: !_ever),
              child: Text(
                _ever
                    ? 'Show only ${_period.within}'
                    : entries.length + more == 1
                    ? 'Show the 1 entry'
                    : 'Show all ${entries.length + more} entries',
              ),
            ),
        ],
      ),
    );
  }

  /// What the figure cannot hold, and that nothing is left when nothing is.
  Widget _foot(bool empty, int more, bool still) {
    final apart = !_ever && more > 0
        ? 0
        : _model.transactions
              .where(
                (it) =>
                    it.category == widget.category &&
                    it.kind == TransactionKind.expense &&
                    !it.isLoanMovement &&
                    !it.countsIn(widget.currency),
              )
              .length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _Room(
          here: empty,
          still: still,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 24),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    !_ever && more > 0
                        ? 'Nothing is left in ${widget.category} from '
                              '${_period.within}.'
                        : 'Nothing is left in ${widget.category}.',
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
          ),
        ),
        if (apart > 0)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Text(
              apart == 1
                  ? 'One more is in another currency, or waits for its cost.'
                  : '$apart more are in other currencies, or wait for their '
                        'cost.',
              style: SpendWiseType.meta,
            ),
          ),
      ],
    );
  }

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
      return Padding(
        padding: _side,
        child: EntryRow(
          viewModel: _model,
          entry: only,
          marks: marks,
          tone: widget.tone,
          meta: _meta([_day(only), only.accountName]),
          choosing: _marks,
          onHold: () => _file(only.id, [only]),
        ),
      );
    }
    final left = _left(payee);
    // Leaving, it is still drawn as it was.
    final own = left.isEmpty ? known : left;
    final open = _open.contains(payee);
    final marked = own.where((entry) => _marks.has(entry.id)).length;
    void turn() =>
        setState(() => open ? _open.remove(payee) : _open.add(payee));
    return Column(
      children: [
        Stack(
          children: [
            Padding(
              padding: _side,
              child: Choosable(
                choosing: _marks,
                id: payee,
                kind: TransactionKind.expense,
                child: MergeSemantics(
                  child: Semantics(
                    expanded: open,
                    child: HoldToFile(
                      viewModel: _model,
                      entries: own,
                      onSheet: () => _file(payee, own),
                      child: RegisterRow(
                        name: own.first.title,
                        meta: marked > 0 && marked < own.length
                            ? '$marked of ${own.length} chosen'
                            : own.length == 1
                            ? '1 payment'
                            : '${own.length} payments',
                        amount: _model.wordsFor(
                          MoneyViewData(_sum(own), currency: widget.currency),
                        ),
                        amountColor: SpendWiseColors.spend,
                        mark: Ticked(
                          choosing: _marks,
                          id: payee,
                          child: marks.of(_faceOf(own), widget.tone),
                        ),
                        onTap: turn,
                        onHold: () => _file(payee, own),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            // Touching the line marks it now, so opening it goes to the edge
            // of the page, where nothing has to move for it.
            if (_marks.on)
              Positioned(
                right: 0,
                top: 0,
                bottom: 0,
                width: kMinInteractiveDimension,
                child: IconButton(
                  onPressed: turn,
                  tooltip:
                      '${open ? 'Close' : 'Open'} the payments to '
                      '${own.first.title}',
                  padding: EdgeInsets.zero,
                  alignment: Alignment.centerRight,
                  icon: AnimatedRotation(
                    turns: open ? .5 : 0,
                    duration: Motion.of(context, Motion.base),
                    curve: Motion.curve,
                    child: Icon(
                      Icons.expand_more_rounded,
                      size: 20,
                      color: SpendWiseColors.dim,
                    ),
                  ),
                ),
              ),
          ],
        ),
        _Room(
          here: open,
          child: Padding(
            // Under the name, or nearly, where large words need the room.
            padding:
                _side +
                EdgeInsets.only(
                  left: typeStacks(context) ? 24 : 54,
                  bottom: 10,
                ),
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
                      choosing: _marks,
                      onHold: () => _file(entry.id, [entry]),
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

/// Marks of entries, where a name is marked by marking all that was paid to it.
class _PayeeMarks extends Choosing {
  _PayeeMarks(this._paid);

  /// The entries under a name, or null when it is not a name.
  final Iterable<String>? Function(String payee) _paid;

  @override
  bool has(String id) => switch (_paid(id)) {
    final own? => own.isNotEmpty && own.every(super.has),
    null => super.has(id),
  };

  @override
  void toggle(String id, TransactionKind kind) {
    final own = _paid(id);
    if (own == null) return super.toggle(id, kind);
    final all = has(id);
    for (final entry in own.toList()) {
      if (super.has(entry) == all) super.toggle(entry, kind);
    }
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
