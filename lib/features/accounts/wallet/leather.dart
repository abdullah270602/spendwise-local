import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../../../app/theme.dart';
import '../../shell/spendwise_view_model.dart';
import 'wallet_kit.dart';

/// What a wallet can be made of. Each is two colours: cream glares on graphite,
/// and a dark leather has to stand clear of it, so neither is the same on both
/// grounds.
enum Leather {
  cream('Cream', 0xFFD0C2B0, 0xFFE4DCCF),
  graphite('Dark grey', 0xFF585A5E, 0xFF4A4B4E),
  slate('Slate blue', 0xFF566985, 0xFF445772),
  forest('Forest green', 0xFF47674F, 0xFF2C4D3B),
  navy('Ink navy', 0xFF414F78, 0xFF263561),
  bordeaux('Bordeaux', 0xFF74404C, 0xFF5A2A35);

  const Leather(this.title, this._onDark, this._onLight);

  final String title;
  final int _onDark, _onLight;

  Color get color => Color(SpendWiseColors.ground.isLight ? _onLight : _onDark);

  /// What each wallet is made of now, which [wear] reads from the settings.
  static Leather everyday = cream, savings = graphite;

  /// The preference that keeps the choice for each.
  static String key({required bool savings}) =>
      savings ? 'savings_leather' : 'wallet_leather';

  static void wear(SpendWiseViewModel viewModel) {
    Leather kept(bool savings, Leather otherwise) =>
        values.asNameMap()[viewModel.uiViewPreference(key(savings: savings))] ??
        otherwise;
    everyday = kept(false, cream);
    savings = kept(true, graphite);
  }
}

Color get walletLeather => Leather.everyday.color;
Color get savingsLeather => Leather.savings.color;

/// Leather further from the light: a deeper colour of its own, so cream goes
/// to brown and graphite stays a grey.
Color _deep(Color leather, double by) => Color.lerp(
  leather,
  HSLColor.fromColor(leather).withLightness(.16).toColor(),
  by,
)!;

/// Where an edge of leather catches the light. White would glare on a dark one.
Color _lit(Color leather, double alpha) =>
    Color.lerp(leather, Colors.white, .62)!.withValues(alpha: alpha);

/// A panel of leather: how it is cut.
@immutable
class Cut {
  const Cut(
    this.size, {
    required this.top,
    required this.foot,
    this.notch = 0,
    this.thread = 0,
    this.seam = 0,
  });

  final Size size;
  final double top;
  final double foot;

  /// How deep the notch for a thumb is.
  final double notch;

  /// How far in from the edge the stitching runs; 0 for none.
  final double thread;

  /// Where the edge of the second pocket crosses; 0 for none.
  final double seam;

  double get _half => size.width * .178;

  /// The edge, or a line running [inset] inside it. The shader draws the same
  /// shape, and both have to say it the same way.
  Path outline([double inset = 0]) {
    final w = size.width, h = size.height;
    final rt = math.max(1.0, top - inset), rf = math.max(1.0, foot - inset);
    final path = Path()..moveTo(inset + rt, inset);
    if (notch > 0) {
      for (var i = -24; i <= 24; i++) {
        final u = i / 24;
        final y = notch * .5 * (1 + math.cos(math.pi * u));
        final slope = -notch * .5 * math.pi / _half * math.sin(math.pi * u);
        final long = math.sqrt(1 + slope * slope);
        path.lineTo(w / 2 + u * _half - slope / long * inset, y + inset / long);
      }
    }
    return path
      ..lineTo(w - inset - rt, inset)
      ..arcToPoint(Offset(w - inset, inset + rt), radius: Radius.circular(rt))
      ..lineTo(w - inset, h - inset - rf)
      ..arcToPoint(
        Offset(w - inset - rf, h - inset),
        radius: Radius.circular(rf),
      )
      ..lineTo(inset + rf, h - inset)
      ..arcToPoint(Offset(inset, h - inset - rf), radius: Radius.circular(rf))
      ..lineTo(inset, inset + rt)
      ..arcToPoint(Offset(inset + rt, inset), radius: Radius.circular(rt))
      ..close();
  }

