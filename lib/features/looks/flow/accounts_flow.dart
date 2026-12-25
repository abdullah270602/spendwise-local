import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../../../app/ground.dart';
import '../../../app/motion.dart';
import '../../../app/theme.dart';
import '../../../widgets/shape_kit.dart';
import '../../accounts/account_mark.dart';
import '../../accounts/account_sheets.dart';
import '../../accounts/accounts_shared.dart';
import '../../shell/spendwise_view_model.dart';
import 'flow_tiles.dart';

/// Every account is a glazed tile as large as its balance, set close into one
/// block; savings are a block of their own. What is owed is a tile missing.
class AccountsFlow extends StatelessWidget {
  const AccountsFlow({super.key, required this.viewModel});

  final SpendWiseViewModel viewModel;

  @override
  Widget build(BuildContext context) {
    final figures = AccountsFigures(viewModel);
    return SafeArea(
      bottom: false,
      child: ListView(
        padding: EdgeInsets.only(bottom: SpendWiseTheme.footer(context)),
        children: [
          if (figures.isEmpty)
            NoAccounts(viewModel: viewModel)
          else
            ..._blocks(context, figures),
          if (figures.removed case final account?)
            RemovedAccount(viewModel: viewModel, account: account),
        ],
      ),
    );
  }

  List<Widget> _blocks(BuildContext context, AccountsFigures figures) {
    final AccountsFigures(:accounts, :held) = figures;
    List<AccountViewData> sized(List<AccountViewData> group) => [...group]
      ..sort(
        (a, b) =>
            b.balance.minorUnits.abs().compareTo(a.balance.minorUnits.abs()),
      );
    final everyday = sized(figures.everyday), savings = sized(figures.savings);
    const side = EdgeInsets.symmetric(horizontal: SpendWiseTheme.gutter);
    final text = (MediaQuery.textScalerOf(context).scale(16) / 16).clamp(
      1.0,
      2.0,
    );
    final page = MediaQuery.sizeOf(context);
    final usable = page.height - MediaQuery.viewPaddingOf(context).vertical;
    final width = page.width - 2 * SpendWiseTheme.gutter;
    // One or two accounts do not need a whole page to be compared on.
    final tall =
        (usable * .56).clamp(320.0, 460.0) *
        math.min(1, .4 + accounts.length * .15) *
        math.sqrt(text);
    final all = accounts.fold(0, (sum, a) => sum + a.balance.minorUnits.abs());
    // One scale for both blocks: a tile twice as large holds twice as much,
    // whichever of them it is in.
    _Block block(List<AccountViewData> group) {
      final laid = layTiles(
        [for (final account in group) account.balance.minorUnits],
        width: width,
        scale: width * tall / math.max(1, all),
        text: text,
      );
      return _Block(
        viewModel: viewModel,
        accounts: group,
        places: laid.tiles,
        height: laid.height,
        standing: tileTall(text),
      );
    }

    return [
      AccountsHeader(viewModel: viewModel),
      Padding(
        padding: side.copyWith(top: 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Eyebrow(everyday.isEmpty ? 'Savings' : 'Available to spend'),
            const SizedBox(height: 4),
            BalanceFigure(everyday.isEmpty ? figures.saved : figures.available),
            if (held > 0) ...[
              const SizedBox(height: 4),
              Text(
                'Without ${formatMinor(held)} held for someone else',
                style: SpendWiseType.meta,
              ),
            ],
          ],
        ),
      ),
      if (everyday.isNotEmpty)
        Padding(padding: side.copyWith(top: 18), child: block(everyday)),
      if (savings.isNotEmpty) ...[
        if (everyday.isNotEmpty)
          Padding(
            padding: side.copyWith(top: 30),
            child: Eyebrow(
              'Savings',
              trailing: Text(
                formatBalance(figures.saved),
                style: SpendWiseType.eyebrow,
              ),
            ),
          ),
        Padding(
          padding: side.copyWith(top: everyday.isEmpty ? 18 : 10),
          child: block(savings),
        ),
      ],
      Padding(
        padding: side.copyWith(top: 16),
        child: AccountsNotes(viewModel: viewModel),
      ),
    ];
  }
}

/// One block of tiles, which drop into place when it is first seen and slide
/// to new places when a balance moves.
class _Block extends StatefulWidget {
  const _Block({
    required this.viewModel,
    required this.accounts,
    required this.places,
    required this.height,
    required this.standing,
  });

  final SpendWiseViewModel viewModel;
  final List<AccountViewData> accounts;
  final List<Rect> places;
  final double height;

  /// How tall a tile must be for its mark to stand over its name.
  final double standing;

  @override
  State<_Block> createState() => _BlockState();
}

