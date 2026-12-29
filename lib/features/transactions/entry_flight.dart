import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';

import '../../app/motion.dart';
import '../../app/theme.dart';
import '../../widgets/entry_seat.dart';
import '../accounts/wallet/card_flight.dart';
import '../accounts/wallet/wallet_kit.dart';
import '../shell/spendwise_view_model.dart';
import 'transaction_details_screen.dart';

/// Opens [entry] out of the row it stands in. [row] is any context inside the
/// screen the row is on.
void openEntry(
  BuildContext row,
  SpendWiseViewModel viewModel,
  TransactionViewData entry, {
  VoidCallback? before,
}) {
  final navigator = Navigator.of(row);
  final route = EntryRoute(
    viewModel: viewModel,
    entry: entry,
    from: ModalRoute.of(row),
    still: Motion.reduced(row),
    // At these sizes a row is set in other lines than its page.
    carries: MediaQuery.textScalerOf(row).scale(1) <= 1.3,
  );
  before?.call();
  EntryFlight._flying[entry.id]?._finish();
  navigator.push(route);
}

/// An entry between its row and the head of its page, either way, and in a
/// hand on the way back.
///
/// Its icon, name and figure are drawn once, here, over both; the row and the
/// page leave theirs out until this has come to rest on one of them. Where the
/// two do not say the same thing nothing is carried, and the page fades.
class EntryFlight extends ChangeNotifier implements Pulled {
  EntryFlight(
    TickerProvider vsync, {
    required this.from,
    required this.id,
    required this.still,
    required bool carries,
    required this.over,
    required this.base,
  }) : _carries = carries && !still {
    _mover = Mover(vsync, _step);
    _flying[id] = this;
  }

  /// Never two pictures of one entry.
  static final _flying = <String, EntryFlight>{};

  /// The screen with the row, and the entry.
  final ModalRoute<Object?>? from;
  final String id;

  @override
  final bool still;

  /// What the page is drawn in, before it is moved, and what that stands in
  /// when it is not: the page's end is measured against one, the row's against
  /// the other.
  final RenderObject? Function() over, base;

  /// The top of the page.
  final head = GlobalKey<EntrySeatState>();

  bool _carries;

  /// What is carried: nothing until both ends are known, or if they differ.
  Cargo? get cargo => _cargo;
  Cargo? _cargo;
  EntrySeatState? _row;

  late final Mover _mover;

  /// 0 in the row, 1 on the page.
  final _near = Sprung(0);

  /// How far a hand has the pieces from where they would be without one.
  final _x = Sprung(0), _y = Sprung(0);

  /// How far a hand has cleared the page. Let go of to go back, it clears the
  /// rest of the way.
  final _clear = Sprung(0);

  /// The route's own progress, for what is on the page and only fades.
  late final Animation<double> way;

  /// The marks that say a fact can be changed: there once their facts are.
  late final Animation<double> marks = way.drive(
    CurveTween(curve: const Interval(.97, .999)),
  );

  @override
  final settled = ValueNotifier(false);

  /// Near enough to its place that the page answers a finger.
  final ready = ValueNotifier(false);

  bool _back = false, _held = false, _over = false;

  /// Far enough back that the list can have the finger.
  @override
  bool get gone => _back && _near.at < .3;
  bool get landed => _over;

  double get near => _near.at.clamp(0.0, 1.0);

  static double _in(double from, double to, double at) =>
      ((at - from) / (to - from)).clamp(0.0, 1.0);

  double get _cleared => _clear.at.clamp(0.0, 1.0);

  /// How much of the list is hidden. A long pull lets a little of it through,
  /// once the page is out of its way; one that only fades stays in the way.
  double get ground => still || settled.value
      ? 0
      : _in(0, .3, near) *
            (_cargo == null ? 1 : 1 - .35 * _in(.7, 1, _cleared));

  /// How plainly the page is there, but for what is carried.
  double get page => settled.value
      ? 1
      : still
      ? near
      : _cargo == null
      ? _in(.25, .8, near) * (1 - .3 * _cleared)
      : _in(.5, .92, near) * (1 - _in(0, .85, _cleared));

  /// Where the page is drawn: hung from its icon, so that nothing on it is
  /// ever passed over by what it belongs under.
  Offset get shift => still || settled.value
      ? Offset.zero
      : _cargo == null
      ? _off + Offset(0, 22 * (1 - near))
      : _off + _spot - _place;

