import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app/motion.dart';
import '../../app/theme.dart';

/// The four places, as icons. The one you are in opens out to say its name.
///
/// A name is always there to be had: read aloud by a screen reader, and shown
/// on a long press.
class NavBar extends StatefulWidget {
  const NavBar({
    super.key,
    required this.names,
    required this.selected,
    required this.onSelected,
    this.swipe,
  });

  /// In the order of [NavGlyph.values].
  final List<String> names;
  final int selected;
  final ValueChanged<int> onSelected;

  /// Where a finger has the pages. The bar goes with it, step for step.
  final ValueListenable<double?>? swipe;

  static const height = 58.0;

  @override
  State<NavBar> createState() => NavBarState();
}

class NavBarState extends State<NavBar> with SingleTickerProviderStateMixin {
  static const _icon = 23.0, _gap = 7.0, _inset = 5.0, _least = 44.0;

  late final _go = AnimationController(vsync: this, value: 1);

  /// How far open each place was when the last move began, and where the pill
  /// was, as shares of the bar: a second tap carries on from mid-air.
  late List<double> _from = [
    for (var i = 0; i < widget.names.length; i++) i == widget.selected ? 1 : 0,
  ];
  late List<double> _now = _from;
  (double, double)? _pillFrom;
  (double, double) _pill = (0, 0);
  bool _right = true;

  double _width = 0;
  List<double> _wide = const [];

  /// Where place [i] stands on the screen once it is the open one.
  Rect? placeOf(int i) {
    final box = context.findRenderObject() as RenderBox?;
    if (box == null || !box.attached || !box.hasSize || _wide.isEmpty) {
      return null;
    }
    return box.localToGlobal(Offset(_inset + _shut(i) * i, 0)) &
        Size(_wide[i], box.size.height);
  }

  /// What each of the others takes while [i] is open.
  double _shut(int i) => (_width - _wide[i]) / (_wide.length - 1);

