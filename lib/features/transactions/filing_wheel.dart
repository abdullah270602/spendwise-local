import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app/category_tones.dart';
import '../../app/currencies.dart';
import '../../app/money_words.dart';
import '../../app/motion.dart';
import '../../app/theme.dart';
import '../../widgets/entry_mark.dart';
import '../../widgets/glaze_kit.dart';
import '../shell/spendwise_view_model.dart';
import 'filing.dart';

/// Holding [child] opens the categories used most in a fan around the finger.
///
/// Slid towards one and let go, [entries] are filed there and nothing else is
/// asked. Let go without sliding, the sheet opens instead, which has the rest.
/// Slid out and back again, nothing happens at all.
class HoldToFile extends StatefulWidget {
  const HoldToFile({
    super.key,
    required this.viewModel,
    required this.entries,
    required this.onSheet,
    required this.child,
  });

  final SpendWiseViewModel viewModel;
  final List<TransactionViewData> entries;
  final VoidCallback onSheet;
  final Widget child;

  /// Shorter than a long press elsewhere: this is the quick way.
  static const wait = Duration(milliseconds: 350);

  @override
  State<HoldToFile> createState() => _HoldToFileState();
}

class _HoldToFileState extends State<HoldToFile> with TickerProviderStateMixin {
  late final _clock = AnimationController(
    vsync: this,
    duration: Motion.base,
    reverseDuration: Motion.quick,
  );