  /// Where the pieces are, beside the way they go by themselves.
  Offset get _off => Offset(_x.at, _y.at);

  // ---- in a hand

  Offset _finger = Offset.zero, _grip = Offset.zero;

  /// The highest it can go before it resists: its place, or where it was
  /// caught if that was higher.
  double _top = 0;
  bool _would = false;

  /// How clear the page was when it was taken hold of.
  double _from = 0;

  /// The point that is held to the finger: the middle of the icon.
  Offset get _spot => _cargo?.spot(_shape) ?? Offset.zero;
  Offset get _place => _cargo?.spot(1) ?? Offset.zero;

  Offset get _pulled {
    final by = _finger - _grip - _place;
    return by.dy < _top ? Offset(by.dx, _top + (by.dy - _top) * .25) : by;
  }

  @override
  bool holds(Offset point) {
    final cargo = _cargo;
    if (cargo == null || _lost != null) return false;
    return cargo.bounds(near).shift(_off).inflate(14).contains(point);
  }

  @override
  void hold(Offset point) {
    if (_over || _lost != null) return;
    if (settled.value && _carries) _load();
    _held = true;
    _finger = point;
    _grip = point - _spot - _off;
    _top = math.min(0, (_spot + _off - _place).dy);
    _from = _in(0, 150, _pulled.dy) < _cleared ? _cleared : 0;
    _would = _pulled.dy > CardFlight.enough;
    _unsettle();
    _mover.wake();
  }

  @override
  void drag(Offset by) {
    if (!_held) return;
    _finger += by;
    final far = _pulled.dy;
    if (_would !=
        far > (_would ? CardFlight.enough * .85 : CardFlight.enough)) {
      _would = !_would;
      if (_would) HapticFeedback.selectionClick();
    }
    _follow();
    _mover.wake();
    notifyListeners();
  }

  void _follow() {
    final pulled = _pulled;
    final off = pulled + _place - _spot;
    _x.start(off.dx);
    _y.start(off.dy);

    _clear.start(math.max(_from, _in(0, 150, pulled.dy)));
  }

  @override
  bool release(Offset speed) {
    if (!_held) return _back;
    _held = false;
    _back = CardFlight.sends(speed, _pulled.dy);
    if (still) {
      _back ? _mover.wake() : _arrive();
      return _back;
    }
    if (_pulled.dy < _top) speed = Offset(speed.dx, speed.dy * .25);
    // The way by itself has a speed of its own already.
    final own = speed - (_place - (_cargo?.spot(0) ?? _place)) * _near.speed;
    for (final (part, at) in [(_x, own.dx), (_y, own.dy)]) {
      part
        ..to = 0
        ..start(part.at, speed: at, rate: _rate);
    }
    _near
      ..to = _back ? 0 : 1
      ..start(_near.at, speed: _near.speed, rate: _rate);
    _clear.to = _back ? 1 : 0;
    if (_back) _find();
    _mover.wake();
    return _back;
  }

  // ---- by itself

  static const _rate = 15.0;

  void open() => _mover.wake();

  /// Sends it back to its row from wherever it is.
  void close() {
    if (_back || _over) return;
    if (settled.value && _carries) _load();
    _held = false;
    _back = true;
    _find();
    _unsettle();
    _mover.wake();
  }

  void _unsettle() {
    settled.value = false;
    head.currentState?.away.value = _cargo != null;
  }

  /// How near it was when its row was found to be gone from under it. It stops
  /// there, and clears.
  double? _lost;
  double get _shape => _lost ?? near;

  /// Looks its row up again: it may have moved, been renamed, or gone.
  void _find() {
    if (_cargo == null || _lost != null) return;
    final seat = _seat;
    if (seat == null || !_cargo!.leaves(seat, base()!)) {
      _lost = near;
      _row?._show();
      _row = null;
    } else {
      _take(seat);
    }
  }

  EntrySeatState? get _seat =>
      EntrySeat.on(from, head.currentState?.widget.id ?? id);

  void _take(EntrySeatState seat) {
    if (seat != _row) _row?._show();
    _row = seat..away.value = true;
  }

  /// Takes up what the row and the page both say. Nothing, if they do not.
  void _load() {
    final page = head.currentState, seat = _seat, under = over();
    if (page == null || under == null) return;
    _cargo?.dispose();
    // Scrolled away under the bar, the head of the page has nothing to give.
    final down = Scrollable.maybeOf(page.context)?.position.pixels ?? 0;
    _cargo = seat == null || down > 8
        ? null
        : Cargo.between(seat, page, under, base()!);
    if (_cargo != null) return _take(seat!);
    _row?._show();
    _row = null;
  }

