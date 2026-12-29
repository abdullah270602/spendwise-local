import 'dart:math' as math;

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../../app/motion.dart';
import '../shell/spendwise_view_model.dart';

/// The entries of the Ledger under their days, and under their months when
/// asked.
///
/// A row that comes while it is looked at opens its room first and then
/// appears in it, and one that goes fades and lets the rest close up, its day
/// with it when it was the last. That is for a few rows on the screen: a crowd
/// changes at once, and so does whatever is out of sight, without moving the
/// page by it.
class LedgerList extends StatefulWidget {
  const LedgerList({
    super.key,
    required this.lead,
    required this.entries,
    required this.row,
    required this.day,
    this.month,
    required this.empty,
    required this.foot,
  });

  /// What stands over the entries.
  final Widget lead;

  /// Newest first.
  final List<TransactionViewData> entries;
  final Widget Function(TransactionViewData entry) row;

  /// The line over a day, and over a month, given what is under it.
  final Widget Function(DateTime day, List<TransactionViewData> rows) day;
  final Widget Function(DateTime month, List<TransactionViewData> rows)? month;

  /// Instead of entries, when there are none.
  final Widget empty;

  /// Room left under the last of them.
  final double foot;

  @override
  State<LedgerList> createState() => _LedgerListState();
}

/// An entry on a day. Moved to another day, it has left the one and come to
/// the other.
typedef _Spot = (DateTime day, String id);

/// A row, or the line over a day or a month.
class _Piece {
  _Piece([this.entry]);

  TransactionViewData? entry;
  final key = GlobalKey();

  /// False while it is only still to be seen going.
  bool here = true;
  _Move? move;
}

class _LedgerListState extends State<LedgerList> with TickerProviderStateMixin {
  /// More than this at once is a different list, not a change to this one.
  static const _few = 4;

  final _view = GlobalKey();
  final _rows = <_Spot, _Piece>{};
  final _heads = <DateTime, _Piece>{};
  final _months = <DateTime, _Piece>{};

  /// Every day in order, with the rows still going in their old places.
  var _days = <DateTime, List<_Piece>>{};

  final _scroll = _Scroll();

  @override
  void initState() {
    super.initState();
    _days = _grouped((spot, entry) => _rows[spot] = _Piece(entry));
    _name();
  }

  @override
  void dispose() {
    for (final piece in _pieces) {
      piece.move?.dispose();
    }
    _scroll.dispose();
    super.dispose();
  }

  Iterable<_Piece> get _pieces =>
      _rows.values.followedBy(_heads.values).followedBy(_months.values);

  Map<DateTime, List<_Piece>> _grouped(
    _Piece Function(_Spot spot, TransactionViewData entry) piece,
  ) {
    final days = <DateTime, List<_Piece>>{};
    for (final entry in widget.entries) {
      final at = entry.occurredAt.toLocal();
      final day = DateTime(at.year, at.month, at.day);
      (days[day] ??= []).add(piece((day, entry.id), entry));
    }
    return days;
  }

  static DateTime _monthOf(DateTime day) => DateTime(day.year, day.month);

  /// A line over every day and month there is, and none over any there is not.
  void _name() {
    final months = {for (final day in _days.keys) _monthOf(day)};
    for (final (lines, wanted) in [(_heads, _days.keys), (_months, months)]) {
      lines.removeWhere((at, piece) {
        final gone = !wanted.contains(at);
        if (gone) piece.move?.dispose();
        return gone;
      });
      for (final at in wanted) {
        lines[at] ??= _Piece();
      }
    }
  }