  @override
  bool operator ==(Object other) =>
      other is Cut &&
      other.size == size &&
      other.top == top &&
      other.foot == foot &&
      other.notch == notch &&
      other.thread == thread &&
      other.seam == seam;

  @override
  int get hashCode => Object.hash(size, top, foot, notch, thread, seam);
}

/// The measures of a wallet this wide, all from its width as the parts of a
/// real one are.
@immutable
class WalletCut {
  const WalletCut(this.width);

  final double width;

  Size get front => Size(width, width * .56);

  /// How far the back stands above the front.
  double get rim => width * .066;
  double get notch => width * .066;

  /// The snap, from the middle of the front's top edge.
  double get snap => front.height * .30;

  Size get strap {
    final across = width * .15;
    return Size(across, rim + snap + across * .5);
  }

  @override
  bool operator ==(Object other) => other is WalletCut && other.width == width;

  @override
  int get hashCode => width.hashCode;
}

/// Room round a baked panel for the shadow it throws, and round one that throws
/// none.
const _margin = 60.0, _bare = 2.0;

/// [cut] in leather, kept as a picture with [margin] round it. [trim] is drawn
/// on it before it is kept, so [key] has to say what [trim] would.
ui.Image _panel(
  Cut cut, {
  required Color color,
  required double ratio,
  required Object key,
  double grain = 1,
  double margin = _margin,
  void Function(Canvas canvas)? under,
  void Function(Canvas canvas)? trim,
}) => Baked.of(
  (key, cut, color, grain),
  Size(cut.size.width + margin * 2, cut.size.height + margin * 2),
  ratio,
  (c) {
    c.translate(margin, margin);
    under?.call(c);
    final program = LeatherShader.ready.value;
    if (program == null) {
      c.drawPath(
        cut.outline(),
        Paint()
          ..shader = ui.Gradient.linear(
            Offset.zero,
            Offset(cut.size.width * .3, cut.size.height),
            [color, color.darker(.14)],
          ),
      );
    } else {
      final shader = program.fragmentShader();
      final values = [
        cut.size.width, cut.size.height, //
        cut.top, cut.foot, cut.notch, cut._half,
        cut.thread, cut.seam, cut.notch * .8,
        grain,
        color.r, color.g, color.b,
      ];
      for (final (i, value) in values.indexed) {
        shader.setFloat(i, value);
      }
      c.drawRect((Offset.zero & cut.size).inflate(1), Paint()..shader = shader);
      shader.dispose();
    }
    trim?.call(c);
  },
);

/// Draws a kept panel with its top left corner at [at].
void _lay(
  Canvas canvas,
  ui.Image image,
  double ratio, [
  Offset at = Offset.zero,
  double light = 1,
  double margin = _margin,
]) => canvas.drawImageRect(
  image,
  Rect.fromLTWH(0, 0, image.width + .0, image.height + .0),
  (at - Offset(margin, margin)) &
      Size(image.width / ratio, image.height / ratio),
  Paint()
    ..filterQuality = FilterQuality.medium
    ..colorFilter = light == 1
        ? null
        : ColorFilter.mode(
            Color.from(alpha: 1, red: light, green: light, blue: light),
            BlendMode.modulate,
          ),
);