  bool _step(double dt) {
    if (_over) return false;
    if (still) {
      if (_held) return false;
      final by = dt / (Motion.quick.inMicroseconds / 1e6);
      _near.at = (_near.at + (_back ? -by : by)).clamp(0.0, 1.0);
      final rests = _near.at == (_back ? 0 : 1);
      if (rests) _back ? _land() : _arrive();
      notifyListeners();
      return !rests;
    }
    if (_cargo == null && _carries) {
      final page = head.currentContext?.findRenderObject();
      if (page is! RenderBox || !page.hasSize) return true;
      _load();
      if (_cargo == null) _carries = false;
      head.currentState!.away.value = _cargo != null;
    }
    if (_cargo case final cargo?) {
      cargo.follow(over()!);
      if (_back) _find();
    }
    if (_held) {
      _near
        ..to = 1 - .1 * (1 - math.exp(-math.max(0, _pulled.dy) / 90))
        ..step(dt, 30);
      _follow();
      _ready();
      notifyListeners();
      return !_near.rests();
    }
    _near.to = _back ? 0 : 1;
    final all = [_near, _x, _y, _clear];
    for (final part in all) {
      part.step(dt, _rate, eased: true);
    }
    final rests =
        _near.rests(.0005) &&
        _x.rests(.05) &&
        _y.rests(.05) &&
        _clear.rests(.005);
    if (rests) _back ? _land() : _arrive();
    _ready();
    notifyListeners();
    return !rests;
  }

  void _ready() => ready.value = !_back && !_held && _near.at > .9;

  void _arrive() {
    for (final part in [_x, _y, _clear]) {
      part
        ..to = 0
        ..settle();
    }
    _near
      ..to = 1
      ..settle();
    settled.value = ready.value = true;
    head.currentState?.away.value = false;
    notifyListeners();
  }

  /// Is there at once, for another that is about to set off.
  void _finish() {
    _land();
    notifyListeners();
  }

  void _land() {
    if (_over) return;
    _over = true;
    _row?._show();
    _row = null;
  }

  @override
  void dispose() {
    _over = true;
    if (_flying[id] == this) _flying.remove(id);
    _row?._show();
    _cargo?.dispose();
    _mover.dispose();
    settled.dispose();
    ready.dispose();
    super.dispose();
  }
}

extension on EntrySeatState {
  void _show() {
    if (mounted) away.value = false;
  }
}

/// A line of words as one end has it, and where that is.
class _Line {
  _Line(this.box)
    : span = box.text,
      painter = TextPainter(
        text: box.text,
        textAlign: box.textAlign,
        textDirection: box.textDirection,
        textScaler: box.textScaler,
        maxLines: box.maxLines,
        ellipsis: box.overflow == TextOverflow.ellipsis ? '\u2026' : null,
        strutStyle: box.strutStyle,
        locale: box.locale,
      ) {
    final wide = box.constraints;
    painter.layout(
      minWidth: wide.minWidth,
      maxWidth: box.softWrap || box.overflow == TextOverflow.ellipsis
          ? wide.maxWidth
          : double.infinity,
    );
    baseline = painter.computeDistanceToActualBaseline(TextBaseline.alphabetic);
    void look(InlineSpan it, TextStyle? above) {
      final style = above?.merge(it.style) ?? it.style;
      if (it is! TextSpan) return;
      if (it.text?.isNotEmpty ?? false) _set = style?.fontSize ?? 14;
      it.children?.forEach((child) => look(child, style));
    }

    look(span, null);
    _set = box.textScaler.scale(_set);
  }

  final RenderParagraph box;
  final InlineSpan span;
  final TextPainter painter;
  late final double baseline;
  double _set = 14;

  String get words => span.toPlainText();

  Offset at = Offset.zero;
  double scale = 1;

  double get size => _set * scale;
  double get base => at.dy + baseline * scale;

  /// Whether it is still what it was measured from.
  bool get stands => box.attached && box.text == span;

  void find(RenderObject over) {
    if (!box.attached || !box.hasSize) return;
    final (at, scale) = _where(box, over);
    this.at = at;
    this.scale = scale;
  }