  @override
  void didUpdateWidget(LedgerList oldWidget) {
    super.didUpdateWidget(oldWidget);
    final came = <_Piece>{}, before = _days, had = _rows.length;
    final next = _grouped((spot, entry) {
      final known = _rows[spot];
      final piece = known ?? _Piece(entry);
      if (known == null || !known.here) came.add(piece);
      return _rows[spot] = piece..entry = entry;
    });
    final kept = {for (final rows in next.values) ...rows};
    final gone = {
      for (final piece in _rows.values)
        if (piece.here && !kept.contains(piece)) piece,
    };
    if (came.isEmpty && gone.isEmpty) return;

    final calm = !Motion.reduced(context) && came.length + gone.length <= _few;
    // All of this is read off the list as it still stands.
    final seen = {
      for (final MapEntry(key: day, value: rows) in before.entries)
        for (final piece in rows)
          if (gone.contains(piece) && _seen(day, piece)) piece,
    };
    final going = calm ? seen : const <_Piece>{};
    final left = {
      for (final piece in _rows.values)
        if (!piece.here && !came.contains(piece) || going.contains(piece))
          piece,
    };
    // A day that has not changed keeps its own list, which is how it is told
    // from one that has.
    _days = _merged(next, before, left).map(
      (day, rows) => MapEntry(day, switch (before[day]) {
        final was? when listEquals(was, rows) => was,
        _ => rows,
      }),
    );
    final coming = {
      if (calm)
        for (final piece in came)
          if (had == 0 || piece.move != null || _opensInSight(piece)) piece,
    };
    // What changes at once in front of whoever is looking may move the page.
    _scroll.hold =
        !calm && seen.isNotEmpty || came.difference(coming).any(_opensInSight)
        ? null
        : _holding(before, kept, came.difference(coming), gone);

    final wasDay = {for (final it in _heads.entries) it.key: it.value.here};
    final wasMonth = {for (final it in _months.entries) it.key: it.value.here};
    _rows.removeWhere((_, piece) {
      final drop = !kept.contains(piece) && !left.contains(piece);
      if (drop) piece.move?.dispose();
      return drop;
    });
    for (final piece in going) {
      _send(piece, here: false);
    }
    for (final piece in came) {
      coming.contains(piece) ? _send(piece, here: true) : _stand(piece);
    }
    _name();
    // A line goes with the last thing under it and comes with the first.
    void follow(
      Map<DateTime, _Piece> lines,
      Map<DateTime, bool> was,
      bool Function(DateTime at, _Piece row, DateTime day) under,
    ) {
      for (final MapEntry(key: at, value: line) in lines.entries) {
        final own = [
          for (final MapEntry(key: day, value: rows) in _days.entries)
            for (final piece in rows)
              if (under(at, piece, day)) piece,
        ];
        final here = own.any((piece) => piece.here);
        if (here == (was[at] ?? false)) continue;
        here && !own.any(coming.contains)
            ? _stand(line)
            : _send(line, here: here);
      }
    }

    follow(_heads, wasDay, (at, _, day) => at == day);
    follow(_months, wasMonth, (at, _, day) => at == _monthOf(day));
  }

  /// [next], with each of [left] where it stood among its neighbours.
  static Map<DateTime, List<_Piece>> _merged(
    Map<DateTime, List<_Piece>> next,
    Map<DateTime, List<_Piece>> before,
    Set<_Piece> left,
  ) {
    if (left.isEmpty) return next;
    final days = {
      ...next,
      for (final MapEntry(key: day, value: rows) in before.entries)
        if (rows.any(left.contains)) day: [...?next[day]],
    };
    for (final MapEntry(key: day, value: rows) in before.entries) {
      final now = days[day];
      if (now == null) continue;
      var at = 0;
      for (final piece in rows) {
        if (left.contains(piece)) {
          now.insert(at++, piece);
        } else {
          final stands = now.indexOf(piece);
          if (stands >= 0) at = stands + 1;
        }
      }
    }
    return {
      for (final day in days.keys.toList()..sort((a, b) => b.compareTo(a)))
        day: days[day]!,
    };
  }

  void _send(_Piece piece, {required bool here}) {
    piece.here = here;
    (piece.move ??= _Move(this, () => _landed(piece), open: !here)).to(here);
  }

  void _stand(_Piece piece) {
    piece
      ..here = true
      ..move?.dispose()
      ..move = null;
  }

  void _landed(_Piece piece) {
    if (piece.here || piece.entry == null) return;
    setState(() {
      piece.move?.dispose();
      _rows.removeWhere((_, it) => it == piece);
      _days = {
        for (final MapEntry(key: day, value: rows) in _days.entries)
          if (!rows.contains(piece))
            day: rows
          else if (rows.length > 1)
            day: [...rows]..remove(piece),
      };
      _name();
    });
  }

  // ---- what is in sight --------------------------------------------------

  /// Where [key] is in the window, or null when it is not built.
  Rect? _place(GlobalKey? key) {
    final box = _boxOf(key);
    final view = _view.currentContext?.findRenderObject();
    if (box is! RenderBox || view is! RenderBox) return null;
    if (!box.attached || !box.hasSize || !view.hasSize) return null;
    return box.localToGlobal(Offset.zero, ancestor: view) & box.size;
  }

  double get _tall =>
      (_view.currentContext!.findRenderObject()! as RenderBox).size.height;

  /// How far down the line over [day] reaches, which may be holding the top.
  double _under(DateTime day) => _place(_heads[day]?.key)?.bottom ?? 0;

  bool _seen(DateTime day, _Piece piece) {
    final at = _place(piece.key);
    return at != null && at.bottom > _under(day) + 1 && at.top < _tall;
  }