class _BlockState extends State<_Block> with TickerProviderStateMixin {
  late final _drop = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 850),
  );
  late final _slide = AnimationController(
    vsync: this,
    duration: Motion.slow,
    value: 1,
  );
  late Map<String, Rect> _to = _rects();
  late Map<String, Rect> _from = _to;

  Map<String, Rect> _rects() => {
    for (final (i, account) in widget.accounts.indexed)
      account.id: widget.places[i],
  };

  Rect _at(String id) => Rect.lerp(
    _from[id] ?? _to[id],
    _to[id],
    Motion.curve.transform(_slide.value),
  )!;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_drop.isAnimating || _drop.value == 1) return;
    Motion.reduced(context) ? _drop.value = 1 : _drop.forward();
  }

  @override
  void didUpdateWidget(_Block oldWidget) {
    super.didUpdateWidget(oldWidget);
    final next = _rects();
    if (next.length == _to.length &&
        next.entries.every((e) => _to[e.key] == e.value)) {
      return;
    }
    _from = {for (final id in _to.keys) id: _at(id)};
    _to = next;
    Motion.reduced(context) ? _slide.value = 1 : _slide.forward(from: 0);
  }

  @override
  void dispose() {
    _drop.dispose();
    _slide.dispose();
    super.dispose();
  }

  /// How far above its bed a tile is, 1 to 0: it falls, meets the bed, and
  /// gives back a very little.
  double _lift(int i) {
    final last = math.max(1, widget.accounts.length - 1);
    final t = ((_drop.value - .34 * i / last) / .66).clamp(0.0, 1.0);
    const lands = .62;
    if (t < lands) return 1 - (t / lands) * (t / lands);
    return .07 * math.sin((t - lands) / (1 - lands) * math.pi);
  }

  @override
  Widget build(BuildContext context) {
    final tiles = [
      for (final (i, account) in widget.accounts.indexed)
        _Tile(
          viewModel: widget.viewModel,
          account: account,
          large: widget.places[i].height >= widget.standing,
          roomy: widget.places[i].height >= widget.standing * .72,
        ),
    ];
    return SizedBox(
      height: widget.height,
      child: AnimatedBuilder(
        animation: Listenable.merge([_drop, _slide]),
        builder: (context, _) => Stack(
          clipBehavior: Clip.none,
          children: [
            for (final (i, account) in widget.accounts.indexed)
              Positioned.fromRect(
                key: ValueKey(account.id),
                rect: _at(account.id),
                child: _dropped(_lift(i), tiles[i]),
              ),
          ],
        ),
      ),
    );
  }

  Widget _dropped(double lift, Widget tile) => Transform.translate(
    offset: Offset(0, -14 * lift),
    child: Transform.scale(
      scale: 1 + .02 * lift,
      child: Opacity(opacity: (1.6 - 1.6 * lift).clamp(0, 1), child: tile),
    ),
  );
}

class _Tile extends StatefulWidget {
  const _Tile({
    required this.viewModel,
    required this.account,
    required this.large,
    required this.roomy,
  });

  final SpendWiseViewModel viewModel;
  final AccountViewData account;

  /// Tall enough for the mark to stand over the name.
  final bool large;

  /// Room for a long name to take a second line.
  final bool roomy;

  @override
  State<_Tile> createState() => _TileState();
}