  /// Where the letters from [start] to [end] stand in it.
  Rect? letters(int start, int end) {
    Rect? all;
    for (final it in painter.getBoxesForSelection(
      TextSelection(baseOffset: start, extentOffset: end),
    )) {
      all = all?.expandToInclude(it.toRect()) ?? it.toRect();
    }
    return all;
  }

  void dispose() => painter.dispose();
}

(Offset, double) _where(RenderBox box, RenderObject over) {
  final by = box.getTransformTo(over);
  final at = MatrixUtils.transformPoint(by, Offset.zero);
  final across = MatrixUtils.transformPoint(by, const Offset(100, 0));
  return (at, (across.dx - at.dx) / 100);
}

/// The same letters at both ends. Null where an end does not have them.
typedef _Run = ({Rect? row, Rect? page, bool first, bool last});

/// The icon, the name and the figure of an entry, as its row has them and as
/// its page does.
class Cargo {
  Cargo._({
    required this.rowMark,
    required this.pageMark,
    required this._rowName,
    required this._pageName,
    required this._rowSum,
    required this._pageSum,
    required this._rowIcon,
    required this._pageIcon,
  }) {
    // A name cut short in the row is matched by what can be read of it.
    var shared = _pageName.painter
        .getLineBoundary(const TextPosition(offset: 0))
        .end;
    if (_rowName.painter.didExceedMaxLines) {
      final size = _rowName.painter.size;
      shared = math.min(
        shared,
        _rowName.painter
            .getPositionForOffset(Offset(size.width * .8, size.height / 2))
            .offset,
      );
    }
    shared = math.max(1, shared);
    _name = (
      row: _rowName.letters(0, shared),
      page: _pageName.letters(0, shared),
      first: true,
      last: true,
    );
    final row = _parts(_rowSum.words)!, page = _parts(_pageSum.words)!;
    List<int> ends(List<String> it) => [
      0,
      it[0].length,
      it[0].length + it[1].length,
      it.join().length,
    ];
    final (a, b) = (ends(row), ends(page));
    _sum = [
      for (var i = 0; i < 3; i++)
        (
          row: _rowSum.letters(a[i], a[i + 1]),
          page: _pageSum.letters(b[i], b[i + 1]),
          first: i == 0,
          last: i == 2,
        ),
    ];
  }

  /// The icon at each end, drawn again.
  final Widget? rowMark;
  final Widget pageMark;

  final _Line _rowName, _pageName, _rowSum, _pageSum;
  final RenderBox? _rowIcon;
  final RenderBox _pageIcon;
  late final _Run _name;
  late final List<_Run> _sum;

  Rect? _rowFace;
  Rect _pageFace = Rect.zero;

  /// "−", "PKR ", "5,400".
  static List<String>? _parts(String words) {
    final match = RegExp(r'^([−+]?)((?:[A-Z]{3}\u00A0)?)(\d[\d.,]*)$')
        .firstMatch(words);
    return match?.groups([1, 2, 3]).cast<String>();
  }

  static RenderParagraph? _paragraph(Element? element) {
    RenderParagraph? last;
    void look(RenderObject it) =>
        it is RenderParagraph ? last = it : it.visitChildren(look);
    final top = element?.renderObject;
    if (top != null) look(top);
    // What is giving way stands before what takes its place.
    return last;
  }

  static bool _same(RenderParagraph name, RenderParagraph sum, Cargo of) {
    final a = _parts(sum.text.toPlainText());
    final b = _parts(of._pageSum.words);
    return name.text.toPlainText() == of._pageName.words && _agree(a, b);
  }

  static bool _agree(List<String>? row, List<String>? page) =>
      row != null &&
      page != null &&
      row[2] == page[2] &&
      (row[1].isEmpty || row[1] == page[1]) &&
      // One that says which way it went, or neither or only one of them.
      (row[0].isEmpty || page[0].isEmpty || row[0] == page[0]);

