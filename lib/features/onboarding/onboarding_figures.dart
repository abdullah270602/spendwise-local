import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../app/money_words.dart';
import '../../app/motion.dart';
import '../../app/theme.dart';
import '../../core/currency.dart';
import '../../widgets/currency_kit.dart';
import '../../widgets/glaze_kit.dart';
import '../../widgets/money_figure.dart';
import '../../widgets/shape_kit.dart' show Eyebrow;
import '../shell/spendwise_view_model.dart';
import '../transactions/entry_parts.dart' show Reveal;

/// Seven discs that stand for whatever the card in front of them is about,
/// and rearrange as the cards change.
///
/// [page] is the pager's own position, so they move with the finger rather
/// than after it: half a swipe is half a rearrangement, and swiping back
/// undoes it.
///
///  0. A month, the way Home will draw it.
///  1. Alerts on their way in, and one pile they all end in.
///  2. Three apps out of everything on the phone.
///  3. Two accounts of yours, and the money that only went between them.
///  4. One that leads, and two that keep to themselves.
///  5. Laid flat: the plate it all lands on.
class DiscStage extends StatelessWidget {
  const DiscStage({super.key, required this.page, required this.height});

  final double page;
  final double height;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: Motion.of(context, Motion.hero),
      builder: (context, unfold, _) => CustomPaint(
        size: Size(double.infinity, height),
        painter: _StagePainter(page: page, unfold: unfold),
      ),
    ),
  );
}

/// Where one disc stands. Places are shares of the stage and sizes are shares
/// of its height, so one arrangement serves every phone.
typedef _Stand = ({
  double x,
  double y,
  double r,
  double tilt,
  double turn,
  Color color,
});

class _StagePainter extends CustomPainter with GroundAware {
  _StagePainter({required this.page, required this.unfold});

  final double page;
  final double unfold;

  static const _count = 7;

  /// Each disc sets off a little after the one before it, so a change of card
  /// reads as seven things moving and not as one picture dissolving.
  static const _lag = .4;

  static Color _glaze(Color tone, double amount) =>
      Color.lerp(SpendWiseColors.bg, tone, amount)!;

  static _Stand _stand(int card, int i) {
    final keep = SpendWiseColors.keep;
    final mine = SpendWiseColors.mine;
    final clay = _glaze(SpendWiseColors.fg, .2);
    return switch (card) {
      0 => (
        x: .1 + .105 * i,
        y: .5,
        r: const [.48, .36, .31, .29, .27, .25, .24][i],
        tilt: .3,
        turn: 0,
        color: _glaze(keep, .35 + .65 * i / 6),
      ),
      1 when i < 3 => (
        x: .07 + .15 * i,
        y: .5,
        r: .13 + .03 * i,
        tilt: .3,
        turn: 0,
        color: clay,
      ),
      1 => (
        x: .62 + .055 * (i - 3),
        y: .5,
        r: .42,
        tilt: .3,
        turn: 0,
        color: _glaze(keep, .4 + .2 * (i - 3)),
      ),
      2 => (
        x: .08 + .135 * i,
        y: .5,
        r: i.isOdd ? .36 : .1,
        tilt: .3,
        turn: 0,
        color: i.isOdd ? SpendWiseColors.category(i ~/ 2) : clay,
      ),
      3 when i == 0 || i == 6 => (
        x: i == 0 ? .13 : .85,
        y: .5,
        r: .44,
        tilt: .36,
        turn: 0,
        color: mine,
      ),
      3 => (
        x: .29 + .1 * (i - 1),
        y: .5,
        r: .1,
        tilt: .3,
        turn: 0,
        color: _glaze(mine, .55),
      ),
      // Five of them stand as one, and part again into the plate.
      4 when i < 5 => (x: .37, y: .5, r: .42, tilt: .38, turn: 0, color: keep),
      4 => (
        x: i == 5 ? .57 : .71,
        y: .5,
        r: i == 5 ? .27 : .2,
        tilt: .38,
        turn: 0,
        color: clay,
      ),
      _ => (
        x: .5,
        y: .82 - .1 * i,
        r: .98 - .04 * i,
        tilt: .2,
        turn: -math.pi / 2,
        color: _glaze(keep, .35 + .65 * i / 6),
      ),
    };
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (size.height < 8) return;
    final at = page.clamp(0.0, 5.0);
    final from = at.floor();
    final to = math.min(from + 1, 5);
    for (var i = 0; i < _count; i++) {
      final late = _lag * i / (_count - 1);
      final t = Curves.easeInOutCubic.transform(
        (((at - from) - late) / (1 - _lag)).clamp(0.0, 1.0),
      );
      final up = Motion.curve.transform(
        ((unfold - late) / (1 - _lag)).clamp(0.0, 1.0),
      );
      final a = _stand(from, i), b = _stand(to, i);
      double mix(double x, double y) => x + (y - x) * t;
      canvas
        ..save()
        ..translate(size.width * mix(a.x, b.x), size.height * mix(a.y, b.y))
        ..rotate(mix(a.turn, b.turn));
      paintDisc(
        canvas,
        center: Offset.zero,
        radius: size.height * mix(a.r, b.r) * up,
        tilt: mix(a.tilt, b.tilt),
        thickness: 3.5,
        color: Color.lerp(a.color, b.color, t)!,
      );
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_StagePainter old) =>
      groundMoved(old) || old.unfold != unfold || old.page != page;
}

/// The apps being watched, as their own icons.
///
/// A list of names is a list of words; the icons are the thing the person
/// actually recognises on their home screen, and seeing exactly three of them
/// is the whole trust argument on this card.
class SourceGrid extends StatelessWidget {
  const SourceGrid({super.key, required this.sources});