/// Sews along [path]: waxed thread, each stitch lying a little across the line
/// as a saddler's does, between two holes.
void _sew(Canvas canvas, Path path, Color leather) {
  const pitch = 7.4, half = 2.45, slant = .16;
  final holes = <Offset>[], stitches = <Offset>[], twist = <Offset>[];
  for (final metric in path.computeMetrics()) {
    final count = (metric.length / pitch).round();
    for (var i = 0; i < count; i++) {
      final at = metric.getTangentForOffset(metric.length * (i + .5) / count)!;
      final along = Offset.fromDirection(-at.angle - slant);
      final a = at.position - along * half, b = at.position + along * half;
      holes.addAll([a - along * .5, b + along * .5]);
      stitches.addAll([a, b]);
      final ply = Offset.fromDirection(-at.angle - slant - .9, .5);
      for (final t in const [-1.1, 0.0, 1.1]) {
        final on = at.position + along * t;
        twist.addAll([on - ply, on + ply]);
      }
    }
  }
  final dark = _deep(leather, 1).darker(.35);
  final thread = Color.lerp(leather, const Color(0xFFFFFDF8), .92)!;
  void lines(
    List<Offset> at,
    Color color,
    double wide, [
    Offset by = Offset.zero,
  ]) => canvas
    ..save()
    ..translate(by.dx, by.dy)
    ..drawPoints(
      ui.PointMode.lines,
      at,
      Paint()
        ..color = color
        ..strokeWidth = wide
        ..strokeCap = StrokeCap.round,
    )
    ..restore();
  canvas.drawPoints(
    ui.PointMode.points,
    holes,
    Paint()
      ..color = dark.withValues(alpha: .38)
      ..strokeWidth = 1.7
      ..strokeCap = StrokeCap.round,
  );
  lines(stitches, dark.withValues(alpha: .22), 1.6, const Offset(.35, .75));
  lines(stitches, thread.darker(.12), 1.6);
  lines(stitches, thread, 1, const Offset(-.12, -.2));
  lines(twist, thread.darker(.42).withValues(alpha: .5), .32);
}

/// The edge of the second pocket: a line of shade, and the turned edge under it
/// in the light.
void _seam(Canvas canvas, Cut cut, Color leather) {
  final w = cut.size.width;
  final path = Path()..moveTo(1, cut.seam);
  for (var i = -24; i <= 24; i++) {
    final u = i / 24;
    path.lineTo(
      w / 2 + u * cut._half,
      cut.seam + cut.notch * .4 * (1 + math.cos(math.pi * u)),
    );
  }
  path.lineTo(w - 1, cut.seam);
  final line = Paint()..style = PaintingStyle.stroke;
  canvas
    ..drawPath(
      path.shift(const Offset(0, -.7)),
      line
        ..strokeWidth = .9
        ..color = _deep(leather, 1).withValues(alpha: .4),
    )
    ..drawPath(
      path.shift(const Offset(0, .4)),
      line
        ..strokeWidth = .9
        ..color = _lit(leather, .7),
    );
}

