import 'dart:ui' show lerpDouble;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app/motion.dart';
import '../app/theme.dart';
import '../features/shell/spendwise_view_model.dart' show TransactionKind;
import 'glaze_kit.dart';

/// Several rows being marked, for one thing to be done to all of them.
///
/// Kept by whoever outlives the list, so that a list which is let go of and
/// built again finds its marks where they were.
class Choosing extends ChangeNotifier {
  /// In the order they were marked. Null while nothing is being chosen.
  Map<String, TransactionKind>? _marked;

  bool get on => _marked != null;
  Iterable<String> get ids => _marked?.keys ?? const [];
  bool has(String id) => _marked?.containsKey(id) ?? false;

  /// Whether what is marked is money in or money out. The first one says,
  /// because the two are filed under different categories.
  TransactionKind? get kind => _marked?.values.firstOrNull;

  /// Begins, with one marked already when it is known which.
  void start([String? id, TransactionKind kind = TransactionKind.expense]) {
    _marked = {?id: kind};
    notifyListeners();
  }

  void toggle(String id, TransactionKind kind) {
    final marked = _marked;
    if (marked == null) return;
    if (marked.remove(id) == null) marked[id] = kind;
    notifyListeners();
  }

  /// Everything the list shows that could be marked. The list says so as it is
  /// drawn, and nothing is told of it.
  Map<String, TransactionKind> offered = const {};

  /// What marking all of them would mark: those that go the way of what is
  /// marked already, or money out when nothing is.
  List<String> get _all {
    final way =
        kind ??
        (offered.containsValue(TransactionKind.expense)
            ? TransactionKind.expense
            : TransactionKind.income);
    return [
      for (final MapEntry(:key, :value) in offered.entries)
        if (value == way) key,
    ];
  }

  bool get hasAll {
    final all = _all;
    return all.isNotEmpty &&
        all.every((id) => _marked?.containsKey(id) ?? false);
  }

  /// Marks all that is shown, or nothing when all of it is marked.
  void toggleAll() {
    final marked = _marked;
    if (marked == null) return;
    final all = _all;
    if (hasAll) {
      marked.clear();
    } else {
      marked.addAll({for (final id in all) id: offered[id]!});
    }
    notifyListeners();
  }

  void stop() {
    if (!on) return;
    _marked = null;
    notifyListeners();
  }
}

/// A row that can be marked. While nothing is being chosen it is only [child].
///
/// While something is, the whole row marks itself and nothing in it answers on
/// its own. One that cannot be marked is quiet, and touching it says [why].
class Choosable extends StatelessWidget {
  const Choosable({
    super.key,
    required this.choosing,
    required this.id,
    required this.kind,
    required this.child,
    this.why,
  });

  final Choosing choosing;
  final String id;
  final TransactionKind kind;

  /// Why this one cannot be marked, or null when it can.
  final String? why;
  final Widget child;

  static const _in = 'You are choosing money out. This came in.';
  static const _out = 'You are choosing money in. This went out.';

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: choosing,
    child: child,
    builder: (context, child) {
      final marked = choosing.has(id);
      final said =
          why ??
          (choosing.kind == null || choosing.kind == kind
              ? null
              : kind == TransactionKind.income
              ? _in
              : _out);
      void touched() {
        if (said == null) {
          HapticFeedback.selectionClick();
          choosing.toggle(id, kind);
        } else {
          ScaffoldMessenger.of(context)
            ..hideCurrentSnackBar()
            ..showSnackBar(SnackBar(content: Text(said)));
        }
      }

      return Stack(
        clipBehavior: Clip.none,
        children: [
          // Wider than the row, whose words stay on the line of the others.
          Positioned(
            left: -10,
            right: -10,
            top: 1,
            bottom: 1,
            child: AnimatedContainer(
              duration: Motion.of(context, Motion.quick),
              decoration: BoxDecoration(
                color: SpendWiseColors.fg.withValues(alpha: marked ? .07 : 0),
                borderRadius: SpendWiseRadius.control,
              ),
            ),
          ),
          if (!choosing.on)
            child!
          else
            MergeSemantics(
              child: Semantics(
                checked: said == null ? marked : null,
                hint: said,
                child: Pressable(
                  onTap: touched,
                  child: AnimatedOpacity(
                    duration: Motion.of(context, Motion.quick),
                    opacity: said == null ? 1 : .35,
                    child: AbsorbPointer(child: child),
                  ),
                ),
              ),
            ),
        ],
      );
    },
  );
}

/// The face at the head of a row, which turns into a tick when it is marked.
class Ticked extends StatelessWidget {
  const Ticked({
    super.key,
    required this.choosing,
    required this.id,
    required this.child,
  });

