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

class _HoldToFileState extends State<HoldToFile>
    with SingleTickerProviderStateMixin {
  late final _clock = AnimationController(
    vsync: this,
    duration: Motion.base,
    reverseDuration: Motion.quick,
  );
  final _at = ValueNotifier<int?>(null);
  OverlayEntry? _shown;
  FanPlaces? _places;
  List<CategoryViewData> _offered = const [];

  /// What is being held, which the list may stop showing meanwhile.
  List<TransactionViewData> _held = const [];
  bool _slid = false;

  @override
  void dispose() {
    _remove();
    _clock.dispose();
    _at.dispose();
    super.dispose();
  }

  void _remove() {
    _shown?.remove();
    _shown?.dispose();
    _shown = null;
  }

  void _start(LongPressStartDetails it) {
    Feedback.forLongPress(context);
    _remove();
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
      room: Rect.fromLTRB(
        0,
        view.viewPadding.top,
        box.size.width,
        box.size.height - view.viewPadding.bottom,
      ),
    );
    _slid = false;
    _at.value = null;
    _shown = OverlayEntry(builder: _draw);
    overlay.insert(_shown!);
    _clock
      ..duration = Motion.of(context, Motion.base)
      ..reverseDuration = Motion.of(context, Motion.quick)
      ..forward(from: 0);
  }

  void _move(LongPressMoveUpdateDetails it) {
    if (_shown == null) return;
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
    final messenger = ScaffoldMessenger.of(context);
    _close();
    fileAtOnce(messenger, widget.viewModel, _held, _offered[at].name);
  }

  void _close() => _clock.reverse().whenComplete(() {
    if (mounted) _remove();
  });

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
            at: _at,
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
  FanPlaces({required this.finger, required int count, required this.room}) {
    final within = Rect.fromLTRB(
      room.left + _side,
      room.top + _half,
      room.right - _side,
      room.bottom - _half - _name,
    );
    var least = double.infinity;
    for (final (reach, step, flat, cost) in _shapes) {
      for (var i = 0; i < 72; i++) {
        final turned = i * math.pi / 36;
        final off = math.min(turned, 2 * math.pi - turned) + cost;
        if (off >= least) continue;
        final places = [
          for (var at = 0; at < count; at++)
            () {
              final angle = turned + (at - (count - 1) / 2) * step;
              return finger +
                  Offset(math.sin(angle), -math.cos(angle) * flat) * reach;
            }(),
        ];
        if (!places.every(within.contains)) continue;
        final top = math.min(
          finger.dy - 40,
          places.map((it) => it.dy).reduce(math.min) - _half,
        );
        final fits = top - _words >= room.top;
        final worth = off + (fits ? 0 : 1) + _covered(places) * .5;
        if (worth >= least) continue;
        least = worth;
        spots = places;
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

  /// The middle of each face, one after another round the finger.
  late List<Offset> spots;

  /// The top of the words: over it all, or under it where that has no room.
  late double wordsAt;

  /// How far out, how far apart, how tall, and how much worse than the first.
  static const _shapes = [
    (140.0, .56, 1.3, 0.0),
    (142.0, .56, 1.0, .05),
    (168.0, .54, 1.0, .1),
    (150.0, .54, .8, .2),
    (184.0, .5, 1.0, .2),
    (210.0, .44, 1.0, .3),
    (176.0, .4, 1.0, .4),
    (216.0, .3, 1.0, .5),
  ];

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
    required this.at,
    required this.places,
    required this.categories,
    required this.tones,
    required this.current,
    required this.held,
    required this.asks,
  });

  final Animation<double> clock;
  final ValueNotifier<int?> at;
  final FanPlaces places;
  final List<CategoryViewData> categories;
  final CategoryTones tones;
  final String? current;
  final String held;
  final String asks;

  @override
  Widget build(BuildContext context) => MediaQuery.withClampedTextScaling(
    maxScaleFactor: 1.3,
    child: ListenableBuilder(
      listenable: Listenable.merge([clock, at]),
      builder: (context, _) {
        final chosen = at.value;
        final seen = Curves.easeOut.transform(clock.value);
        return Stack(
          children: [
            Positioned.fill(
              child: ColoredBox(
                color: SpendWiseColors.bg.withValues(alpha: .9 * seen),
              ),
            ),
            Positioned.fromRect(
              rect: Rect.fromCircle(
                center: places.finger,
                radius: FanPlaces.still,
              ),
              child: Opacity(
                opacity: seen,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(color: SpendWiseColors.line, width: 1.5),
                  ),
                ),
              ),
            ),
            for (final (i, it) in categories.indexed)
              _face(context, i, it, chosen),
            Positioned(
              left: SpendWiseTheme.gutter,
              right: SpendWiseTheme.gutter,
              top: places.wordsAt,
              child: Opacity(
                opacity: seen,
                child: Column(
                  children: [
                    Text(
                      held,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: SpendWiseType.meta,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      chosen == null ? asks : categories[chosen].name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: chosen == null
                          ? SpendWiseType.row
                          : SpendWiseType.title,
                    ),
                  ],
                ),
              ),
            ),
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
  ) {
    // One after another, out of the finger.
    final from = i * .05;
    final t = Motion.curve.transform(
      ((clock.value - from) / (1 - .05 * categories.length)).clamp(0, 1),
    );
    final here = i == chosen, tone = tones.of(category.name);
    const wide = 78.0, face = 2 * FanPlaces._half;
    final spot = Offset.lerp(places.finger, places.spots[i], t)!;
    return Positioned(
      left: spot.dx - wide / 2,
      top: spot.dy - face / 2,
      width: wide,
      child: Opacity(
        opacity: t,
        child: AnimatedOpacity(
          duration: Motion.of(context, Motion.quick),
          opacity: chosen == null || here ? 1 : .45,
          child: Column(
            children: [
              AnimatedScale(
                duration: Motion.of(context, Motion.quick),
                curve: Motion.curve,
                scale: lerpDouble(.6, here ? 1.22 : 1, t)!,
                child: AnimatedContainer(
                  duration: Motion.of(context, Motion.quick),
                  width: face,
                  height: face,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: here ? tone : SpendWiseColors.surfaceRaised,
                    border: Border.all(
                      color: category.name == current && !here
                          ? SpendWiseColors.fg
                          : SpendWiseColors.line,
                      width: category.name == current ? 2 : 1,
                    ),
                  ),
                  child: Center(
                    child: CategoryMark(
                      category.name,
                      tone: here ? SpendWiseColors.bg : tone,
                      size: 38,
                    ),
                  ),
                ),
              ),
              // The one that is meant is named in large over the fan.
              AnimatedOpacity(
                duration: Motion.of(context, Motion.quick),
                opacity: here ? 0 : 1,
                child: Padding(
                  padding: const EdgeInsets.only(top: 3),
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