  /// Whether the place where [piece] is about to open is in the window.
  bool _opensInSight(_Piece piece) {
    final all = [
      for (final MapEntry(key: day, value: rows) in _days.entries)
        for (final row in rows) (day, row),
    ];
    final at = all.indexWhere((it) => it.$2 == piece);
    final day = all[at].$1;
    for (final (own, row) in all.skip(at + 1)) {
      final next = _place(row.key);
      if (next == null) break;
      if (own == day) return next.top >= _under(day) - 1 && next.top < _tall;
      final line = _place(_heads[own]?.key) ?? next;
      return line.top >= 0 && line.top < _tall;
    }
    for (final (_, row) in all.take(at).toList().reversed) {
      final last = _place(row.key);
      if (last == null) break;
      return last.bottom > 0 && last.bottom < _tall;
    }
    return false;
  }

  /// The first row in the window that stays, and where it is. What changes
  /// over it out of sight must leave it there.
  _Hold? _holding(
    Map<DateTime, List<_Piece>> before,
    Set<_Piece> kept,
    Set<_Piece> added,
    Set<_Piece> gone,
  ) {
    for (final MapEntry(key: day, value: rows) in before.entries) {
      for (final piece in rows) {
        if (!kept.contains(piece)) continue;
        final at = _place(piece.key);
        if (at == null || at.top < _under(day) - 1 || at.top >= _tall) continue;
        int over(Iterable<_Piece> all, Set<_Piece> of) =>
            all.takeWhile((it) => it != piece).where(of.contains).length;
        return _Hold(
          piece.key,
          at.top,
          at.height *
              (over(_days.values.expand((it) => it), added) -
                  over(before.values.expand((it) => it), gone)),
        );
      }
    }
    return null;
  }

  // ---- drawing -------------------------------------------------------------

  Widget _row(_Piece piece) =>
      _Room(key: piece.key, piece: piece, child: widget.row(piece.entry!));

  List<TransactionViewData> _counted(Iterable<_Piece> rows) => [
    for (final piece in rows)
      if (piece.here) piece.entry!,
  ];

  Widget _dayLine(DateTime day) => _Room(
    key: _heads[day]!.key,
    piece: _heads[day]!,
    child: widget.day(day, _counted(_days[day]!)),
  );

  // A SliverList loses count of what it has scrolled past when that changes, so
  // each is begun again when what it holds does. The rows are carried over.

  /// Days one under the other, each built whole as it comes into view.
  // ponytail: begun again, it lays out every day down to the one on screen.
  Widget _wholeDays(List<DateTime> days) => SliverList.builder(
    key: ValueKey(Object.hashAll(days)),
    itemCount: days.length,
    itemBuilder: (context, index) => Column(
      key: ValueKey(days[index]),
      children: [
        _dayLine(days[index]),
        for (final piece in _days[days[index]]!) _row(piece),
      ],
    ),
  );

  List<Widget> _entries() {
    final days = _days.keys.toList();
    if (widget.month case final month?) {
      return [
        for (final at in {for (final day in days) _monthOf(day)})
          () {
            final own = [
              for (final day in days)
                if (_monthOf(day) == at) day,
            ];
            final line = _months[at]!;
            return SliverMainAxisGroup(
              key: ValueKey(at),
              slivers: [
                PinnedHeaderSliver(
                  child: _Room(
                    piece: line,
                    child: month(
                      at,
                      _counted(own.expand((day) => _days[day]!)),
                    ),
                  ),
                ),
                _wholeDays(own),
              ],
            );
          }(),
      ];
    }
    // ponytail: a pinned day costs a sliver that is built whether or not it is
    // on screen, so years of ledger scroll with plain headers.
    if (days.length > 62) return [_wholeDays(days)];
    return [
      for (final day in days)
        SliverMainAxisGroup(
          key: ValueKey(day),
          slivers: [
            PinnedHeaderSliver(child: _dayLine(day)),
            SliverList.builder(
              key: ObjectKey(_days[day]),
              itemCount: _days[day]!.length,
              itemBuilder: (context, index) => _row(_days[day]![index]),
            ),
          ],
        ),
    ];
  }

  @override
  Widget build(BuildContext context) => CustomScrollView(
    key: _view,
    // Two lists exist while one leaves; they cannot share a controller.
    controller: _scroll,
    keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
    slivers: [
      SliverToBoxAdapter(child: widget.lead),
      if (_days.isEmpty) SliverToBoxAdapter(child: widget.empty),
      ..._entries(),
      SliverToBoxAdapter(child: SizedBox(height: widget.foot)),
    ],
  );
}