  /// The one that was let go on, on its way into the row.
  late final _sent = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 500),
  );
  final _at = ValueNotifier<int?>(null);
  final _moved = ValueNotifier(Offset.zero);

  /// What is filed when it lands.
  VoidCallback? _landing;
  OverlayEntry? _shown;
  FanPlaces? _places;
  List<CategoryViewData> _offered = const [];

  /// What is being held, which the list may stop showing meanwhile.
  List<TransactionViewData> _held = const [];
  bool _slid = false;

  @override
  void dispose() {
    // The row may go while it is on its way. It is filed all the same.
    if (_landing case final land?) Future.microtask(land);
    _remove();
    _clock.dispose();
    _sent.dispose();
    _at.dispose();
    _moved.dispose();
    super.dispose();
  }

  void _remove() {
    _shown?.remove();
    _shown?.dispose();
    _shown = null;
  }

  void _start(LongPressStartDetails it) {
    Feedback.forLongPress(context);
    _land();
    _remove();
    _sent.value = 0;
    _held = [
      for (final entry in widget.entries)
        if (entry.canBeFiled && entry.kind == widget.entries.first.kind) entry,
    ];
    // Why it cannot be filed is said by the sheet's side of this.
    if (_held.length != widget.entries.length) {
      _held = const [];
      return widget.onSheet();
    }
    _offered = offeredToday(widget.viewModel, _held.first.kind);
    final overlay = Overlay.of(context, rootOverlay: true);
    final box = overlay.context.findRenderObject()! as RenderBox;
    final view = MediaQuery.of(overlay.context);
    _places = FanPlaces(
      finger: box.globalToLocal(it.globalPosition),
      count: _offered.length,
      row: _row(),
      room: Rect.fromLTRB(
        0,
        view.viewPadding.top,
        box.size.width,
        box.size.height - view.viewPadding.bottom,
      ),
    );
    _slid = false;
    _at.value = null;
    _moved.value = Offset.zero;
    _shown = OverlayEntry(builder: _draw);
    overlay.insert(_shown!);
    _clock
      ..duration = Motion.of(context, Motion.base)
      ..reverseDuration = Motion.of(context, Motion.quick)
      ..forward(from: 0);
  }

  void _move(LongPressMoveUpdateDetails it) {
    if (_shown == null) return;
    _moved.value = it.offsetFromOrigin;
    final next = _places!.towards(it.offsetFromOrigin);
    if (next != null) _slid = true;
    if (next == _at.value) return;
    HapticFeedback.selectionClick();
    _at.value = next;
    if (next == null) _shown!.markNeedsBuild();
  }

  void _end(LongPressEndDetails _) {
    if (_shown == null) return;
    final at = _at.value;
    if (at == null) {
      _close();
      if (!_slid) widget.onSheet();
      return;
    }
    final category = _offered[at].name;
    // It is there already, so there is nothing to carry.
    if (_held.every((it) => it.category == category)) return _close();
    final messenger = ScaffoldMessenger.of(context);
    final model = widget.viewModel, held = _held;
    _landing = () => fileAtOnce(messenger, model, held, category);
    HapticFeedback.lightImpact();
    if (Motion.reduced(context)) {
      _land();
      return _close();
    }
    _sent.forward(from: 0).whenComplete(() {
      if (!mounted) return;
      HapticFeedback.mediumImpact();
      _land();
      _close();
    });
  }

  void _land() {
    final land = _landing;
    _landing = null;
    land?.call();
  }

  void _close() => _clock.reverse().whenComplete(() {
    if (mounted) _remove();
  });

  /// Where the row is on the screen now, or null when it is not.
  Rect? _row() {
    if (!mounted) return null;
    final box = context.findRenderObject();
    return box is RenderBox && box.attached && box.hasSize
        ? box.localToGlobal(Offset.zero) & box.size
        : null;
  }

  @override
  Widget build(BuildContext context) => RawGestureDetector(
    // The row says "Change category" itself, and that opens the sheet.
    excludeFromSemantics: true,
    gestures: {
      LongPressGestureRecognizer:
          GestureRecognizerFactoryWithHandlers<LongPressGestureRecognizer>(
            () => LongPressGestureRecognizer(duration: HoldToFile.wait),
            (it) => it
              ..onLongPressStart = _start
              ..onLongPressMoveUpdate = _move
              ..onLongPressEnd = _end
              ..onLongPressCancel = () {
                if (_shown != null) _close();
              },
          ),
    },
    child: widget.child,
  );

  Widget _draw(BuildContext context) {
    final one = _held.length == 1 ? _held.single : null;
    final name = _held.every((it) => it.title == _held.first.title)
        ? _held.first.title
        : '';
    return ExcludeSemantics(
      child: IgnorePointer(
        child: Material(
          type: MaterialType.transparency,
          child: _Fan(
            clock: _clock,
            sent: _sent,
            at: _at,
            moved: _moved,
            row: _row,
            places: _places!,
            categories: _offered,
            tones: widget.viewModel.tonesFor(const []),
            current: _held.every((it) => it.category == _held.first.category)
                ? _held.first.category
                : null,
            held: [
              if (name.isNotEmpty) name,
              one == null
                  ? '${_held.length} entries'
                  : formatMoney(
                      widget.viewModel.moneyOf(one).lead,
                      signed: true,
                    ),
            ].join(' · '),
            asks: _slid
                ? 'Let go to leave it'
                : 'Slide to one, or let go for more',
          ),
        ),
      ),
    );
  }
}

/// Where each category stands around the finger.
///
/// Over it where there is room, so that the hand covers none of them. Near a
/// side or the top it turns away from there, and no further than it has to.
@visibleForTesting
class FanPlaces {
  FanPlaces({
    required this.finger,
    required int count,
    required this.room,
    Rect? row,
  }) {
    final within = Rect.fromLTRB(
      room.left + _side,
      room.top + _half,
      room.right - _side,
      room.bottom - _half - _name,
    );
    var least = double.infinity;
    for (final (reach, step, flat, lift, cost) in _shapes) {
      for (var i = 0; i < 72; i++) {
        final turned = i * math.pi / 36;
        final off = math.min(turned, 2 * math.pi - turned) + cost;
        if (off >= least) continue;
        final places = [
          for (var at = 0; at < count; at++)
            () {
              final angle = turned + (at - (count - 1) / 2) * step;
              return finger +
                  Offset(0, -lift) +
                  Offset(math.sin(angle), -math.cos(angle) * flat) * reach;
            }(),
        ];
        if (!places.every(within.contains)) continue;
        final top = math.min(
          finger.dy - 40,
          places.map((it) => it.dy).reduce(math.min) - _half,
        );
        final fits = top - _words >= room.top;
        final over =
            row != null && places.any((it) => _whole(it).overlaps(row));
        final worth =
            off + (fits ? 0 : 1) + _covered(places) * .5 + (over ? .25 : 0);
        if (worth >= least) continue;
        least = worth;
        spots = places;
        lit = over ? null : row;
        wordsAt = fits
            ? top - _words
            : places.map((it) => it.dy).fold(finger.dy, math.max) +
                  _half +
                  _name +
                  8;
      }
    }
    // A screen too small for any of them, which no phone is.
    if (least == double.infinity) {
      spots = [
        for (var at = 0; at < count; at++)
          finger + Offset.fromDirection(-math.pi * (at + 1) / (count + 1), 120),
      ];
      wordsAt = room.top;
    }
  }

