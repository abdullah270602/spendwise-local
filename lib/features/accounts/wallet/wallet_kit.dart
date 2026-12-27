import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../../../app/ground.dart';
import '../../../app/theme.dart';

/// The leather shader, loaded once and as the app opens, so that Accounts does
/// not draw its wallets twice. Until it is, and on a phone that cannot run it,
/// the leather is smooth.
abstract final class LeatherShader {
  static final ready = ValueNotifier<ui.FragmentProgram?>(null);
  static bool _asked = false;

  static void load() {
    if (_asked) return;
    _asked = true;
    ui.FragmentProgram.fromAsset('shaders/wallet_leather.frag')
        .then<void>((program) {
          _warm(program);
          ready.value = program;
        }, onError: (_) {});
  }

  /// Draws one pixel with it. A phone builds a shader at its first use, and that
  /// should not be the frame Accounts opens in.
  static void _warm(ui.FragmentProgram program) {
    final recorder = ui.PictureRecorder();
    final shader = program.fragmentShader();
    Canvas(recorder)
        .drawRect(const Rect.fromLTWH(0, 0, 1, 1), Paint()..shader = shader);
    final picture = recorder.endRecording();
    picture.toImageSync(1, 1).dispose();
    picture.dispose();
    shader.dispose();
  }
}

/// How much narrower a card is than the wallet it stands in.
const cardInset = 32.0;

/// What is printed on a card. A card is dark on either ground.
Color get walletInk => Ground.graphite.fg;

/// Money gone, as it reads on something dark.
Color get walletGone => SpendWiseColors.palette.spend;

/// Pictures that never change once made. Drawing leather is dear, drawing a
/// picture of it is not.
abstract final class Baked {
  static final _kept = <Object, ui.Image>{};
  static const _most = 20;

  static ui.Image of(
    Object key,
    Size size,
    double ratio,
    void Function(Canvas canvas) draw,
  ) {
    final whole = (
      key,
      size,
      ratio,
      SpendWiseColors.stamp,
      LeatherShader.ready.value == null,
    );
    final found = _kept.remove(whole);
    if (found != null) return _kept[whole] = found;
    final recorder = ui.PictureRecorder();
    draw(Canvas(recorder)..scale(ratio));
    final picture = recorder.endRecording();
    final image = picture.toImageSync(
      (size.width * ratio).ceil(),
      (size.height * ratio).ceil(),
    );
    picture.dispose();
    if (_kept.length >= _most) _kept.remove(_kept.keys.first)!.dispose();
    return _kept[whole] = image;
  }
}

extension Shaded on Color {
  Color darker(double by) => Color.lerp(this, Colors.black, by)!;
}

/// A value on a spring.
class Sprung {
  Sprung(this.at) : to = at, _aim = at;

  double at;
  double to;
  double speed = 0;

  /// What it is drawn to, on its own way to [to].
  double _aim;

  /// [rate] is how quick it is; [damping] 1 stops dead, less carries past.
  /// [eased], it gathers way and is not struck: told of a new place, whether at
  /// rest or half way to another, its push grows from what it was.
  void step(double dt, double rate, {double damping = 1, bool eased = false}) {
    // Small enough steps that a dropped frame cannot make it ring.
    final parts = (dt * rate / .2).ceil().clamp(1, 12);
    final h = dt / parts;
    // Twice the rate is what the film the wallet is after fits best.
    final gain = eased ? 1 - math.exp(-2 * rate * h) : 1.0;
    for (var i = 0; i < parts; i++) {
      _aim += (to - _aim) * gain;
      speed += (rate * rate * (_aim - at) - 2 * damping * rate * speed) * h;
      at += speed * h;
    }
  }

  bool rests([double near = .001]) =>
      (to - at).abs() < near &&
      (to - _aim).abs() < near &&
      speed.abs() < near * 12;

  /// Moves it and where it is going, as it is.
  void shift(double by) {
    at += by;
    to += by;
    _aim += by;
  }

  /// Puts it at [from], going at [speed]. Told the [rate] it will be stepped at,
  /// it keeps that speed at first: an eased one would drag before its push grew.
  void start(double from, {double speed = 0, double rate = 1}) {
    at = from;
    this.speed = speed;
    final push = 2 * speed / rate, left = to - from;
    _aim =
        from +
        (push * left <= 0
            ? 0
            : push.abs() < left.abs()
            ? push
            : left);
  }

  void settle() {
    at = _aim = to;
    speed = 0;
  }
}

/// A ticker that runs only while something is moving.
class Mover extends ChangeNotifier {
  Mover(TickerProvider vsync, this.step) {
    _ticker = vsync.createTicker(_tick);
  }

  /// Moves everything on by this many seconds; false once it is all at rest.
  final bool Function(double dt) step;
  late final Ticker _ticker;
  Duration _last = Duration.zero;

  void wake() {
    if (_ticker.isActive) return;
    _last = Duration.zero;
    _ticker.start();
  }

  void _tick(Duration now) {
    final dt = ((now - _last).inMicroseconds / 1e6).clamp(0.0, .05);
    _last = now;
    if (!step(dt)) _ticker.stop();
    notifyListeners();
  }

  void redraw() => notifyListeners();

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }
}