  static Cargo? between(
    EntrySeatState row,
    EntrySeatState page,
    RenderObject over,
    RenderObject base,
  ) {
    final a = row.pieces(), b = page.pieces();
    final rowName = _paragraph(a[EntryPiece.name]);
    final pageName = _paragraph(b[EntryPiece.name]);
    final rowSum = _paragraph(a[EntryPiece.amount]);
    final pageSum = _paragraph(b[EntryPiece.amount]);
    final icon = b[EntryPiece.mark]?.renderObject;
    if (rowName == null ||
        pageName == null ||
        rowSum == null ||
        pageSum == null ||
        icon is! RenderBox ||
        rowName.text.toPlainText() != pageName.text.toPlainText() ||
        !_agree(
          _parts(rowSum.text.toPlainText()),
          _parts(pageSum.text.toPlainText()),
        )) {
      return null;
    }
    final cargo = Cargo._(
      rowMark: (a[EntryPiece.mark]?.widget as EntryPart?)?.child,
      pageMark: (b[EntryPiece.mark]!.widget as EntryPart).child,
      rowName: _Line(rowName),
      pageName: _Line(pageName),
      rowSum: _Line(rowSum),
      pageSum: _Line(pageSum),
      rowIcon: a[EntryPiece.mark]?.renderObject as RenderBox?,
      pageIcon: icon,
    );
    for (final it in [cargo._rowName, cargo._rowSum]) {
      it.find(base);
    }
    cargo._rowFace = cargo._face(cargo._rowIcon, base);
    return cargo..follow(over);
  }

  Rect? _face(RenderBox? box, RenderObject over) {
    if (box == null || !box.attached || !box.hasSize) return null;
    final (at, scale) = _where(box, over);
    return at & box.size * scale;
  }

  /// Finds the page's end again: it is on a page that scrolls.
  void follow(RenderObject over) {
    _pageName.find(over);
    _pageSum.find(over);
    _pageFace = _face(_pageIcon, over) ?? _pageFace;
  }

  /// Finds the row's end again, in [seat]. False if it no longer says the same.
  bool leaves(EntrySeatState seat, RenderObject base) {
    if (!_rowName.stands || !_rowSum.stands) {
      final now = seat.pieces();
      final name = _paragraph(now[EntryPiece.name]);
      final sum = _paragraph(now[EntryPiece.amount]);
      if (name == null || sum == null || !_same(name, sum, this)) return false;
      // The same words in a row made again: only where they are is new.
      _rowName.at = _where(name, base).$1;
      _rowSum.at = _where(sum, base).$1;
      _rowFace = _face(now[EntryPiece.mark]?.renderObject as RenderBox?, base);
      return true;
    }
    _rowName.find(base);
    _rowSum.find(base);
    _rowFace = _face(_rowIcon, base);
    return true;
  }

  // ---- on the way

  static double _in(double from, double to, double at) =>
      ((at - from) / (to - from)).clamp(0.0, 1.0);

  /// The figure goes down from beside the name first and across after, so that
  /// it is never over it.
  static double _across(double at) => at * math.sqrt(at);
  static double _under(double at) => 1 - (1 - at) * (1 - at);

  /// Kept to the name, which it stays clear of wherever in the list it is from.
  double _sumBase(double at) =>
      ui.lerpDouble(_rowName.base, _pageName.base, at)! +
      ui.lerpDouble(
        _rowSum.base - _rowName.base,
        _pageSum.base - _pageName.base,
        _under(at),
      )!;

  Rect face(double at) => Rect.lerp(_rowFace ?? _faceless, _pageFace, at)!;

  /// Where an icon would stand if the row had one.
  Rect get _faceless =>
      _pageFace.shift(Offset(0, _rowName.base - _pageName.base));

  Offset spot(double at) => face(at).center;

  Rect bounds(double at) {
    final face = this.face(at);
    return Rect.fromLTRB(
      math.min(_rowName.at.dx, _pageFace.left),
      face.top,
      math.max(
        _rowSum.at.dx + _rowSum.painter.width,
        _pageName.at.dx + _pageName.painter.width,
      ),
      math.max(face.bottom, _sumBase(at)),
    );
  }

  /// How plainly the row's own letters and the page's are there. In the middle
  /// both are, one on the other, so that nothing thins out.
  static (double, double) blend(double at) {
    final by = _in(.3, .6, at);
    return (math.min(1, 2 - 2 * by), math.min(1, 2 * by));
  }

