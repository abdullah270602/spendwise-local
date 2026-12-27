import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../../../app/theme.dart';
import 'wallet_kit.dart';

/// The wallet's calfskin. Cream glares on graphite, so it is a deeper cream
/// there.
Color get walletLeather =>
    Color(SpendWiseColors.ground.isLight ? 0xFFEAE1D6 : 0xFFD0C2B0);

/// The savings pouch: cut and sewn the same, of a warm tan.
Color get savingsLeather =>
    Color(SpendWiseColors.ground.isLight ? 0xFFC99E70 : 0xFFAE8356);

/// Leather further from the light: browner as it darkens, never greyer.
Color _deep(Color leather, double by) =>
    Color.lerp(leather, const Color(0xFF3B2A1B), by)!;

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

/// Room round a baked panel for the shadow it throws.
const _margin = 60.0;

/// [cut] in leather, kept as a picture with [_margin] round it. [trim] is drawn
/// on it before it is kept, so [key] has to say what [trim] would.
ui.Image _panel(
  Cut cut, {
  required Color color,
  required double ratio,
  required Object key,
  double grain = 1,
  void Function(Canvas canvas)? under,
  void Function(Canvas canvas)? trim,
}) => Baked.of(
  (key, cut, color, grain),
  Size(cut.size.width + _margin * 2, cut.size.height + _margin * 2),
  ratio,
  (c) {
    c.translate(_margin, _margin);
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
]) => canvas.drawImageRect(
  image,
  Rect.fromLTWH(0, 0, image.width + .0, image.height + .0),
  (at - const Offset(_margin, _margin)) &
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

/// Sews along [path]: thread that stands proud of a line pressed for it.
void _sew(Canvas canvas, Path path, Color leather) {
  const long = 5.0, gap = 3.1;
  final shade = Paint()
    ..color = _deep(leather, .8).withValues(alpha: .42)
    ..strokeWidth = 1.1
    ..strokeCap = StrokeCap.round;
  final thread = Paint()
    ..color = Color.lerp(leather, const Color(0xFFFFFDF8), .9)!
    ..strokeWidth = 1.25
    ..strokeCap = StrokeCap.round;
  for (final metric in path.computeMetrics()) {
    final count = (metric.length / (long + gap)).floor();
    final pitch = metric.length / count;
    for (var i = 0; i < count; i++) {
      final a = metric.getTangentForOffset(pitch * i + gap / 2)!.position;
      final b = metric.getTangentForOffset(pitch * i + gap / 2 + long)!;
      canvas
        ..drawLine(
          a + const Offset(-.25, -.75),
          b.position + const Offset(-.25, -.75),
          shade,
        )
        ..drawLine(a, b.position, thread);
    }
  }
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
        ..color = _deep(leather, .8).withValues(alpha: .34),
    )
    ..drawPath(
      path.shift(const Offset(0, .4)),
      line
        ..strokeWidth = 1
        ..color = Colors.white.withValues(alpha: .6),
    );
}