  final Offset finger;
  final Rect room;

  /// The row that is held, when nothing stands on it and it can stay lit.
  Rect? lit;

  /// The middle of each face, one after another round the finger.
  late List<Offset> spots;

  /// The top of the words: over it all, or under it where that has no room.
  late double wordsAt;

  /// How far out, how far apart, how tall, how far over the finger, and how
  /// much worse than the first.
  static const _shapes = [
    (140.0, .56, 1.3, 72.0, 0.0),
    (140.0, .56, 1.3, 0.0, .02),
    (142.0, .56, 1.0, 0.0, .05),
    (168.0, .54, 1.0, 0.0, .1),
    (150.0, .54, .8, 0.0, .2),
    (184.0, .5, 1.0, 0.0, .2),
    (210.0, .44, 1.0, 0.0, .3),
    (176.0, .4, 1.0, 0.0, .4),
    (216.0, .3, 1.0, 0.0, .5),
  ];

  static Rect _whole(Offset face) => Rect.fromLTRB(
    face.dx - _half,
    face.dy - _half,
    face.dx + _half,
    face.dy + _half + _name - 6,
  );

  /// How much the one at [spot] feels the finger, 0 to 1.
  double pull(Offset spot, Offset moved) {
    if (moved == Offset.zero) return 0;
    final way = spot - finger;
    final turn = (way.direction - moved.direction).abs();
    final off = turn > math.pi ? 2 * math.pi - turn : turn;
    return (1 - off / .7).clamp(0.0, 1.0) *
        (moved.distance / (way.distance * .6)).clamp(0.0, 1.0);
  }

  /// How many names have another's face over them.
  static int _covered(List<Offset> places) {
    var covered = 0;
    for (final it in places) {
      final name = Rect.fromLTWH(it.dx - 34, it.dy + _half, 68, _name - 4);
      for (final other in places) {
        if (other != it &&
            name.overlaps(Rect.fromCircle(center: other, radius: _half - 2))) {
          covered++;
        }
      }
    }
    return covered;
  }

  /// Half a face, what stands between a face and the side, and its name.
  static const _half = 28.0;
  static const _side = 40.0;
  static const _name = 34.0;

  /// The room the words take.
  static const _words = 66.0;

  /// How far the finger goes before it means one of them.
  static const still = 34.0;

  /// The one [moved] points at. Short of them all, the way it goes
  /// decides, so a short slide does and nobody has to reach.
  int? towards(Offset moved) {
    if (moved.distance < still) return null;
    // On a face or its name, it is that one, wherever it came from.
    final at = finger + moved;
    double away(Offset face) => math.min(
      (face - at).distance,
      (face.translate(0, _half + _name / 2) - at).distance,
    );
    final near = List.generate(
      spots.length,
      (i) => i,
    ).reduce((a, b) => away(spots[b]) < away(spots[a]) ? b : a);
    if (away(spots[near]) <= _half + 6) return near;
    double off(Offset spot) {
      final by = ((spot - finger).direction - moved.direction).abs();
      return by > math.pi ? 2 * math.pi - by : by;
    }

    var best = 0;
    for (var i = 1; i < spots.length; i++) {
      if (off(spots[i]) < off(spots[best])) best = i;
    }
    // Pointing away from all of them is not choosing the nearest.
    return off(spots[best]) > .6 ? null : best;
  }
}

class _Fan extends StatelessWidget {
  const _Fan({
    required this.clock,
    required this.sent,
    required this.at,
    required this.moved,
    required this.row,
    required this.places,
    required this.categories,
    required this.tones,
    required this.current,
    required this.held,
    required this.asks,
  });

