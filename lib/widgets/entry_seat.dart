import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// What of an entry is carried between its row and its page.
enum EntryPiece { mark, name, amount }

/// Where an entry stands in a list, or at the head of its own page: the place
/// its pieces leave from and come back to.
///
/// Asked for by the entry and by the screen it is on, because the row that is
/// there on the way back need not be the one that was touched.
class EntrySeat extends StatefulWidget {
  const EntrySeat({super.key, required this.id, required this.child});

  final String id;
  final Widget child;

  static final _taken = <String, List<EntrySeatState>>{};

  /// The seat of [id] on [route] that can be seen, or null.
  static EntrySeatState? on(ModalRoute<Object?>? route, String id) => _taken[id]
      ?.reversed
      .where((seat) => ModalRoute.of(seat.context) == route && seat._seen)
      .firstOrNull;

  @override
  State<EntrySeat> createState() => EntrySeatState();
}

class EntrySeatState extends State<EntrySeat> {
  /// Its pieces are somewhere else, and are not drawn here.
  final away = ValueNotifier(false);

  @override
  void initState() {
    super.initState();
    EntrySeat._taken.putIfAbsent(widget.id, () => []).add(this);
  }

  @override
  void didUpdateWidget(EntrySeat oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.id == widget.id) return;
    _leave(oldWidget.id);
    EntrySeat._taken.putIfAbsent(widget.id, () => []).add(this);
  }

  void _leave(String id) {
    final seats = EntrySeat._taken[id]?..remove(this);
    if (seats?.isEmpty ?? false) EntrySeat._taken.remove(id);
  }

  @override
  void dispose() {
    _leave(widget.id);
    away.dispose();
    super.dispose();
  }

  RenderBox? get _box {
    final box = mounted ? context.findRenderObject() : null;
    return box is RenderBox && box.attached && box.hasSize ? box : null;
  }

  /// Whether its middle is inside the list it is in, and not scrolled away.
  bool get _seen {
    final box = _box;
    if (box == null) return false;
    final list = context
        .findAncestorStateOfType<ScrollableState>()
        ?.context
        .findRenderObject();
    if (list is! RenderBox || !list.hasSize) return true;
    final middle = box.localToGlobal(
      box.size.center(Offset.zero),
      ancestor: list,
    );
    return (Offset.zero & list.size).contains(middle);
  }

  /// The elements its pieces are drawn by.
  Map<EntryPiece, Element> pieces() {
    final found = <EntryPiece, Element>{};
    void look(Element element) {
      final widget = element.widget;
      if (widget is EntryPart) {
        found[widget.piece] = element;
      } else {
        element.visitChildren(look);
      }
    }

    context.visitChildElements(look);
    return found;
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// One piece of an entry. Outside an [EntrySeat] it is only its child.
class EntryPart extends StatelessWidget {
  const EntryPart(this.piece, {super.key, required this.child});

  final EntryPiece piece;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final seat = context.findAncestorStateOfType<EntrySeatState>();
    return seat == null ? child : _Seated(away: seat.away, child: child);
  }
}

class _Seated extends SingleChildRenderObjectWidget {
  const _Seated({required this.away, super.child});

  final ValueNotifier<bool> away;

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderSeated(away);

  @override
  void updateRenderObject(BuildContext context, _RenderSeated render) =>
      render.away = away;
}

class _RenderSeated extends RenderProxyBox {
  _RenderSeated(this._away);

  ValueNotifier<bool> _away;
  set away(ValueNotifier<bool> value) {
    if (value == _away) return;
    if (attached) _away.removeListener(markNeedsPaint);
    _away = value;
    if (attached) _away.addListener(markNeedsPaint);
    markNeedsPaint();
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _away.addListener(markNeedsPaint);
  }

  @override
  void detach() {
    _away.removeListener(markNeedsPaint);
    super.detach();
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    if (!_away.value) super.paint(context, offset);
  }
}