  @override
  void didUpdateWidget(NavBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.selected == widget.selected) return;
    if (widget.swipe?.value == null) {
      _from = _now;
      _pillFrom = _pill;
    } else {
      // The finger has already brought it here; only the icon has its turn.
      _from = [
        for (var i = 0; i < widget.names.length; i++)
          i == widget.selected ? 1 : 0,
      ];
      _pillFrom = null;
    }
    _right = widget.selected > oldWidget.selected;
    _go
      ..duration = Motion.of(context, Motion.slow)
      ..forward(from: 0);
  }

  @override
  void dispose() {
    _go.dispose();
    super.dispose();
  }

  double _open(int i) => switch (widget.swipe?.value) {
    final at? => (1 - (at - i).abs()).clamp(0.0, 1.0),
    null => lerpDouble(
      _from[i],
      i == widget.selected ? 1 : 0,
      Motion.curve.transform(_go.value),
    )!,
  };

  @override
  Widget build(BuildContext context) {
    // Named in one size, and no larger than a bar this tall can hold.
    final scaler = MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.2);
    final style = SpendWiseType.eyebrow.copyWith(
      fontSize: 13,
      letterSpacing: -.1,
      fontWeight: FontWeight.w600,
      color: SpendWiseColors.fg,
    );
    final words = [
      for (final name in widget.names) _widthOf(name, style, scaler),
    ];
    return RepaintBoundary(
      child: Material(
        color: SpendWiseColors.surfaceRaised,
        shape: StadiumBorder(side: BorderSide(color: SpendWiseColors.line)),
        child: SizedBox(
          height: NavBar.height,
          child: Padding(
            padding: const EdgeInsets.all(_inset),
            child: LayoutBuilder(
              builder: (context, box) => AnimatedBuilder(
                animation: Listenable.merge([_go, widget.swipe]),
                builder: (context, _) =>
                    _places(box.maxWidth, words, style, scaler),
              ),
            ),
          ),
        ),
      ),
    );
  }

  static double _widthOf(String name, TextStyle style, TextScaler scaler) {
    final painter = TextPainter(
      text: TextSpan(text: name, style: style),
      textDirection: TextDirection.ltr,
      textScaler: scaler,
      maxLines: 1,
    )..layout();
    final width = painter.width.ceilToDouble();
    painter.dispose();
    return width;
  }

  Widget _places(
    double width,
    List<double> words,
    TextStyle style,
    TextScaler scaler,
  ) {
    final count = widget.names.length;
    // What the open one takes; the rest share what is left alike.
    _width = width;
    _wide = [
      for (final word in words)
        math.min(word + _icon + _gap + 28, width - _least * (count - 1)),
    ];

    final open = _now = [for (var i = 0; i < count; i++) _open(i)];
    final total = open.fold(0.0, (sum, share) => sum + share);
    final widths = [
      for (var i = 0; i < count; i++)
        () {
          var at = 0.0;
          for (var j = 0; j < count; j++) {
            at += open[j] * (i == j ? _wide[j] : _shut(j));
          }
          return at / total;
        }(),
    ];

    (double, double) rest(int i) =>
        (_shut(i) * i / width, (_shut(i) * i + _wide[i]) / width);
    if (widget.swipe?.value case final at?) {
      final a = rest(at.floor().clamp(0, count - 1));
      final b = rest(at.ceil().clamp(0, count - 1));
      final t = at - at.floor();
      _pill = (lerpDouble(a.$1, b.$1, t)!, lerpDouble(a.$2, b.$2, t)!);
    } else {
      // The pill's leading edge sets off first and the other catches it up.
      final to = rest(widget.selected);
      final from = _pillFrom ?? to;
      final lead = Motion.curve.transform(_go.value);
      final trail = Curves.fastOutSlowIn.transform(_go.value);
      _pill = (
        lerpDouble(from.$1, to.$1, _right ? trail : lead)!,
        lerpDouble(from.$2, to.$2, _right ? lead : trail)!,
      );
    }

    return Stack(
      children: [
        Positioned(
          left: _pill.$1 * width,
          width: math.max(0, _pill.$2 - _pill.$1) * width,
          top: 0,
          bottom: 0,
          child: DecoratedBox(
            decoration: ShapeDecoration(
              color: SpendWiseColors.fg.withValues(alpha: .09),
              shape: const StadiumBorder(),
            ),
          ),
        ),
        Row(
          children: [
            for (var i = 0; i < count; i++)
              SizedBox(
                width: widths[i],
                child: _place(
                  i,
                  open[i],
                  math.min(words[i], _wide[i] - _icon - _gap - 12),
                  style,
                  scaler,
                ),
              ),
          ],
        ),
      ],
    );
  }

  Widget _place(
    int i,
    double open,
    double word,
    TextStyle style,
    TextScaler scaler,
  ) {
    final here = i == widget.selected;
    return Semantics(
      selected: here,
      button: true,
      label: widget.names[i],
      child: Tooltip(
        message: widget.names[i],
        excludeFromSemantics: true,
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: () {
            if (!here) HapticFeedback.selectionClick();
            widget.onSelected(i);
          },
          child: ExcludeSemantics(
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                CustomPaint(
                  size: const Size.square(_icon),
                  painter: NavGlyphPainter(
                    NavGlyph.values[i],
                    color: Color.lerp(
                      SpendWiseColors.dim,
                      SpendWiseColors.fg,
                      open,
                    )!,
                    open: open,
                    play: here ? _go.value : 1,
                  ),
                ),
                if (open > .01)
                  ClipRect(
                    child: SizedBox(
                      width: (_gap + word) * open,
                      child: OverflowBox(
                        alignment: Alignment.centerLeft,
                        minWidth: 0,
                        maxWidth: _gap + word,
                        child: Padding(
                          padding: const EdgeInsets.only(left: _gap),
                          child: Opacity(
                            opacity: const Interval(.8, 1).transform(open),
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                widget.names[i],
                                maxLines: 1,
                                softWrap: false,
                                textScaler: scaler,
                                style: style,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// What stands for each place.
enum NavGlyph { home, ledger, insights, accounts }

/// Drawn here rather than taken from a set so that each can do, once, on being
/// chosen, the thing it is a picture of: the roof settles, the lines are
/// written, the columns grow, a card comes up out of the wallet.
class NavGlyphPainter extends CustomPainter with GroundAware {
  NavGlyphPainter(
    this.glyph, {
    required this.color,
    required this.open,
    required this.play,
  });

  final NavGlyph glyph;
  final Color color;

  /// How far this is the place you are in, which fills it in.
  final double open;

  /// How far through its turn it is. It starts and ends at rest.
  final double play;

  /// 1 at rest, dipping and then coming back a little past.
  double _turn([double wait = 0]) {
    final t = ((play - wait) / (1 - wait)).clamp(0.0, 1.0);
    const down = .22;
    return t < down
        ? 1 - Curves.easeOut.transform(t / down)
        : Curves.easeOutBack.transform((t - down) / (1 - down));
  }

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 24);
    final line = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.9
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final fill = Paint()..color = color.withValues(alpha: color.a * .24 * open);
    switch (glyph) {
      case NavGlyph.home:
        final lift = (1 - _turn()) * -2.6;
        final walls = Path()
          ..moveTo(5.8, 10.6)
          ..lineTo(5.8, 18)
          ..quadraticBezierTo(5.8, 20, 7.8, 20)
          ..lineTo(16.2, 20)
          ..quadraticBezierTo(18.2, 20, 18.2, 18)
          ..lineTo(18.2, 10.6);
        canvas
          ..drawPath(
            Path.from(walls)
              ..lineTo(12, 5)
              ..close(),
            fill,
          )
          ..drawPath(walls, line)
          ..drawLine(const Offset(12, 20), const Offset(12, 15.4), line)
          ..drawPath(
            Path()
              ..moveTo(3.4, 11.4 + lift)
              ..lineTo(12, 4 + lift)
              ..lineTo(20.6, 11.4 + lift),
            line,
          );
      case NavGlyph.ledger:
        for (final (i, end) in const [20.4, 20.4, 15.6].indexed) {
          final y = 6.0 + i * 6;
          canvas
            ..drawCircle(Offset(4.6, y), 1.5, Paint()..color = color)
            ..drawLine(
              Offset(9.4, y),
              Offset(9.4 + (end - 9.4) * _turn(i * .12), y),
              line,
            );
        }
      case NavGlyph.insights:
        for (final (i, tall) in const [6.0, 15.0, 10.0].indexed) {
          final top = 20 - tall * (.55 + .45 * _turn(i * .1));
          final column = RRect.fromLTRBR(
            3.6 + i * 6.2,
            top,
            8 + i * 6.2,
            20,
            const Radius.circular(1.7),
          );
          canvas
            ..drawRRect(column, fill)
            ..drawRRect(column, line);
        }
      case NavGlyph.accounts:
        const leather = Rect.fromLTRB(3.2, 9, 20.8, 20);
        final body = RRect.fromRectAndRadius(leather, const Radius.circular(3));
        final top = 4.4 + 4 * (1 - _turn());
        canvas
          ..save()
          ..clipRect(const Rect.fromLTRB(0, -4, 24, 9))
          ..drawRRect(
            RRect.fromLTRBR(6.2, top, 17.8, 16, const Radius.circular(2)),
            line,
          )
          ..restore()
          ..drawRRect(body, fill)
          ..drawRRect(body, line)
          ..drawCircle(const Offset(16.6, 14.5), 1.5, Paint()..color = color);
    }
  }

  @override
  bool shouldRepaint(NavGlyphPainter old) =>
      groundMoved(old) ||
      old.color != color ||
      old.open != open ||
      old.play != play;
}