  final List<SourceViewData> sources;

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 18,
    runSpacing: 14,
    children: [
      for (final source in sources.take(8))
        SizedBox(
          width: 64,
          child: Column(
            children: [
              Container(
                width: 48,
                height: 48,
                padding: const EdgeInsets.all(9),
                decoration: BoxDecoration(
                  color: SpendWiseColors.surfaceRaised,
                  borderRadius: SpendWiseRadius.control,
                ),
                child: _AppIcon(source: source),
              ),
              const SizedBox(height: 6),
              Text(
                source.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: SpendWiseType.metaTight,
              ),
            ],
          ),
        ),
    ],
  );
}

class _AppIcon extends StatelessWidget {
  const _AppIcon({required this.source});

  final SourceViewData source;

  @override
  Widget build(BuildContext context) => switch (source.iconPng) {
    final icon? => Image.memory(icon, filterQuality: FilterQuality.medium),
    null => Icon(Icons.apps_rounded, size: 18, color: SpendWiseColors.dim),
  };
}

/// How an alert finds its way to the right account.
class RoutingFigure extends StatelessWidget {
  const RoutingFigure({
    super.key,
    required this.suffix,
    required this.currency,
  });

  /// What the person has typed so far, so the figure is about their account.
  final String suffix;
  final String currency;

  @override
  Widget build(BuildContext context) {
    final digits = suffix.isEmpty ? '4821' : suffix;
    return Panel(
      child: SizedBox(
        width: double.infinity,
        child: Text.rich(
          TextSpan(
            style: SpendWiseType.body,
            children: [
              TextSpan(text: '$currency 2,450.00 debited from A/C '),
              TextSpan(
                text: '****$digits',
                style: TextStyle(
                  color: SpendWiseColors.mine,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Choosing which app speaks for an account.
///
/// This is the half of setup that decides whether an alert ever finds its
/// way home, so it belongs in first run rather than three screens deep in
/// Settings. Apps that carry more than one institution are shown but cannot
/// be attached: the router deliberately ignores such a binding, and a
/// control that quietly does nothing is worse than one that says why.
class SourceChips extends StatelessWidget {
  const SourceChips({
    super.key,
    required this.sources,
    required this.selected,
    required this.isShared,
    required this.onToggle,
  });

  final List<SourceViewData> sources;
  final Set<String> selected;
  final bool Function(String packageName) isShared;
  final void Function(String packageName) onToggle;

  @override
  Widget build(BuildContext context) {
    if (sources.isEmpty) {
      return Text(
        'No apps chosen yet. Go back to pick some.',
        style: SpendWiseType.body,
      );
    }
    final anyShared = sources.any((item) => isShared(item.packageName));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final source in sources)
              _Chip(
                source: source,
                on: selected.contains(source.packageName),
                shared: isShared(source.packageName),
                onTap: () => onToggle(source.packageName),
              ),
          ],
        ),
        if (anyShared) ...[
          const SizedBox(height: 10),
          Text(
            'Greyed apps carry every bank. Their alerts route themselves.',
            style: SpendWiseType.meta,
          ),
        ],
      ],
    );
  }
}

class _Chip extends StatelessWidget {
  const _Chip({
    required this.source,
    required this.on,
    required this.shared,
    required this.onTap,
  });

  final SourceViewData source;
  final bool on;
  final bool shared;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ink = on ? SpendWiseColors.bg : SpendWiseColors.fg;
    return Semantics(
      selected: on,
      child: Opacity(
        opacity: shared ? .45 : 1,
        child: Pressable(
          onTap: shared ? null : onTap,
          borderRadius: BorderRadius.circular(24),
          child: AnimatedContainer(
            duration: Motion.of(context, Motion.quick),
            constraints: const BoxConstraints(minHeight: 44),
            padding: const EdgeInsets.fromLTRB(12, 6, 16, 6),
            decoration: ShapeDecoration(
              color: on ? SpendWiseColors.fg : SpendWiseColors.surfaceRaised,
              shape: const StadiumBorder(),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox.square(dimension: 20, child: _AppIcon(source: source)),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    source.label,
                    style: SpendWiseType.eyebrow.copyWith(color: ink),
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

/// What the two answers about currency do, on figures nobody has: the one that
/// leads, and the others under it or not at all.
class HomeCurrencyFigure extends StatelessWidget {
  const HomeCurrencyFigure({super.key, required this.home, required this.all});

  final String home;
  final bool all;

  static const _held = {
    'PKR': MoneyViewData(13420000),
    'USD': MoneyViewData(274000, currency: 'USD'),
    'SAR': MoneyViewData(47000, currency: 'SAR'),
  };

  @override
  Widget build(BuildContext context) {
    final rest = [
      for (final code in ledgerCurrencies)
        if (code != home) _held[code]!,
    ];
    return Semantics(
      container: true,
      label: [
        'Example',
        'Available to spend',
        for (final money in [_held[home]!, if (all) ...rest])
          spoken(formatMoney(money)),
      ].join(', '),
      child: ExcludeSemantics(
        child: Panel(
          padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 18),
          child: SizedBox(
            width: double.infinity,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Eyebrow('Available to spend'),
                const SizedBox(height: 4),
                Turning(
                  turn: home,
                  child: MoneyFigure(_held[home]!, style: SpendWiseType.figure),
                ),
                Reveal(
                  child: all
                      ? Padding(
                          padding: const EdgeInsets.only(top: 8),
                          child: Turning(
                            turn: home,
                            child: Wrap(
                              spacing: 22,
                              runSpacing: 4,
                              children: [
                                for (final money in rest)
                                  MoneyFigure(
                                    money,
                                    style: SpendWiseType.amount,
                                  ),
                              ],
                            ),
                          ),
                        )
                      : null,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