  final Choosing choosing;
  final String id;
  final Widget child;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: choosing,
    child: child,
    builder: (context, face) => TweenAnimationBuilder(
      tween: Tween<double>(end: choosing.has(id) ? 1 : 0),
      duration: Motion.of(context, Motion.quick),
      curve: Motion.curve,
      child: face,
      builder: (context, t, face) => t == 0
          ? face!
          : Stack(
              clipBehavior: Clip.none,
              children: [
                Opacity(opacity: 1 - t, child: face),
                Positioned.fill(
                  child: Opacity(
                    opacity: t,
                    child: Transform.scale(
                      scale: lerpDouble(.6, 1, t)!,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: SpendWiseColors.fg,
                        ),
                        child: Icon(
                          Icons.check_rounded,
                          size: 24,
                          color: SpendWiseColors.bg,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
    ),
  );
}

/// The foot of a screen, that the page dissolves under instead of being cut.
class FloatingFoot extends StatelessWidget {
  const FloatingFoot({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      gradient: LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          SpendWiseColors.bg.withValues(alpha: 0),
          SpendWiseColors.bg.withValues(alpha: .94),
        ],
        stops: const [0, .55],
      ),
    ),
    child: SafeArea(
      top: false,
      child: Padding(
        // Clear of the system's buttons rather than resting on them: they are
        // a solid row on a phone that does not use gestures.
        padding: const EdgeInsets.fromLTRB(14, 18, 14, 12),
        child: child,
      ),
    ),
  );
}

/// How many are marked, what to do with them, and the way out. It rises in
/// the place of [instead] while [on].
///
/// In a [FloatingFoot], as the `bottomNavigationBar` of a Scaffold whose body
/// goes on behind it.
class ChoosingBar extends StatelessWidget {
  const ChoosingBar({
    super.key,
    required this.on,
    required this.count,
    required this.all,
    required this.onAll,
    required this.onFile,
    required this.onLeave,
    this.instead,
  });

  final bool on;
  final int count;

  /// Whether everything shown is marked, so that [onAll] lets go of it.
  final bool all;
  final VoidCallback onAll;
  final VoidCallback onFile;
  final VoidCallback onLeave;

  /// What stands here the rest of the time. Null for nothing.
  final Widget? instead;

  static const _height = 58.0;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder(
    tween: Tween<double>(end: on ? 1 : 0),
    duration: Motion.of(context, Motion.base),
    curve: Motion.curve,
    child: instead,
    builder: (context, t, instead) => instead == null && t == 0
        ? const SizedBox(width: double.infinity)
        : Stack(
            children: [
              if (instead != null) _part(shown: !on, t: 1 - t, child: instead),
              if (t > 0) _part(shown: on, t: t, child: _bar(context)),
            ],
          ),
  );

  Widget _part({
    required bool shown,
    required double t,
    required Widget child,
  }) => IgnorePointer(
    ignoring: !shown,
    child: ExcludeSemantics(
      excluding: !shown,
      child: Opacity(
        opacity: t,
        child: Transform.translate(
          offset: Offset(0, 24 * (1 - t)),
          child: child,
        ),
      ),
    ),
  );

  Widget _bar(BuildContext context) => MediaQuery.withClampedTextScaling(
    // No larger than a bar this tall can hold, as the names in the other are.
    maxScaleFactor: 1.4,
    child: Material(
      color: SpendWiseColors.surfaceRaised,
      shape: StadiumBorder(side: BorderSide(color: SpendWiseColors.line)),
      child: SizedBox(
        height: _height,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 5),
          child: Row(
            children: [
              IconButton(
                onPressed: onLeave,
                tooltip: 'Stop choosing',
                constraints: const BoxConstraints.tightFor(
                  width: kMinInteractiveDimension,
                  height: kMinInteractiveDimension,
                ),
                icon: Icon(
                  Icons.close_rounded,
                  size: 21,
                  color: SpendWiseColors.dim,
                ),
              ),
              const SizedBox(width: 4),
              Expanded(
                flex: 3,
                child: Semantics(
                  liveRegion: true,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(
                      count == 0 ? 'None chosen' : '$count chosen',
                      style: SpendWiseType.rowStrong,
                    ),
                  ),
                ),
              ),
              Flexible(
                flex: 2,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: TextButton(
                    onPressed: () {
                      HapticFeedback.selectionClick();
                      onAll();
                    },
                    style: TextButton.styleFrom(
                      foregroundColor: SpendWiseColors.fg,
                      minimumSize: const Size.square(kMinInteractiveDimension),
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                    ),
                    child: Text(
                      all ? 'None' : 'All',
                      semanticsLabel: all ? 'Select none' : 'Select all',
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 4),
              FilledButton(
                onPressed: count == 0 ? null : onFile,
                style: FilledButton.styleFrom(
                  minimumSize: const Size(0, kMinInteractiveDimension),
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  shape: const StadiumBorder(),
                ),
                child: const Text('File under'),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