class _TileState extends State<_Tile> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    final _Tile(:viewModel, :account, :large, :roomy) = widget;
    final minor = account.balance.minorUnits;
    final solid = minor > 0;
    final tone = account.isIncluded
        ? SpendWiseColors.keep
        : SpendWiseColors.mine;
    final under = _TilePainter.body(tone);
    final ink =
        solid &&
            contrastRatio(SpendWiseColors.bg, under) >
                contrastRatio(SpendWiseColors.fg, under)
        ? SpendWiseColors.bg
        : SpendWiseColors.fg;
    final alike = viewModel.accounts
        .where((item) => item.name == account.name)
        .length;
    final mark = AccountMark(
      viewModel: viewModel,
      account: account,
      size: MediaQuery.textScalerOf(context).scale(28).clamp(28, 40),
    );
    final words = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          alike > 1 && account.suffix.isNotEmpty
              ? '${account.name} ··${account.suffix}'
              : account.name,
          maxLines: large || roomy ? 2 : 1,
          overflow: TextOverflow.ellipsis,
          style: SpendWiseType.eyebrow.copyWith(
            height: 1.25,
            color: ink.withValues(alpha: solid ? .8 : .7),
          ),
        ),
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            formatBalance(minor),
            style: SpendWiseType.amount.copyWith(
              fontSize: large ? 22 : 17,
              color: minor < 0 ? SpendWiseColors.spend : ink,
            ),
          ),
        ),
      ],
    );
    return MergeSemantics(
      child: Semantics(
        button: true,
        child: InkWell(
          onTap: () => openAccount(context, viewModel, account),
          onHighlightChanged: (down) => setState(() => _down = down),
          borderRadius: _TilePainter.round,
          child: TweenAnimationBuilder<double>(
            tween: Tween(end: _down ? 1 : 0),
            duration: Motion.of(context, Motion.quick),
            curve: Curves.easeOut,
            builder: (context, press, child) => RepaintBoundary(
              child: CustomPaint(
                painter: _TilePainter(
                  tone: minor < 0 ? SpendWiseColors.spend : tone,
                  solid: solid,
                  press: press,
                ),
                child: Transform.translate(
                  offset: Offset(0, solid ? 3 * press : 0),
                  child: child,
                ),
              ),
            ),
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                12,
                large ? 13 : 6,
                12,
                (large ? 10 : 6) + (solid ? _TilePainter.thick : 0),
              ),
              child: large
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [mark, words],
                    )
                  : Row(
                      children: [
                        mark,
                        const SizedBox(width: 10),
                        Expanded(child: words),
                      ],
                    ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A tile of glaze standing on its bed, or the bed where there is none.
class _TilePainter extends CustomPainter with GroundAware {
  _TilePainter({required this.tone, required this.solid, required this.press});

  final Color tone;
  final bool solid;
  final double press;

  /// Stained porcelain on paper; on graphite, glaze all through.
  static Color body(Color tone) => SpendWiseColors.ground.isLight
      ? Color.lerp(Colors.white, tone, .3)!
      : tone;

  static const thick = 5.0;
  static const round = BorderRadius.all(Radius.circular(12));

  @override
  void paint(Canvas canvas, Size size) {
    final light = SpendWiseColors.ground.isLight;
    final whole = round.toRRect(Offset.zero & size);
    if (!solid) return _hollow(canvas, whole, light);

    final body = _TilePainter.body(tone);
    final sunk = 3 * press;
    final face = round.toRRect(
      Rect.fromLTRB(0, sunk, size.width, size.height - thick + sunk),
    );
    canvas
      ..drawRRect(
        whole.shift(Offset(1.5 - press, 5 - 3 * press)).deflate(1),
        Paint()
          ..color = Colors.black.withValues(alpha: light ? .22 : .6)
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, 6 - 3 * press),
      )
      ..drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTRB(0, sunk, size.width, size.height),
          round.topLeft,
        ),
        Paint()
          ..color = light
              ? Color.lerp(Colors.white, tone, .62)!
              : Color.lerp(tone, Colors.black, .42)!,
      )
      ..drawRRect(
        face,
        Paint()
          ..shader = ui.Gradient.linear(
            face.outerRect.topLeft,
            face.outerRect.bottomRight,
            [
              Color.lerp(body, Colors.white, light ? .45 : .16)!,
              body,
              Color.lerp(body, light ? tone : Colors.black, .1 + .06 * press)!,
            ],
            const [0, .5, 1],
          ),
      );
    // The edge rolls over: lit where it faces the window, shaded where not.
    canvas
      ..save()
      ..clipRRect(face)
      ..drawRRect(
        face.deflate(.6),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 1.2)
          ..shader = ui.Gradient.linear(
            face.outerRect.topCenter,
            face.outerRect.bottomCenter,
            [
              Colors.white.withValues(alpha: (light ? .95 : .7) * (1 - press)),
              Colors.white.withValues(alpha: .06),
              Colors.black.withValues(alpha: light ? .07 : .16),
            ],
            const [0, .35, 1],
          ),
      )
      ..restore();
  }

  void _hollow(Canvas canvas, RRect whole, bool light) {
    canvas
      ..drawRRect(
        whole,
        Paint()
          ..color = Color.lerp(
            Color.lerp(
              SpendWiseColors.bg,
              light ? SpendWiseColors.edge : Colors.black,
              light ? .38 : .45,
            ),
            tone,
            .07 + .07 * press,
          )!,
      )
      ..save()
      ..clipRRect(whole)
      ..drawRRect(
        whole.shift(const Offset(1, 2)).inflate(1.5),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 5
          ..color = Colors.black.withValues(alpha: light ? .2 : .75)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3),
      )
      ..restore()
      ..drawRRect(
        whole.deflate(.5),
        Paint()
          ..style = PaintingStyle.stroke
          ..shader = ui.Gradient.linear(
            whole.outerRect.topCenter,
            whole.outerRect.bottomCenter,
            [
              Colors.white.withValues(alpha: 0),
              Colors.white.withValues(alpha: light ? .9 : .2),
            ],
          ),
      );
  }

  @override
  bool shouldRepaint(_TilePainter old) =>
      groundMoved(old) ||
      old.tone != tone ||
      old.solid != solid ||
      old.press != press;
}