/// Words pressed into the leather: the near edge throws its shade down into
/// them, and the far edge catches the light. Dark leather has a silver foil laid
/// in, or nobody could read them.
void _emboss(Canvas canvas, String words, double size, Offset at, Color hide) {
  _press(canvas, hide, (by, paint) {
    final text = TextPainter(
      text: TextSpan(
        text: words,
        style: SpendWiseType.meta
            .copyWith(
              fontSize: size,
              fontWeight: FontWeight.w600,
              letterSpacing: size * .2,
            )
            .merge(TextStyle(foreground: paint)),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    // Spacing follows the last letter too, and would push the line left.
    text.paint(
      canvas,
      at + by - Offset((text.width - size * .2) / 2, text.height / 2),
    );
    text.dispose();
  });
}

/// Presses what [press] draws, wherever and in whatever it is told to.
void _press(
  Canvas canvas,
  Color hide,
  void Function(Offset by, Paint paint) press,
) {
  final deep = _deep(hide, 1);
  final foil = hide.computeLuminance() < .25;
  press(const Offset(.3, .75), Paint()..color = _lit(hide, foil ? .3 : .75));
  press(
    Offset.zero,
    Paint()..color = foil ? _lit(hide, 1) : deep.withValues(alpha: .72),
  );
  // What the floor of the letters, moved down, does not cover is their wall.
  canvas.saveLayer(null, Paint());
  press(
    Offset.zero,
    Paint()..color = deep.darker(.55).withValues(alpha: foil ? .4 : .8),
  );
  press(const Offset(.25, .6), Paint()..blendMode = BlendMode.dstOut);
  canvas.restore();
}

void _blot(Canvas canvas, RRect shape, double alpha, double soft) =>
    canvas.drawRRect(
      shape,
      Paint()
        ..color = Colors.black.withValues(alpha: alpha)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, soft),
    );

/// The front of the wallet: what the cards stand behind.
class WalletFront extends CustomPainter with GroundAware {
  WalletFront(
    this.ratio, {
    required this.savings,
    required this.words,
    required this.type,
  }) : leather = savings ? savingsLeather : walletLeather,
       super(repaint: LeatherShader.ready);

  final double ratio;
  final bool savings;
  final Color leather;

  /// Pressed into it, low in the middle, at the size [type].
  final String words;
  final double type;

  @override
  void paint(Canvas canvas, Size size) {
    final measure = WalletCut(size.width);
    final cut = Cut(
      size,
      top: size.width * .05,
      foot: size.width * .085,
      notch: measure.notch,
      thread: 10,
      seam: size.height * .455,
    );
    final image = _panel(
      cut,
      color: leather,
      ratio: ratio,
      key: ('front', words, type),
      under: (c) {
        final light = SpendWiseColors.ground.isLight;
        final box = Offset.zero & size;
        RRect low(double side, double up, double down) =>
            RRect.fromRectAndRadius(
              Rect.fromLTRB(side, up, box.right - side, box.bottom + down),
              Radius.circular(cut.foot),
            );
        _blot(c, low(12, size.height * .35, 13), light ? .20 : .50, 15);
        _blot(c, low(5, size.height * .5, 4), light ? .24 : .45, 3.5);
        // How thick it is, seen from a little above.
        c.drawPath(
          cut.outline().shift(const Offset(0, 1.5)),
          Paint()..color = _deep(leather, .72),
        );
        // The lip stands off whatever is in the pocket.
        c
          ..save()
          ..clipRect(Rect.fromLTRB(8, -12, size.width - 8, measure.notch + 4))
          ..drawPath(
            cut.outline(1).shift(const Offset(0, -1.5)),
            Paint()
              ..color = Colors.black.withValues(alpha: .42)
              ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2.4),
          )
          ..restore();
      },
      trim: (c) {
        // The turned edge catches the light along the lip and loses it below.
        c.drawPath(
          cut.outline(.55),
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1
            ..shader = ui.Gradient.linear(
              Offset.zero,
              Offset(size.width * .12, size.height * .8),
              [_lit(leather, .8), _lit(leather, 0)],
            ),
        );
        _seam(c, cut, leather);
        _sew(c, cut.outline(cut.thread), leather);
        _socket(c, Offset(size.width / 2, measure.snap), size.width, leather);
        _emboss(
          c,
          words,
          type,
          Offset(size.width / 2, size.height - 18 - type * .7),
          leather,
        );
      },
    );
    _lay(canvas, image, ratio);
  }

  /// How large the snap's half on the wallet is, for one this wide.
  static double socket(double width) => width * .024;

  /// Pressed in the ring: the way the cards go when it is touched. It is the
  /// only thing that says the leather can be.
  static void _arrow(Canvas c, Offset at, double r, Color leather) {
    final w = r * .46, h = r * .25;
    final path = Path()
      ..moveTo(at.dx - w, at.dy - h)
      ..lineTo(at.dx, at.dy + h)
      ..lineTo(at.dx + w, at.dy - h);
    _press(
      c,
      leather,
      (by, paint) => c.drawPath(
        path.shift(by),
        paint
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.35
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round,
      ),
    );
  }

  /// The half of the snap that stays on the wallet, under its leather: a ring
  /// it has worn.
  static void _socket(Canvas c, Offset at, double width, Color leather) {
    final r = socket(width);
    c
      ..drawCircle(
        at,
        r,
        Paint()
          ..shader = ui.Gradient.linear(
            at - Offset(r * .5, r),
            at + Offset(r * .5, r),
            [leather.darker(.5).withValues(alpha: .16), _lit(leather, .14)],
          ),
      )
      ..drawCircle(
        at,
        r,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1
          ..shader = ui.Gradient.linear(
            at - Offset(r * .6, r),
            at + Offset(r * .6, r),
            [leather.darker(.5).withValues(alpha: .55), _lit(leather, .9)],
          ),
      );
    _arrow(c, at, r, leather);
  }

  @override
  bool shouldRepaint(WalletFront old) =>
      groundMoved(old) ||
      old.ratio != ratio ||
      old.leather != leather ||
      old.words != words ||
      old.type != type;
}

/// Light passing over the ring of the snap, once, as [pass] goes from 0 to 1.
class SnapGlint extends CustomPainter with GroundAware {
  SnapGlint(this.pass) : super(repaint: pass);

  final Animation<double> pass;

