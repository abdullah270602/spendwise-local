import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../../../app/theme.dart';

/// Sets its child on the face of a drum turned by the scroll around it.
///
/// The child is laid out as in any list and only drawn elsewhere: carried
/// round the drum, in perspective, by how far it is from the middle of the
/// screen. Touches and a screen reader follow it there.
class OnDrum extends SingleChildRenderObjectWidget {
  const OnDrum({
    super.key,
    required this.scroll,
    required this.roll,
    this.tile,
    super.child,
  });

  final ScrollPosition scroll;

  /// Turned further than the scroll says, while the drum comes to rest.
  final Animation<double> roll;

  /// The slab under the child, or none for words set straight on the drum.
  final DrumTile? tile;

  @override
  RenderOnDrum createRenderObject(BuildContext context) =>
      RenderOnDrum(scroll, roll, tile, SpendWiseColors.stamp);

  @override
  void updateRenderObject(BuildContext context, RenderOnDrum renderObject) =>
      renderObject
        ..scroll = scroll
        ..roll = roll
        ..tile = tile
        ..stamp = SpendWiseColors.stamp;
}

/// A bare ceramic tile, dipped from the left as far as its balance goes.
@immutable
class DrumTile {
  const DrumTile({required this.glaze, required this.dip, this.press = 0});

  final Color glaze;

  /// 0 bare, 1 glazed from end to end.
  final double dip;

  /// 1 while a thumb is pushing it in.
  final double press;

  static const radius = Radius.circular(20);
  static const thickness = 13.0;

  static Color get bare => SpendWiseColors.ground.isLight
      ? SpendWiseColors.surfaceRaised
      : Color.lerp(SpendWiseColors.bg, SpendWiseColors.fg, .11)!;

  @override
  bool operator ==(Object other) =>
      other is DrumTile &&
      other.glaze == glaze &&
      other.dip == dip &&
      other.press == press;

  @override
  int get hashCode => Object.hash(glaze, dip, press);
}

class RenderOnDrum extends RenderProxyBox {
  RenderOnDrum(this._scroll, this._roll, this._tile, this._stamp);

  static const _radius = 560.0;
  static const _eye = 1000.0;

  /// Where on the drum the light sits, a little above the middle.
  static const _light = -.2;

  ScrollPosition _scroll;
  set scroll(ScrollPosition value) => _swap(_scroll, value, () {
    _scroll = value;
  });

  Animation<double> _roll;
  set roll(Animation<double> value) => _swap(_roll, value, () {
    _roll = value;
  });

  DrumTile? _tile;
  set tile(DrumTile? value) {
    if (value == _tile) return;
    _tile = value;
    markNeedsPaint();
  }

  int _stamp;
  set stamp(int value) {
    if (value == _stamp) return;
    _stamp = value;
    markNeedsPaint();
  }

  void _swap(Listenable old, Listenable next, VoidCallback set) {
    if (identical(old, next)) return;
    if (attached) old.removeListener(markNeedsPaint);
    set();
    if (attached) next.addListener(markNeedsPaint);
    markNeedsPaint();
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _scroll.addListener(markNeedsPaint);
    _roll.addListener(markNeedsPaint);
  }

  @override
  void detach() {
    _scroll.removeListener(markNeedsPaint);
    _roll.removeListener(markNeedsPaint);
    super.detach();
  }

  /// Distance down the screen from the front of the drum to this child.
  double get _away {
    final port = RenderAbstractViewport.of(this) as RenderBox;
    final here = MatrixUtils.transformPoint(
      parent!.getTransformTo(port),
      (parentData! as BoxParentData).offset,
    );
    return here.dy + size.height / 2 - port.size.height * .49;
  }

  double get _angle => _away / _radius + _roll.value;

  Matrix4 _matrix({double sunk = 0}) {
    final angle = _angle;
    return Matrix4.identity()
      ..translateByDouble(size.width / 2, size.height / 2 - _away, 0, 1)
      ..multiply(Matrix4.identity()..setEntry(3, 2, -1 / _eye))
      ..translateByDouble(0, 0, -_radius, 1)
      ..rotateX(-angle)
      ..translateByDouble(-size.width / 2, -size.height / 2, _radius - sunk, 1);
  }

  double get _sunk => (_tile?.press ?? 0) * 16;
  bool get _hidden => _angle.abs() > 1.35;

