import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import 'motion.dart';

/// Changes every colour in the app in one movement.
///
/// Half of the colours come from the theme and half are read directly, so
/// fading the theme fades half the screen and snaps the rest. Instead a picture
/// is taken of the screen as it was, everything changes under it in one frame,
/// and the picture fades.
class OneMovement extends StatefulWidget {
  const OneMovement({
    super.key,
    required this.stamp,
    required this.hidden,
    required this.locked,
    required this.child,
  });

  /// What decides the colours. When it differs, they have changed.
  final Object stamp;

  /// Tells of [locked] changing.
  final Listenable hidden;

  /// The app is locked: a picture could show what the lock is there to hide.
  final bool Function() locked;

  final Widget child;

  @override
  State<OneMovement> createState() => _OneMovementState();
}

class _OneMovementState extends State<OneMovement>
    with SingleTickerProviderStateMixin {
  final _screen = GlobalKey();
  final _app = GlobalKey();
  late final _fade = AnimationController(vsync: this, duration: Motion.base)
    ..addStatusListener((status) {
      if (status.isCompleted) setState(_drop);
    });
  ui.Image? _before;

  @override
  void initState() {
    super.initState();
    widget.hidden.addListener(_lockMoved);
  }

  @override
  void didUpdateWidget(OneMovement old) {
    super.didUpdateWidget(old);
    if (old.hidden != widget.hidden) {
      old.hidden.removeListener(_lockMoved);
      widget.hidden.addListener(_lockMoved);
    }
    if (old.stamp == widget.stamp) return;
    // The last picture is part of the screen, so a second change that comes
    // while the first still fades begins from exactly what is seen.
    final before = _picture();
    _drop();
    _before = before;
    if (before != null) _fade.forward(from: 0);
    _redraw(_app.currentContext! as Element);
  }

  ui.Image? _picture() {
    final seen = switch (WidgetsBinding.instance.lifecycleState) {
      null || AppLifecycleState.resumed || AppLifecycleState.inactive => true,
      _ => false,
    };
    if (!seen || widget.locked() || Motion.reduced(context)) return null;
    try {
      return (_screen.currentContext!.findRenderObject()! as _RenderScreen)
          .picture(MediaQuery.devicePixelRatioOf(context));
    } catch (_) {
      return null; // The colours still change, only at once.
    }
  }

  /// A page that reads a colour directly is told of nothing when it moves, and
  /// a page that was pushed is not built again by what is under it.
  void _redraw(Element element) {
    element.markNeedsBuild();
    element.visitChildren(_redraw);
  }

  void _lockMoved() {
    if (_before != null && widget.locked()) setState(_drop);
  }

  void _drop() {
    _before?.dispose();
    _before = null;
    _fade.stop();
  }

  @override
  void dispose() {
    widget.hidden.removeListener(_lockMoved);
    _drop();
    _fade.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _Screen(
    key: _screen,
    child: Stack(
      textDirection: TextDirection.ltr,
      fit: StackFit.expand,
      children: [
        RepaintBoundary(key: _app, child: widget.child),
        if (_before case final before?)
          IgnorePointer(
            child: ExcludeSemantics(
              child: FadeTransition(
                opacity: Tween(
                  begin: 1.0,
                  end: 0.0,
                ).chain(CurveTween(curve: Curves.easeInOut)).animate(_fade),
                child: RawImage(image: before, fit: BoxFit.fill),
              ),
            ),
          ),
      ],
    ),
  );
}

class _Screen extends SingleChildRenderObjectWidget {
  const _Screen({super.key, required super.child});

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderScreen();
}

class _RenderScreen extends RenderRepaintBoundary {
  /// The screen as it was last drawn. [toImageSync] refuses once anything has
  /// asked to be painted again, and by now something has.
  ui.Image picture(double ratio) => (layer! as OffsetLayer).toImageSync(
    Offset.zero & size,
    pixelRatio: ratio,
  );
}