  void paint(Canvas canvas, double at, double plain) {
    final (row, page) = blend(at);
    void letters(
      _Line line,
      _Run run,
      Rect from,
      Offset to,
      Size by,
      double a,
    ) {
      a *= plain;
      if (a <= 0) return;
      canvas
        ..save()
        ..translate(to.dx, to.dy)
        ..scale(by.width, by.height)
        ..translate(-from.left, -line.baseline);
      if (!run.first || !run.last) {
        canvas.clipRect(
          Rect.fromLTRB(
            run.first ? -40 : from.left,
            -40,
            run.last ? from.right + 40 : from.right,
            line.painter.height + 40,
          ),
        );
      }
      if (a < 1) {
        canvas.saveLayer(
          (Offset.zero & line.painter.size).inflate(8),
          Paint()..color = Color.fromRGBO(0, 0, 0, a),
        );
      }
      line.painter.paint(canvas, Offset.zero);
      if (a < 1) canvas.restore();
      canvas.restore();
    }

    void both(_Line a, _Line b, _Run run, Offset spot) {
      final from = run.row!, to = run.page!;
      final wide = ui.lerpDouble(from.width * a.scale, to.width * b.scale, at)!;
      final high = ui.lerpDouble(a.size, b.size, at)!;

      letters(a, run, from, spot, Size(wide / from.width, high / a._set), row);
      letters(b, run, to, spot, Size(wide / to.width, high / b._set), page);
    }

    both(
      _rowName,
      _pageName,
      _name,
      Offset(
        ui.lerpDouble(
          _rowName.at.dx + _name.row!.left * _rowName.scale,
          _pageName.at.dx + _name.page!.left * _pageName.scale,
          at,
        )!,
        ui.lerpDouble(_rowName.base, _pageName.base, at)!,
      ),
    );

    final across = _across(at);
    final base = _sumBase(at);
    final figure = _sum.last;
    final high = ui.lerpDouble(_rowSum.size, _pageSum.size, at)!;
    final left = ui.lerpDouble(
      _rowSum.at.dx + figure.row!.left * _rowSum.scale,
      _pageSum.at.dx + figure.page!.left * _pageSum.scale,
      across,
    )!;
    // The sign keeps to the figure until there is a code to stand between them.
    final open = _in(.6, 1, at);
    for (final run in _sum) {
      if (run.row != null && run.page != null) {
        final gap = ui.lerpDouble(
          (figure.row!.left - run.row!.left) / _rowSum._set,
          (figure.page!.left - run.page!.left) / _pageSum._set,
          open,
        )!;
        both(_rowSum, _pageSum, run, Offset(left - gap * high, base));
        continue;
      }
      // Only one end has it. It keeps to the figure, and is there once there
      // is room for it.
      final (line, own, beside, plainly) = run.page != null
          ? (_pageSum, run.page, figure.page!, _in(.78, 1, at))
          : (_rowSum, run.row, figure.row!, 1 - _in(.05, .28, at));
      if (own == null) continue;
      final scale = high / line._set;
      letters(
        line,
        run,
        own,
        Offset(left - (beside.left - own.left) * scale, base),
        Size.square(scale),
        plainly,
      );
    }
  }

  void dispose() {
    for (final it in [_rowName, _pageName, _rowSum, _pageSum]) {
      it.dispose();
    }
  }
}

/// An entry's page, over the list its row is in.
class EntryRoute extends PageRoute<void> {
  EntryRoute({
    required this.viewModel,
    required this.entry,
    required this.from,
    required this.still,
    required this.carries,
  });

  final SpendWiseViewModel viewModel;
  final TransactionViewData entry;
  final ModalRoute<Object?>? from;
  final bool still, carries;

  late final EntryFlight flight;
  final _page = GlobalKey(), _base = GlobalKey();
  _Flown? _flown;
  AnimationStatus? _status;

  @override
  Color? get barrierColor => null;
  @override
  String? get barrierLabel => null;
  @override
  bool get maintainState => true;
  @override
  Duration get transitionDuration => Motion.slow;

  @override
  void install() {
    super.install();
    flight =
        EntryFlight(
            navigator!,
            from: from,
            id: entry.id,
            still: still,
            carries: carries,
            over: () => _page.currentContext?.findRenderObject(),
            base: () => _base.currentContext?.findRenderObject(),
          )
          ..way = controller!.view
          ..addListener(_follow);
  }

  @override
  TickerFuture didPush() {
    final pushed = super.didPush();
    flight.open();
    _follow();
    return pushed;
  }

  @override
  bool didPop(void result) {
    final popped = super.didPop(result);
    // Popped by something other than its own way back, it sets off now.
    flight.close();
    _follow();
    return popped;
  }

  /// The route is wherever the flight is.
  void _follow() {
    if (flight.landed) {
      controller!.value = 0;
      if (isActive) _leave();
      return;
    }
    controller!.value = flight.settled.value
        ? 1
        : flight.near.clamp(.001, .999);
    if (flight.gone && isActive) _leave();
  }