  @override
  void paint(Canvas canvas, Size size) {
    final t = pass.value;
    if (t == 0 || t == 1) return;
    final at = Offset(size.width / 2, WalletCut(size.width).snap);
    final r = WalletFront.socket(size.width);
    // In from one side and out at the other, brightest in the middle.
    final over = at.dx + r * 3.2 * (2 * Curves.easeInOut.transform(t) - 1);
    final light = ui.Gradient.linear(
      Offset(over - r * 1.1, at.dy - r * .5),
      Offset(over + r * 1.1, at.dy + r * .5),
      const [Color(0x00FFFFFF), Color(0xFFFFFFFF), Color(0x00FFFFFF)],
      const [0, .5, 1],
    );
    final paint = Paint()
      ..shader = light
      ..blendMode = BlendMode.srcATop;
    canvas
      ..drawCircle(at, r, paint..color = const Color(0x59FFFFFF))
      ..drawCircle(
        at,
        r,
        paint
          ..color = const Color(0xCCFFFFFF)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.2,
      );
  }

  @override
  bool shouldRepaint(SnapGlint old) => groundMoved(old) || old.pass != pass;
}

/// The back of the wallet and its lining, which show as a rim above the front.
class WalletBack extends CustomPainter with GroundAware {
  WalletBack(this.ratio, {required this.savings})
    : leather = savings ? savingsLeather : walletLeather,
      super(repaint: LeatherShader.ready);

  /// Its shadow is a small one.
  static const _room = 30.0;

  final double ratio;
  final bool savings;
  final Color leather;

  @override
  void paint(Canvas canvas, Size size) {
    final leather = _deep(this.leather, .22);
    final cut = Cut(size, top: size.width * .062, foot: size.width * .085);
    final image = _panel(
      cut,
      color: leather,
      ratio: ratio,
      key: 'back',
      margin: _room,
      grain: .6,
      under: (c) => _blot(
        c,
        RRect.fromRectAndRadius(
          Rect.fromLTRB(4, 6, size.width - 4, size.height),
          Radius.circular(cut.top),
        ),
        SpendWiseColors.ground.isLight ? .16 : .4,
        9,
      ),
      trim: (c) {
        final in_ = size.width * .026;
        final mouth = RRect.fromRectAndCorners(
          Rect.fromLTRB(in_, in_ * .9, size.width - in_, size.height + 20),
          topLeft: Radius.circular(cut.top - in_ * .5),
          topRight: Radius.circular(cut.top - in_ * .5),
        );
        c
          ..save()
          ..clipPath(cut.outline())
          ..drawRRect(
            mouth,
            Paint()
              ..shader = ui.Gradient.linear(
                Offset.zero,
                Offset(0, size.width * .1),
                [_deep(leather, .46), _deep(leather, .30)],
              ),
          )
          ..clipRRect(mouth)
          // Lined with ribbed cloth, not leather.
          ..drawRect(
            Offset.zero & size,
            Paint()
              ..shader = ui.Gradient.linear(
                Offset.zero,
                const Offset(1.6, 0),
                [
                  _deep(leather, 1).withValues(alpha: .28),
                  _lit(leather, .1),
                  _deep(leather, 1).withValues(alpha: .28),
                ],
                const [0, .5, 1],
                TileMode.repeated,
              ),
          )
          // Its edge throws a shadow down into the pocket.
          ..drawRRect(
            mouth.inflate(2),
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = 5
              ..color = leather.darker(.75).withValues(alpha: .5)
              ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2.5),
          )
          ..restore()
          ..drawRRect(
            mouth.inflate(.6),
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = .8
              ..color = _lit(leather, .4),
          )
          ..drawPath(
            cut.outline(.5),
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = .9
              ..shader = ui.Gradient.linear(
                Offset.zero,
                Offset(0, size.width * .1),
                [_lit(leather, .7), _lit(leather, 0)],
              ),
          );
      },
    );
    _lay(canvas, image, ratio, Offset.zero, 1, _room);
  }

  @override
  bool shouldRepaint(WalletBack old) =>
      groundMoved(old) || old.ratio != ratio || old.leather != leather;
}

