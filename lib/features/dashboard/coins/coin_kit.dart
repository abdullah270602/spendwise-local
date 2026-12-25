import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

import '../../../app/theme.dart';

/// The two shaders, loaded once for the life of the app.
abstract final class CoinShaders {
  static final ready = ValueNotifier<CoinPainter?>(null);

  /// True on a phone that cannot run them: plain coins are then the picture.
  static final failed = ValueNotifier(false);
  static bool _asked = false;

  static Future<void> load() async {
    if (_asked) return;
    _asked = true;
    try {
      final [coin, place] = await Future.wait([
        for (final name in ['coin', 'place'])
          ui.FragmentProgram.fromAsset('shaders/coins_$name.frag'),
      ]);
      ready.value = CoinPainter._(
        coin.fragmentShader(),
        place.fragmentShader(),
      );
    } catch (_) {
      failed.value = true;
    }
  }
}

/// Where the camera is, how large a coin is, and where the lamp hangs.
@immutable
class CoinStage {
  CoinStage({
    required this.radius,
    required this.thickness,
    required double elevation,
    required this.reeds,
    required this.pixel,
    double lamp = 0,
  }) : sin = math.sin(elevation),
       cos = math.cos(elevation) {
    // The lamp swings from one side to the other, and down as it goes.
    final angle = -.62 + lamp;
    final x = math.sin(angle) * .74, y = .74, z = .30 + math.cos(angle) * .25;
    final far = math.sqrt(x * x + y * y + z * z);
    lx = x / far;
    ly = y / far;
    lz = z / far;
  }

  /// Logical pixels.
  final double radius, thickness;

  /// The radius the milling is cut for, whatever size it is drawn.
  final double reeds;
  final double pixel;
  final double sin, cos;

  /// Towards the lamp, in the room: right, up, nearer.
  late final double lx, ly, lz;

  /// How far up the screen one coin's thickness carries the next.
  double get rise => thickness * cos;
}

/// One coin to draw. Lengths in logical pixels, on the table's own axes.
class Coin {
  double x = 0, height = 0, near = 0;

  /// The coin's axis: 0,1,0 lies flat, 0,-1,0 is turned over.
  double ax = 0, ay = 1, az = 0;
  double spin = 0;
  double alpha = 1;

  /// Against a whole coin.
  double thick = 1;

  /// The coin above it, relative to this one; [aboveSolid] 0 is none.
  double aboveX = 0, aboveNear = 0, aboveGap = 0, aboveSolid = 0;

  /// Rests under another: only its lower half can be seen.
  bool covered = false;
  double dim = 1;

  /// How deeply the mark is struck into its faces, 0 for a plain field.
  double device = 0;
  Color top = const Color(0xFF000000);
  Color under = const Color(0xFF000000);
  Color side = const Color(0xFF000000);

  /// The stack standing beside it, seen in the glaze of its edge: from the
  /// right above 0, from the left below, and not at all at 0.
  Color beside = const Color(0xFF000000);
  double besideFrom = 0;

  void lie() {
    ax = az = aboveX = aboveNear = aboveGap = aboveSolid = spin = device =
        besideFrom = 0;
    ay = alpha = thick = dim = 1;
    covered = false;
  }

  /// Leans by small angles: to the right, and towards the viewer.
  void lean(double right, double near) {
    final far = math.sqrt(1 + right * right + near * near);
    ax = right / far;
    ay = 1 / far;
    az = near / far;
  }
}

/// Draws coins and the places they stand in.
class CoinPainter {
  CoinPainter._(this._coin, this._place);

  final ui.FragmentShader _coin, _place;
  final _paint = Paint();
  var _at = 0;

  void _set(ui.FragmentShader shader, double value) =>
      shader.setFloat(_at++, value);

  void _tint(ui.FragmentShader shader, Color c) {
    _set(shader, c.r * c.r);
    _set(shader, c.g * c.g);
    _set(shader, c.b * c.b);
  }

  void _drawCoin(Canvas canvas, CoinStage stage, Offset foot, Coin coin) {
    final r = stage.radius, half = stage.thickness * coin.thick / 2;
    final centre =
        foot +
        Offset(
          coin.x,
          coin.near * stage.sin - (coin.height + half) * stage.cos,
        );
    _at = 0;
    void set(double value) => _set(_coin, value);
    set(centre.dx);
    set(centre.dy);
    set(r);
    set(half / r);
    set((stage.reeds * .95).roundToDouble().clamp(44, 96));
    set(stage.pixel);
    final ay = coin.ay * stage.cos - coin.az * stage.sin;
    final az = coin.ay * stage.sin + coin.az * stage.cos;
    set(coin.ax);
    set(ay);
    set(az);
    // Leaning carries the device round with it; near never leaves the page.
    final flat = math.sqrt(
      math.max(1e-6, coin.ax * coin.ax + coin.ay * coin.ay),
    );
    final ry = -coin.ax / flat;
    set(coin.ay / flat);
    set(ry * stage.cos);
    set(ry * stage.sin);
    set(coin.spin);
    set(stage.lx);
    set(stage.ly * stage.cos - stage.lz * stage.sin);
    set(stage.ly * stage.sin + stage.lz * stage.cos);
    set(stage.sin);
    set(stage.cos);
    set(coin.aboveX / r);
    set(coin.aboveNear / r);
    set(coin.aboveGap / r);
    set(coin.aboveSolid);
    set(coin.alpha);
    set(SpendWiseColors.ground.isLight ? 1 : 0);
    set(coin.dim);
    set(coin.device);
    _tint(_coin, coin.top);
    _tint(_coin, coin.under);
    _tint(_coin, coin.side);
    _tint(_coin, coin.beside);
    set(coin.besideFrom);
    final wide =
        r * math.sqrt(math.max(0, 1 - coin.ax * coin.ax)) +
        half * coin.ax.abs() +
        1;
    final tall = r * math.sqrt(math.max(0, 1 - ay * ay)) + half * ay.abs() + 1;
    canvas.drawRect(
      Rect.fromLTRB(
        centre.dx - wide,
        coin.covered
            ? centre.dy - half * stage.cos - r * .22
            : centre.dy - tall,
        centre.dx + wide,
        centre.dy + tall,
      ),
      _paint..shader = _coin,
    );
  }