  void _leave() => isCurrent ? navigator!.pop() : navigator!.removeRoute(this);

  @override
  void dispose() {
    flight.dispose();
    super.dispose();
  }

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) => TransactionDetailsScreen(
    viewModel: viewModel,
    transaction: entry,
    flight: flight,
  );

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) =>
      // It moves itself, and is made again only for what the route says of a
      // page that is coming or going.
      _status == (_status = animation.status)
      ? _flown!
      : _flown = _Flown(key: _base, flight: flight, page: _page, child: child);
}

class _Flown extends StatelessWidget {
  const _Flown({
    super.key,
    required this.flight,
    required this.page,
    required this.child,
  });

  final EntryFlight flight;
  final GlobalKey page;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final ground = Theme.of(context).scaffoldBackgroundColor;
    return Stack(
      fit: StackFit.expand,
      children: [
        AnimatedBuilder(
          animation: flight,
          builder: (_, page) => ColoredBox(
            color: ground.withValues(alpha: flight.ground),
            child: Transform.translate(
              offset: flight.shift,
              child: Opacity(opacity: flight.page, child: page),
            ),
          ),
          child: RepaintBoundary(key: page, child: child),
        ),
        Positioned.fill(
          child: IgnorePointer(
            child: ExcludeSemantics(
              child: RepaintBoundary(child: _Carried(flight)),
            ),
          ),
        ),
      ],
    );
  }
}

/// The pieces, wherever the flight has them. Built again only when they are
/// other pieces.
class _Carried extends StatefulWidget {
  const _Carried(this.flight);

  final EntryFlight flight;

  @override
  State<_Carried> createState() => _CarriedState();
}

class _CarriedState extends State<_Carried> {
  Cargo? _cargo;

  @override
  void initState() {
    super.initState();
    widget.flight.addListener(_look);
  }

  @override
  void dispose() {
    widget.flight.removeListener(_look);
    super.dispose();
  }

  void _look() {
    if (widget.flight.cargo != _cargo) {
      setState(() => _cargo = widget.flight.cargo);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cargo = _cargo;
    if (cargo == null) return const SizedBox.expand();
    return CustomPaint(
      painter: _Words(widget.flight),
      child: Material(
        type: MaterialType.transparency,
        child: Flow(
          clipBehavior: Clip.none,
          delegate: _Faces(widget.flight),
          children: [cargo.rowMark ?? const SizedBox(), cargo.pageMark],
        ),
      ),
    );
  }
}

class _Words extends CustomPainter with GroundAware {
  _Words(this.flight) : super(repaint: flight);

  final EntryFlight flight;

  @override
  void paint(Canvas canvas, Size size) {
    if (!flight.shown) return;
    canvas.translate(flight._off.dx, flight._off.dy);
    flight.cargo!.paint(canvas, flight._shape, flight.plain);
  }

  @override
  bool shouldRepaint(_Words old) => old.flight != flight || groundMoved(old);
}

class _Faces extends FlowDelegate {
  _Faces(this.flight) : super(repaint: flight);

  final EntryFlight flight;

  @override
  BoxConstraints getConstraintsForChild(int i, BoxConstraints constraints) =>
      constraints.loosen();

  @override
  void paintChildren(FlowPaintingContext context) {
    if (!flight.shown) return;
    final cargo = flight.cargo!;
    final at = flight._shape;
    final face = cargo.face(at).shift(flight._off);
    final (row, page) = cargo.rowMark == null
        ? (0.0, Cargo._in(.4, .9, at))
        : Cargo.blend(at);
    for (final (i, plain) in [(0, row), (1, page)]) {
      final own = context.getChildSize(i)!;
      if (plain <= 0 || own.isEmpty) continue;
      final scale = face.width / own.width;
      context.paintChild(
        i,
        transform: Matrix4.translationValues(face.left, face.top, 0)
          ..scaleByDouble(scale, scale, 1, 1),
        opacity: plain * flight.plain,
      );
    }
  }

  @override
  bool shouldRepaint(_Faces old) => old.flight != flight;
}

extension on EntryFlight {
  /// Whether the pieces are drawn here rather than where they belong.
  bool get shown => _cargo != null && !settled.value && !_over;

  /// They are whole all the way, unless there is no row to go to.
  double get plain => _lost == null ? 1 : EntryFlight._in(.35, .9, _near.at);
}