/// The strap, turning over the back edge of the wallet. It is drawn in the
/// front's own space, so its hinge is above the top of it.
class WalletStrap extends CustomPainter with GroundAware {
  WalletStrap(
    this.ratio, {
    required this.savings,
    required this.turn,
    required this.sunk,
    required Listenable moves,
  }) : leather = savings ? savingsLeather : walletLeather,
       super(repaint: Listenable.merge([moves, LeatherShader.ready]));

  final double ratio;
  final bool savings;
  final Color leather;

  /// 0 snapped down over the front, 1 standing up behind.
  final double Function() turn;

  /// 0 for all of it that would show, 1 once it is down behind the wallet.
  final double Function() sunk;

  /// How far over it goes: past upright, leaning away.
  static const _over = 118 * math.pi / 180;

  /// How thick the leather is.
  static const _thick = 3.0;

  /// Past edge on, when it belongs behind the wallet and not before it.
  static bool behind(double turn) => turn * _over > math.pi / 2;

  @override
  void paint(Canvas canvas, Size size) {
    // Asked for even when none of it shows: the first turn must not be what
    // draws them.
    final measure = WalletCut(size.width);
    final outer = _outer(measure), under = _under(measure);
    final shadow = _shadow(measure);
    final away = sunk();
    if (away > .995) return;
    final a = turn() * _over;
    final long = measure.strap.height;
    final eye = size.height * .5;
    final hinge = -measure.rim - eye + away * (long * .5 + 6);
    // Seen from in front of the middle of the wallet.
    final space = Matrix4.translationValues(size.width / 2, eye, 0)
      ..multiply(Matrix4.identity()..setEntry(3, 2, .0011))
      ..translateByDouble(0, hinge, 0, 1)
      ..rotateX(-a);
    final faces = _faces(space);
    if (faces) {
      // Its shadow draws away from it as it lifts.
      final up = math.sin(a);
      canvas
        ..save()
        ..translate(size.width / 2, -measure.rim + 1.5 + up * 16)
        ..scale(1 + up * .06, math.max(.02, math.cos(a)));
      _lay(canvas, shadow, 1, Offset(-measure.strap.width / 2, 0));
      canvas.restore();
    }
    void sheet(ui.Image image, double z, double light) {
      canvas
        ..save()
        ..transform((space.clone()..translateByDouble(0, 0, -z, 1)).storage);
      _lay(
        canvas,
        image,
        ratio,
        Offset(-measure.strap.width / 2, 0),
        light,
        _bare,
      );
      canvas.restore();
    }

    final level = math.sin(a).abs();
    final cut = [for (var z = 0.0; z < _thick; z += .75) z];
    for (final z in faces ? cut : cut.reversed) {
      sheet(under, faces ? z : z + .75, .82);
    }
    faces
        ? sheet(outer, _thick, 1 - .16 * level)
        : sheet(under, 0, 1 - .22 * math.max(0, level - .8) / .2);
  }

  /// Whether its outer face is the one seen.
  static bool _faces(Matrix4 space) {
    Offset at(double x, double y) =>
        MatrixUtils.transformPoint(space, Offset(x, y));
    final o = at(0, 0), x = at(10, 0) - o, y = at(0, 60) - o;
    return x.dx * y.dy - x.dy * y.dx > 0;
  }

  static Cut _shape(WalletCut measure) => Cut(
    measure.strap,
    top: 1.5,
    foot: measure.strap.width / 2 - .5,
    thread: 7,
  );

  /// Down both sides and round the end, and not across the hinge.
  static Path _thread(Cut cut) {
    final Size(:width, :height) = cut.size;
    final r = Radius.circular(cut.foot - cut.thread);
    return Path()
      ..moveTo(cut.thread, 1)
      ..lineTo(cut.thread, height - cut.foot)
      ..arcToPoint(
        Offset(width - cut.thread, height - cut.foot),
        radius: r,
        clockwise: false,
      )
      ..lineTo(width - cut.thread, 1);
  }