  void _drawPlace(
    Canvas canvas,
    CoinStage stage,
    Offset foot, {
    required double height,
    required double hole,
    required Color tone,
    required double presence,
  }) {
    final mouth = stage.radius * _mouth;
    _at = 0;
    void set(double value) => _set(_place, value);
    final light = SpendWiseColors.ground.isLight;
    final castX = -stage.lx / stage.ly, castZ = -stage.lz / stage.ly;
    set(foot.dx);
    set(foot.dy);
    set(mouth);
    set(stage.pixel);
    set(stage.sin);
    set(stage.cos);
    set(castX);
    set(castZ);
    set(light ? .34 : .62);
    set(height / mouth);
    set(1 / _mouth);
    set((_seat + hole) / mouth);
    set(presence);
    _tint(_place, tone);
    _tint(_place, SpendWiseColors.bg);
    set(light ? 1 : 0);
    set((hole / stage.thickness).clamp(0, 1));
    // The shadow is let out only as far as it can be seen.
    final reach = Offset(castX, castZ * stage.sin) * height;
    final spread =
        2.4 * mouth + 1.2 * height * math.sqrt(castX * castX + castZ * castZ);
    canvas.drawRect(
      Rect.fromCenter(
        center: foot,
        width: mouth * 3.6,
        height: mouth * 3.6 * stage.sin,
      ).expandToInclude(
        Rect.fromCenter(
          center: foot + reach,
          width: spread,
          height: spread * stage.sin,
        ),
      ),
      _paint..shader = _place,
    );
  }
}

/// A seat is a little wider than a coin and this deep.
const _mouth = 1.09;
const _seat = 1.6;

/// Draws the place at [foot]. [height] is how tall the stack in it stands,
/// [hole] how deep it goes when more is owed than there is.
void paintPlace(
  Canvas canvas,
  CoinStage stage,
  Offset foot, {
  double height = 0,
  double hole = 0,
  double presence = 1,
}) {
  final painter = CoinShaders.ready.value;
  if (painter != null) {
    return painter._drawPlace(
      canvas,
      stage,
      foot,
      height: height,
      hole: hole,
      tone: SpendWiseColors.spend,
      presence: presence,
    );
  }
  canvas.drawOval(
    Rect.fromCenter(
      center: foot,
      width: stage.radius * 2 * _mouth,
      height: stage.radius * 2 * _mouth * stage.sin,
    ),
    Paint()
      ..color = Color.lerp(
        SpendWiseColors.bg,
        hole > 0 ? SpendWiseColors.spend : const Color(0xFF000000),
        hole > 0 ? .4 : .2,
      )!,
  );
}

void paintCoin(Canvas canvas, CoinStage stage, Offset foot, Coin coin) {
  if (coin.alpha <= 0) return;
  final painter = CoinShaders.ready.value;
  if (painter != null) return painter._drawCoin(canvas, stage, foot, coin);
  final face = Rect.fromCenter(
    center:
        foot +
        Offset(
          coin.x,
          coin.near * stage.sin -
              (coin.height + stage.thickness * coin.thick) * stage.cos,
        ),
    width: stage.radius * 2,
    height: stage.radius * 2 * stage.sin,
  );
  final under = face.shift(Offset(0, stage.rise * coin.thick - .8));
  final body = Paint()
    ..color = Color.lerp(coin.side, const Color(0xFF000000), .3)!;
  canvas
    ..drawOval(under, body)
    ..drawRect(
      Rect.fromLTRB(
        face.left,
        face.center.dy,
        face.right,
        math.max(face.center.dy, under.center.dy),
      ),
      body,
    )
    ..drawOval(face, Paint()..color = coin.top);
}

/// How far the nth coin of a stack sits from true: right and nearer, -1..1.
/// The same every time, so a stack never shuffles under a repaint.
(double, double) untidy(int seed) {
  double hash(int n) {
    final v = math.sin(n * 127.1 + 11.7) * 43758.5453;
    return (v - v.floorToDouble()) * 2 - 1;
  }

  return (hash(seed), hash(seed + 97));
}

/// Runs [step] while it returns true, then stops.
class CoinClock extends ChangeNotifier {
  CoinClock(TickerProvider vsync, this.step) {
    _ticker = vsync.createTicker(_tick);
  }

  /// Advances by the given seconds; false once nothing is moving.
  final bool Function(double dt) step;
  late final Ticker _ticker;
  Duration _last = Duration.zero;

  void wake() {
    if (_ticker.isActive) return;
    _last = Duration.zero;
    _ticker.start();
  }

  void redraw() => notifyListeners();

  void _tick(Duration now) {
    // A dropped frame slows the coins; it never throws them.
    var left = math.min((now - _last).inMicroseconds / 1e6, .05);
    _last = now;
    var moving = true;
    while (left > 0 && moving) {
      final dt = math.min(left, 1 / 120);
      moving = step(dt);
      left -= dt;
    }
    if (!moving) _ticker.stop();
    notifyListeners();
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }
}