  @override
  void applyPaintTransform(RenderBox child, Matrix4 transform) =>
      transform.multiply(_matrix(sunk: _sunk));

  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) =>
      !_hidden && hitTestChildren(result, position: position);

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      result.addWithPaintTransform(
        transform: _matrix(sunk: _sunk),
        position: position,
        hitTest: (result, at) => super.hitTestChildren(result, position: at),
      );

  @override
  void paint(PaintingContext context, Offset offset) {
    if (_hidden) return;
    if (_tile case final tile?) _slab(context.canvas, offset, tile);
    context.pushTransform(
      needsCompositing,
      offset,
      _matrix(sunk: _sunk),
      super.paint,
    );
  }

  void _slab(Canvas canvas, Offset offset, DrumTile tile) {
    final angle = _angle;
    final paper = SpendWiseColors.ground.isLight;
    final box = Offset.zero & size;
    final shape = RRect.fromRectAndRadius(box, DrumTile.radius);

    void at(double depth, void Function() draw) {
      canvas
        ..save()
        ..translate(offset.dx, offset.dy)
        ..transform(_matrix(sunk: depth).storage);
      draw();
      canvas.restore();
    }

    // Turning away from the light, and from the eye.
    final faces = math.cos(angle - _light);
    final dark = ((1 - faces) * (paper ? .3 : 1.1)).clamp(0.0, .6);
    final air = ((1 - math.cos(angle)) * .9).clamp(0.0, .7);
    Color lit(Color color, [double shade = 0]) => Color.lerp(
      Color.lerp(color, Colors.black, (dark + shade).clamp(0.0, 1.0)),
      SpendWiseColors.bg,
      air,
    )!;

    final dip = tile.dip.clamp(0.0, 1.0);
    Paint clay(double shade) {
      final glaze = lit(tile.glaze, shade), bare = lit(DrumTile.bare, shade);
      return Paint()
        ..shader = LinearGradient(
          colors: [glaze, glaze, bare, bare],
          stops: [0, dip, dip, 1],
        ).createShader(box);
    }

    at(DrumTile.thickness + 18 - _sunk * .5, () {
      canvas.drawRRect(
        shape.shift(const Offset(0, 16)).deflate(3),
        Paint()
          ..color = Colors.black.withValues(alpha: paper ? .16 : .5)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 12),
      );
    });

    // The edge that shows is the upper one below the middle, in the light,
    // and the lower one above it, in shade.
    final edge = clay(angle > 0 ? (paper ? .1 : .16) : (paper ? .26 : .4));
    for (var depth = DrumTile.thickness; depth > 0; depth -= 1.6) {
      at(depth + _sunk, () => canvas.drawRRect(shape, edge));
    }

    at(_sunk, () {
      canvas.drawRRect(shape, clay(0));
      if (dip > 0 && dip < 1) {
        // Glaze gathers where it stopped.
        final x = size.width * dip;
        canvas
          ..save()
          ..clipRRect(shape)
          ..drawRect(
            Rect.fromLTRB(x, 0, x + 5, size.height),
            Paint()
              ..shader = LinearGradient(
                colors: [
                  Colors.black.withValues(alpha: paper ? .12 : .34),
                  Colors.black.withValues(alpha: 0),
                ],
              ).createShader(Rect.fromLTWH(x, 0, 5, 1)),
          )
          ..drawRect(
            Rect.fromLTRB(x - 1.5, 0, x, size.height),
            Paint()
              ..color = Color.lerp(
                lit(tile.glaze),
                Colors.white,
                .45,
              )!.withValues(alpha: .8),
          )
          ..restore();
      }
      // One light over the whole drum: it stays put and the tiles pass it.
      final shine = (_light - angle) * _radius + size.height / 2;
      final glow = Rect.fromLTRB(0, shine - 130, size.width, shine + 130);
      Paint sheen(double alpha) => Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Colors.white.withValues(alpha: 0),
            Colors.white.withValues(alpha: alpha),
            Colors.white.withValues(alpha: 0),
          ],
        ).createShader(glow);
      if (dip > 0) {
        canvas
          ..save()
          ..clipRect(Rect.fromLTRB(0, 0, size.width * dip, size.height))
          ..drawRRect(shape, sheen(.26))
          ..restore();
      }
      if (dip < 1) {
        canvas
          ..save()
          ..clipRect(
            Rect.fromLTRB(size.width * dip, 0, size.width, size.height),
          )
          ..drawRRect(shape, sheen(paper ? .5 : .05))
          ..restore();
      }
      canvas.drawRRect(
        shape.deflate(.5),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              Colors.white.withValues(alpha: (paper ? .9 : .34) * (1 - air)),
              Colors.white.withValues(alpha: paper ? .2 : .04),
            ],
          ).createShader(box),
      );
    });
  }
}