/// Words pressed into the leather: dark where they go down, and the far edge
/// catching the light.
void _emboss(Canvas canvas, String words, double size, Offset at, Color hide) {
  void press(Offset by, Color color) {
    final text = TextPainter(
      text: TextSpan(
        text: words,
        style: SpendWiseType.meta.copyWith(
          fontSize: size,
          fontWeight: FontWeight.w600,
          letterSpacing: size * .2,
          color: color,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    // Spacing follows the last letter too, and would push the line left.
    text.paint(
      canvas,
      at + by - Offset((text.width - size * .2) / 2, text.height / 2),
    );
    text.dispose();
  }

  press(const Offset(0, .8), Colors.white.withValues(alpha: .5));
  press(Offset.zero, _deep(hide, .82).withValues(alpha: .84));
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
  }) : super(repaint: LeatherShader.ready);

  final double ratio;
  final bool savings;

  /// Pressed into it, low in the middle, at the size [type].
  final String words;
  final double type;

  @override
  void paint(Canvas canvas, Size size) {
    final leather = savings ? savingsLeather : walletLeather;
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
        _blot(c, low(5, size.height * .5, 3), light ? .22 : .45, 3.5);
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
              [const Color(0x99FFFFFF), const Color(0x00FFFFFF)],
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

  /// The half of the snap that stays on the wallet, under its leather: a ring
  /// it has worn.
  static void _socket(Canvas c, Offset at, double width, Color leather) {
    final r = width * .024;
    c
      ..drawCircle(
        at,
        r,
        Paint()
          ..shader = ui.Gradient.linear(
            at - Offset(r * .5, r),
            at + Offset(r * .5, r),
            [
              leather.darker(.5).withValues(alpha: .16),
              Colors.white.withValues(alpha: .10),
            ],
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
            [
              leather.darker(.5).withValues(alpha: .55),
              Colors.white.withValues(alpha: .75),
            ],
          ),
      );
  }

  @override
  bool shouldRepaint(WalletFront old) =>
      groundMoved(old) ||
      old.ratio != ratio ||
      old.savings != savings ||
      old.words != words ||
      old.type != type;
}

/// The back of the wallet and its lining, which show as a rim above the front.
class WalletBack extends CustomPainter with GroundAware {
  WalletBack(this.ratio, {required this.savings})
    : super(repaint: LeatherShader.ready);

  final double ratio;
  final bool savings;

  @override
  void paint(Canvas canvas, Size size) {
    final leather = _deep(savings ? savingsLeather : walletLeather, .22);
    final cut = Cut(size, top: size.width * .062, foot: size.width * .085);
    final image = _panel(
      cut,
      color: leather,
      ratio: ratio,
      key: 'back',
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
              ..color = Colors.white.withValues(alpha: .22),
          )
          ..drawPath(
            cut.outline(.5),
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = .9
              ..shader = ui.Gradient.linear(
                Offset.zero,
                Offset(0, size.width * .1),
                [const Color(0x80FFFFFF), const Color(0x00FFFFFF)],
              ),
          );
      },
    );
    _lay(canvas, image, ratio);
  }

  @override
  bool shouldRepaint(WalletBack old) =>
      groundMoved(old) || old.ratio != ratio || old.savings != savings;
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
  }) : super(repaint: Listenable.merge([moves, LeatherShader.ready]));

  final double ratio;
  final bool savings;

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
      _lay(canvas, image, ratio, Offset(-measure.strap.width / 2, 0), light);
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

  Color get _leather => savings ? savingsLeather : walletLeather;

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
    final cut = _shape(measure), leather = _leather;
    return _panel(
      cut,
      color: leather,
      ratio: ratio,
      key: 'strap',
      trim: (c) {
        c.drawPath(
          cut.outline(.55),
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1
            ..color = Colors.white.withValues(alpha: .34),
        );
        // Where it bends over the back it turns away from the light.
        c.drawRect(
          Rect.fromLTWH(.5, 0, cut.size.width - 1, 11),
          Paint()
            ..shader = ui.Gradient.linear(Offset.zero, const Offset(0, 11), [
              leather.darker(.7).withValues(alpha: .26),
              leather.darker(.7).withValues(alpha: 0),
            ]),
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
    final cut = _shape(measure), leather = _deep(_leather, .30);
    return _panel(
      cut,
      color: leather,
      ratio: ratio,
      key: 'strap under',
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

  /// A domed cap of polished metal, set in the leather.
  static void _snap(Canvas c, Offset at, double r, Color leather) {
    c
      ..drawCircle(
        at + const Offset(.4, 1.2),
        r + 1,
        Paint()
          ..color = _deep(leather, .85).withValues(alpha: .45)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 1.6),
      )
      ..drawCircle(at, r + 1.1, Paint()..color = _deep(leather, .5))
      ..drawCircle(at, r, _metal(at, r))
      // The dome turns the light round, so it is bright again low down.
      ..drawCircle(
        at,
        r * .74,
        Paint()
          ..shader = ui.Gradient.radial(
            at - Offset(r * .28, r * .34),
            r * 1.25,
            const [Color(0xFFFBF9F5), Color(0xFFEDE8E0), Color(0xFFCFC7BC)],
            const [0, .5, 1],
          ),
      );
  }

  @override
  bool shouldRepaint(WalletStrap old) =>
      groundMoved(old) || old.ratio != ratio || old.savings != savings;
}