/// One piece coming or going. It starts from wherever the last one left it, so
/// it can turn round.
class _Move extends ChangeNotifier {
  _Move(TickerProvider vsync, VoidCallback landed, {required bool open})
    : room = open ? 1 : 0,
      ink = open ? 1 : 0 {
    _clock = AnimationController(vsync: vsync)
      ..addListener(_step)
      ..addStatusListener((status) {
        if (status.isCompleted) landed();
      });
  }

  late final AnimationController _clock;

  /// How much of its height it has, and how much of it can be seen.
  double room, ink;
  double _room = 0, _ink = 0;
  bool _here = true;

  /// The words go before their room does and come after it.
  static const _wait = Duration(milliseconds: 60);

  void to(bool here) {
    _here = here;
    _room = room;
    _ink = ink;
    _clock
      ..stop()
      ..duration = here ? Motion.base : Motion.base + _wait
      ..forward(from: 0);
  }

  void _step() {
    final t = _clock.value;
    final end = _here ? 1.0 : 0.0;
    double way(double from, Curve curve) =>
        from + (end - from) * curve.transform(t);
    room = way(
      _room,
      _here ? Motion.curve : const Interval(1 / 6, 1, curve: Motion.curve),
    );
    ink = way(_ink, _here ? const Interval(.27, .8) : const Interval(0, 1 / 3));
    notifyListeners();
  }

  @override
  void dispose() {
    _clock.dispose();
    super.dispose();
  }
}

/// [child] with as much of its height as its piece has. The same widgets
/// stand around it at rest, so that nothing under it is built again when it
/// moves.
class _Room extends StatelessWidget {
  const _Room({super.key, required this.piece, required this.child});

  final _Piece piece;
  final Widget child;

  @override
  Widget build(BuildContext context) => IgnorePointer(
    ignoring: !piece.here,
    child: ExcludeSemantics(
      excluding: !piece.here,
      child: ListenableBuilder(
        listenable: piece.move ?? const AlwaysStoppedAnimation(1),
        builder: (context, child) {
          final room = piece.move?.room ?? 1;
          return ClipRect(
            clipBehavior: room < 1 ? Clip.hardEdge : Clip.none,
            child: Align(
              alignment: Alignment.topCenter,
              heightFactor: room,
              child: Transform.translate(
                offset: Offset(0, -10 * (1 - room)),
                child: Opacity(opacity: piece.move?.ink ?? 1, child: child),
              ),
            ),
          );
        },
        child: child,
      ),
    ),
  );
}

/// What [key] is drawn as, or null once it has been let go of. Asking its
/// element in so many words is not allowed while the list is being laid out.
RenderObject? _boxOf(GlobalKey? key) =>
    (key?.currentContext as Element?)?.renderObject;

/// A row that is to stay where it is, [top] down the window.
class _Hold {
  _Hold(this.key, this.top, this.guess);

  final GlobalKey key;
  final double top;

  /// About how far it has been moved, for when that is too far for it to have
  /// been built.
  double guess;
  int _tries = 4;

  double moved() {
    if (_tries-- <= 0) return 0;
    final row = _boxOf(key);
    if (row is RenderBox && row.attached && row.hasSize) {
      RenderObject? view = row.parent;
      while (view != null && view is! RenderViewportBase) {
        view = view.parent;
      }
      final way = row.getTransformTo(view);
      if (!way.isZero()) {
        return MatrixUtils.transformPoint(way, Offset.zero).dy - top;
      }
    }
    final by = guess;
    guess = 0;
    return by;
  }
}

/// Scrolls by as much as the row that is held was moved, before any of it is
/// painted.
class _Scroll extends ScrollController {
  _Hold? hold;

  @override
  ScrollPosition createScrollPosition(
    ScrollPhysics physics,
    ScrollContext context,
    ScrollPosition? oldPosition,
  ) => _Place(
    this,
    physics: physics,
    context: context,
    oldPosition: oldPosition,
  );
}

class _Place extends ScrollPositionWithSingleContext {
  _Place(
    this.scroll, {
    required super.physics,
    required super.context,
    super.oldPosition,
  });

  final _Scroll scroll;

  /// Asked at the end of every layout, which is done over when this is false.
  @override
  bool applyContentDimensions(double minScrollExtent, double maxScrollExtent) {
    var by = scroll.hold?.moved() ?? 0;
    // Never past either end, from where it would only spring back.
    by = by < 0
        ? math.max(by, math.min(0, minScrollExtent - pixels))
        : math.min(by, math.max(0, maxScrollExtent - pixels));
    if (by.abs() < .5) {
      scroll.hold = null;
      return super.applyContentDimensions(minScrollExtent, maxScrollExtent);
    }
    correctBy(by);
    return false;
  }
}