  final Animation<double> clock;
  final Animation<double> sent;
  final ValueNotifier<int?> at;
  final ValueNotifier<Offset> moved;
  final Rect? Function() row;
  final FanPlaces places;
  final List<CategoryViewData> categories;
  final CategoryTones tones;
  final String? current;
  final String held;
  final String asks;

  static double _part(double t, double from, double to) =>
      ((t - from) / (to - from)).clamp(0.0, 1.0);

  @override
  Widget build(BuildContext context) => MediaQuery.withClampedTextScaling(
    maxScaleFactor: 1.3,
    child: ListenableBuilder(
      listenable: Listenable.merge([clock, sent, at, moved]),
      builder: (context, _) {
        final chosen = at.value;
        final gone = sent.value;
        // All but the chosen one leaves first, and the page comes back while
        // it is still on its way.
        final rest =
            Curves.easeOut.transform(clock.value) * (1 - _part(gone, 0, .35));
        final dark =
            Curves.easeOut.transform(clock.value) *
            (1 - Curves.easeInOut.transform(_part(gone, .15, .85)));
        return Stack(
          children: [
            Positioned.fill(
              child: CustomPaint(
                painter: _Shade(
                  SpendWiseColors.bg.withValues(alpha: .95 * dark),
                  places.lit,
                ),
              ),
            ),
            Positioned.fromRect(
              rect: Rect.fromCircle(
                center: places.finger,
                radius: FanPlaces.still,
              ),
              child: Opacity(
                opacity: rest,
                child: AnimatedContainer(
                  duration: Motion.of(context, Motion.base),
                  curve: Motion.curve,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color:
                        (chosen == null
                                ? SpendWiseColors.fg
                                : tones.of(categories[chosen].name))
                            .withValues(alpha: chosen == null ? .06 : .22),
                  ),
                ),
              ),
            ),
            for (final (i, it) in categories.indexed)
              if (i != chosen) _face(context, i, it, chosen, rest),
            Positioned(
              left: SpendWiseTheme.gutter,
              right: SpendWiseTheme.gutter,
              top: places.wordsAt,
              child: Opacity(
                // Once the page behind them has gone dark.
                opacity: rest * _part(clock.value, .35, 1),
                child: Column(
                  children: [
                    Text(
                      held,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: SpendWiseType.meta,
                    ),
                    const SizedBox(height: 2),
                    SizedBox(
                      height: 38,
                      child: AnimatedSwitcher(
                        duration: Motion.of(context, Motion.quick),
                        transitionBuilder: (child, t) => FadeTransition(
                          opacity: t,
                          child: SlideTransition(
                            position: Tween(
                              begin: const Offset(0, .25),
                              end: Offset.zero,
                            ).animate(t),
                            child: child,
                          ),
                        ),
                        child: Text(
                          chosen == null ? asks : categories[chosen].name,
                          key: ValueKey(chosen),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: chosen == null
                              ? SpendWiseType.row
                              : SpendWiseType.title,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            // Over the others, since it grows and then crosses them.
            if (chosen != null)
              _face(context, chosen, categories[chosen], chosen, rest),
          ],
        );
      },
    ),
  );

  Widget _face(
    BuildContext context,
    int i,
    CategoryViewData category,
    int? chosen,
    double rest,
  ) {
    // One after another, out of the finger.
    final from = i * .05;
    final t = Motion.curve.transform(
      _part(clock.value, from, 1 - .05 * (categories.length - i)),
    );
    final here = i == chosen, tone = tones.of(category.name);
    final gone = here ? sent.value : 0.0;
    final place = places.spots[i];
    final pull = places.pull(place, moved.value);
    // It leans to the finger, more the nearer the finger comes.
    final to = places.finger + moved.value - place;
    final lean = to.distance == 0
        ? Offset.zero
        : to / to.distance * math.min(to.distance, 9 * pull);
    var spot = Offset.lerp(places.finger, place, gone > 0 ? 1 : t)! + lean;
    var size = lerpDouble(.5, 1 + .06 * pull, t)!;
    var seen = here ? t : math.min(t, rest);
    if (gone > 0) {
      final target = row();
      final fly = Curves.easeInOutCubic.transform(_part(gone, .16, 1));
      final end = target == null
          ? spot
          : Offset(target.left + 20, target.center.dy);
      // Round, not straight: up and over, as something that is thrown.
      final over = Offset(
        (spot.dx + end.dx) / 2,
        math.min(spot.dy, end.dy) - 26,
      );
      spot = Offset.lerp(
        Offset.lerp(spot, over, fly),
        Offset.lerp(over, end, fly),
        fly,
      )!;
      // A breath in before it goes, then down to the size of a row's own.
      size =
          1.06 +
          .1 * math.sin(math.pi * _part(gone, 0, .3)) -
          .47 * Curves.easeInOut.transform(_part(gone, .2, 1));
      seen = gone < 1 ? 1 : clock.value;
    }
    const wide = 78.0, face = 2 * FanPlaces._half;
    return Positioned(
      key: ValueKey(category.id),
      left: spot.dx - wide / 2,
      top: spot.dy - face / 2,
      width: wide,
      child: Opacity(
        opacity: seen,
        child: TweenAnimationBuilder(
          tween: Tween<double>(end: here ? 1 : 0),
          duration: Motion.of(context, Motion.base),
          curve: Motion.curve,
          builder: (context, on, _) => Column(
            children: [
              Transform.scale(
                scale: size + .2 * on * (1 - gone),
                child: AnimatedOpacity(
                  duration: Motion.of(context, Motion.quick),
                  opacity: chosen == null || here ? 1 : .4,
                  child: CustomPaint(
                    painter: _FacePainter(tone, on * (1 - gone)),
                    child: SizedBox.square(
                      dimension: face,
                      child: Stack(
                        clipBehavior: Clip.none,
                        children: [
                          Center(
                            child: CategoryMark(
                              category.name,
                              tone: SpendWiseColors.bg,
                              size: 40,
                            ),
                          ),
                          if (category.name == current)
                            Positioned(
                              right: -2,
                              top: -2,
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: SpendWiseColors.fg,
                                ),
                                child: Padding(
                                  padding: const EdgeInsets.all(3),
                                  child: Icon(
                                    Icons.check_rounded,
                                    size: 13,
                                    color: SpendWiseColors.bg,
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              // The one that is meant is named in large over the fan.
              Opacity(
                opacity: (1 - on) * (chosen == null ? 1 : .6),
                child: Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    category.name,
                    maxLines: 2,
                    textAlign: TextAlign.center,
                    overflow: TextOverflow.ellipsis,
                    style: SpendWiseType.meta.copyWith(
                      fontSize: 12,
                      height: 1.1,
                      color: SpendWiseColors.fg,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The page gone dark, all but the row that is held.
class _Shade extends CustomPainter {
  _Shade(this.color, this.lit);

  final Color color;
  final Rect? lit;

  @override
  void paint(Canvas canvas, Size size) {
    final shade = Path()
      ..fillType = PathFillType.evenOdd
      ..addRect(Offset.zero & size);
    if (lit case final row?) {
      shade.addRRect(
        SpendWiseRadius.control.toRRect(
          Rect.fromLTRB(row.left - 10, row.top, row.right + 10, row.bottom),
        ),
      );
    }
    canvas.drawPath(shade, Paint()..color = color);
  }

  @override
  bool shouldRepaint(_Shade old) => old.color != color || old.lit != lit;
}

/// A category as the disc it is everywhere else, seen from straight above.
class _FacePainter extends CustomPainter {
  _FacePainter(this.tone, this.on);

  final Color tone;
  final double on;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero), radius = size.width / 2;
    if (on > 0) {
      canvas.drawCircle(
        center,
        radius + 7 * on,
        Paint()..color = tone.withValues(alpha: .24 * on),
      );
    }
    paintDisc(
      canvas,
      center: center,
      radius: radius,
      tilt: 1,
      thickness: 2,
      color: tone,
      light: .5 * on,
    );
  }

  @override
  bool shouldRepaint(_FacePainter old) => old.tone != tone || old.on != on;
}