  ui.Image _outer(WalletCut measure) {
    final cut = _shape(measure), leather = this.leather;
    return _panel(
      cut,
      color: leather,
      ratio: ratio,
      key: 'strap',
      margin: _bare,
      trim: (c) {
        c.drawPath(
          cut.outline(.55),
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1
            ..color = _lit(leather, .42),
        );
        // Where it bends over the back it turns away from the light.
        c.drawRect(
          Rect.fromLTWH(.5, 0, cut.size.width - 1, 16),
          Paint()
            ..shader = ui.Gradient.linear(
              Offset.zero,
              const Offset(0, 16),
              [
                _deep(leather, 1).withValues(alpha: .5),
                _deep(leather, 1).withValues(alpha: 0),
                _lit(leather, .3),
                _lit(leather, 0),
              ],
              const [0, .4, .55, 1],
            ),
        );
        _sew(c, _thread(cut), leather);
        _snap(
          c,
          Offset(cut.size.width / 2, measure.rim + measure.snap),
          measure.width * .0185,
          leather,
        );
      },
    );
  }

  ui.Image _under(WalletCut measure) {
    final cut = _shape(measure), leather = _deep(this.leather, .30);
    return _panel(
      cut,
      color: leather,
      ratio: ratio,
      key: 'strap under',
      margin: _bare,
      grain: .7,
      trim: (c) {
        final at = Offset(cut.size.width / 2, measure.rim + measure.snap);
        final r = measure.width * .019;
        c
          ..drawCircle(at, r + 1, Paint()..color = leather.darker(.35))
          ..drawCircle(at, r, _metal(at, r))
          ..drawCircle(at, r * .5, Paint()..color = const Color(0xFF6B6259));
      },
    );
  }

  ui.Image _shadow(WalletCut measure) => Baked.of(
    'strap shadow',
    Size(measure.strap.width + _margin * 2, measure.strap.height + _margin * 2),
    1,
    (c) {
      c.translate(_margin, _margin);
      final box = RRect.fromRectAndRadius(
        Rect.fromLTRB(
          0,
          measure.rim * .5,
          measure.strap.width,
          measure.strap.height + 1,
        ),
        Radius.circular(measure.strap.width / 2),
      );
      _blot(c, box, .22, 5);
      _blot(c, box, .22, 1.6);
    },
  );

  static Paint _metal(Offset at, double r) =>
      Paint()
        ..shader = ui.Gradient.linear(
          at - Offset(r * .7, r),
          at + Offset(r * .7, r),
          const [Color(0xFFFFFFFF), Color(0xFFD9D4CC), Color(0xFF968D82)],
          const [0, .45, 1],
        );

  /// A cap of metal turned on a lathe, set in the leather: a rim, a groove,
  /// and a dome with the light standing across it.
  static void _snap(Canvas c, Offset at, double r, Color leather) {
    final ring = Paint()..style = PaintingStyle.stroke;
    c
      ..drawCircle(
        at + const Offset(.5, 1.4),
        r + 1,
        Paint()
          ..color = _deep(leather, 1).darker(.4).withValues(alpha: .6)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 1.6),
      )
      ..drawCircle(at, r + 1, Paint()..color = _deep(leather, .7))
      ..drawCircle(at, r, _metal(at, r))
      ..drawCircle(at, r * .82, Paint()..color = const Color(0xFF7D766D))
      ..drawCircle(
        at,
        r * .75,
        Paint()
          ..shader = ui.Gradient.sweep(
            at,
            const [
              Color(0xFFB9B2A8), Color(0xFFDAD5CD), Color(0xFFA9A298), //
              Color(0xFFCBC5BC), Color(0xFFFFFFFF), Color(0xFFB9B2A8),
            ],
            const [0, .13, .30, .48, .64, 1],
          ),
      );
    for (final turn in const [.60, .45, .30]) {
      c.drawCircle(
        at,
        r * turn,
        ring
          ..strokeWidth = .3
          ..color = const Color(0x405A5249),
      );
    }
    c.drawCircle(
      at,
      r * .75,
      Paint()
        ..shader = ui.Gradient.radial(
          at - Offset(r * .24, r * .30),
          r * 1.05,
          const [Color(0xD0FFFFFF), Color(0x40FFFFFF), Color(0x505A5249)],
          const [0, .42, 1],
        ),
    );
  }

  @override
  bool shouldRepaint(WalletStrap old) =>
      groundMoved(old) || old.ratio != ratio || old.leather != leather;
}
