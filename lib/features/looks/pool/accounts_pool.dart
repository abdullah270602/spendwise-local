import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../../../app/motion.dart';
import '../../../app/theme.dart';
import '../../../widgets/glaze_kit.dart';
import '../../../widgets/shape_kit.dart';
import '../../accounts/account_mark.dart';
import '../../accounts/account_plates.dart';
import '../../accounts/account_screen.dart';
import '../../accounts/account_sheets.dart';
import '../../accounts/accounts_shared.dart';
import '../../shell/spendwise_view_model.dart';
import 'pool_basin.dart';

/// Every account is a well cut into one slab, filled to its balance. All the
/// wells are equally deep, so levels compare straight across; savings have a
/// slab of their own.
class AccountsPool extends StatefulWidget {
  const AccountsPool({super.key, required this.viewModel});

  final SpendWiseViewModel viewModel;

  @override
  State<AccountsPool> createState() => _AccountsPoolState();
}

/// One account's glaze.
class _Well {
  final level = Level(0);
  final slosh = Slosh();
  ui.FragmentShader? shader;
}

class _AccountsPoolState extends State<AccountsPool>
    with SingleTickerProviderStateMixin {
  late final _clock = PoolClock(this, _step);
  final _wells = <String, _Well>{};
  bool _started = false;
  double _scrolled = 0;

  SpendWiseViewModel get viewModel => widget.viewModel;

  @override
  void initState() {
    super.initState();
    PoolShader.load();
    PoolShader.ready.addListener(_begin);
    PoolShader.failed.addListener(_begin);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _begin();
  }

  /// Fills the wells, once there is something to see it with.
  void _begin() {
    if (_started || !mounted) return;
    final plain = Motion.reduced(context) || PoolShader.failed.value;
    if (!plain && PoolShader.ready.value == null) return;
    _started = true;
    if (!plain) return _clock.wake();
    for (final well in _wells.values) {
      well.level.settle();
    }
    _clock.redraw();
  }

  bool _step(double dt) {
    var moving = false;
    for (final well in _wells.values) {
      final before = well.level.speed;
      well.level.step(dt, 5.5);
      well.slosh
        ..push(
          ring: (well.level.speed - before) * .22,
          across: (well.level.speed - before) * .12,
        )
        ..step(dt);
      if (well.level.still && well.slosh.calm) {
        well.level.settle();
        well.slosh.still();
      } else {
        moving = true;
      }
    }
    return moving;
  }

  /// The slab moves under the glaze as the page is scrolled.
  bool _scroll(ScrollNotification note) {
    if (note.depth != 0 || Motion.reduced(context)) return false;
    final now = switch (note) {
      ScrollUpdateNotification(:final scrollDelta?) => scrollDelta,
      ScrollEndNotification() => 0.0,
      _ => _scrolled,
    };
    final change = (now - _scrolled).clamp(-24.0, 24.0);
    _scrolled = now;
    if (change == 0) return false;
    for (final well in _wells.values) {
      well.slosh.push(along: change * .022);
    }
    _clock.wake();
    return false;
  }

  void _touch(_Well well, Offset at) {
    if (Motion.reduced(context)) return;
    well.slosh.drop(at.dx, at.dy, .03);
    _clock.wake();
  }

  @override
  void dispose() {
    PoolShader.ready.removeListener(_begin);
    PoolShader.failed.removeListener(_begin);
    _clock.dispose();
    for (final well in _wells.values) {
      well.shader?.dispose();
    }
    super.dispose();
  }

  void _pour(List<AccountViewData> accounts) {
    final most = accounts.fold<int>(
      1,
      (most, account) => math.max(most, account.balance.minorUnits.abs()),
    );
    _wells.removeWhere((id, _) => accounts.every((item) => item.id != id));
    var moved = false;
    for (final account in accounts) {
      final minor = account.balance.minorUnits;
      final fresh = !_wells.containsKey(account.id);
      final level = _wells.putIfAbsent(account.id, _Well.new).level;
      // Next to nothing is still a film of glaze; only nothing is dry.
      final share = minor == 0
          ? 0.0
          : math.max(.035, minor.abs() / most) * minor.sign;
      if (level.target == share && !fresh) continue;
      level.target = share;
      final plain = Motion.reduced(context) || PoolShader.failed.value;
      plain ? level.settle() : moved = _started;
    }
    if (moved) _clock.wake();
  }

  @override
  Widget build(BuildContext context) {
    final figures = AccountsFigures(viewModel);
    if (!figures.isEmpty) _pour(figures.accounts);
    return SafeArea(
      bottom: false,
      child: NotificationListener<ScrollNotification>(
        onNotification: _scroll,
        child: ListView(
          padding: EdgeInsets.only(bottom: SpendWiseTheme.footer(context)),
          children: [
            if (figures.isEmpty)
              NoAccounts(viewModel: viewModel)
            else
              ..._slabs(context, figures),
            if (figures.removed case final account?)
              RemovedAccount(viewModel: viewModel, account: account),
          ],
        ),
      ),
    );
  }

  List<Widget> _slabs(BuildContext context, AccountsFigures figures) {
    final AccountsFigures(:everyday, :savings, :held) = figures;
    const side = EdgeInsets.symmetric(horizontal: SpendWiseTheme.gutter);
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
        Padding(
          padding: side.copyWith(top: 20),
          child: _slab(context, everyday),
        ),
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
          padding: side.copyWith(top: everyday.isEmpty ? 20 : 12),
          child: _slab(context, savings),
        ),
      ],
      Padding(
        padding: side.copyWith(top: 12),
        child: AccountsNotes(viewModel: viewModel),
      ),
    ];
  }

  /// Two wells to a row; one left over is the largest, and takes the width.
  Widget _slab(BuildContext context, List<AccountViewData> accounts) {
    final narrow = MediaQuery.textScalerOf(context).scale(16) > 22;
    final rows = <List<AccountViewData>>[];
    for (final account in accounts) {
      final alone =
          narrow ||
          rows.isEmpty ||
          rows.last.length == 2 ||
          (rows.length == 1 && accounts.length.isOdd);
      alone ? rows.add([account]) : rows.last.add(account);
    }
    return CustomPaint(
      painter: _SlabPainter(),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 14 + _SlabPainter.edge),
        child: Column(
          children: [
            for (final (i, row) in rows.indexed) ...[
              if (i > 0) const SizedBox(height: 16),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final (j, account) in row.indexed) ...[
                    if (j > 0) const SizedBox(width: 12),
                    Expanded(child: _cell(account)),
                  ],
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _cell(AccountViewData account) {
    final well = _wells[account.id]!;
    final alike = viewModel.accounts
        .where((item) => item.name == account.name)
        .length;
    return Builder(
      key: ValueKey(account.id),
      builder: (cell) => Listener(
        onPointerDown: (event) {
          final width = (cell.findRenderObject()! as RenderBox).size.width;
          final at = _WellPainter.form(Size(width, _WellPainter.tall));
          final from = (event.localPosition - at.centre) / at.scale;
          _touch(
            well,
            Offset(
              from.dx.clamp(-at.halfWidth, at.halfWidth),
              (from.dy / math.sin(at.elevation)).clamp(
                -at.halfLength,
                at.halfLength,
              ),
            ),
          );
        },
        child: MergeSemantics(
          child: Semantics(
            button: true,
            child: Pressable(
              onTap: () => openAccount(cell, viewModel, account),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  RepaintBoundary(
                    child: CustomPaint(
                      size: const Size.fromHeight(_WellPainter.tall),
                      painter: _WellPainter(
                        well: well,
                        tone: accountTone(account),
                        clock: _clock,
                        ratio: MediaQuery.devicePixelRatioOf(context),
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const SizedBox(width: 4),
                      AccountMark(
                        viewModel: viewModel,
                        account: account,
                        size: MediaQuery.textScalerOf(cell)
                            .scale(26)
                            .clamp(26, 44),
                      ),
                      const SizedBox(width: 7),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              account.name,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: SpendWiseType.eyebrow,
                            ),
                            FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                formatBalance(account.balance.minorUnits),
                                style: SpendWiseType.amount.copyWith(
                                  fontSize: 18,
                                  color: account.balance.minorUnits < 0
                                      ? SpendWiseColors.spend
                                      : SpendWiseColors.fg,
                                ),
                              ),
                            ),
                            if (alike > 1)
                              Text(
                                accountDetail(account),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: SpendWiseType.meta,
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The slab the wells are cut from: a flat top, the thickness of its front
/// edge, and the shadow it stands in.
class _SlabPainter extends CustomPainter with GroundAware {
  static const edge = 9.0;

  @override
  void paint(Canvas canvas, Size size) {
    final light = SpendWiseColors.ground.isLight;
    final clay = poolClay;
    const round = Radius.circular(22);
    final whole = RRect.fromRectAndRadius(Offset.zero & size, round);
    final face = RRect.fromRectAndRadius(
      Rect.fromLTWH(0, 0, size.width, size.height - edge),
      round,
    );
    canvas
      ..drawRRect(
        whole.deflate(6).shift(const Offset(3, 12)),
        Paint()
          ..color = Colors.black.withValues(alpha: light ? .16 : .5)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 11),
      )
      ..drawRRect(
        whole,
        Paint()..color = Color.lerp(clay, Colors.black, light ? .2 : .42)!,
      )
      ..drawRRect(face, Paint()..color = clay)
      ..drawRRect(
        face.deflate(.5),
        Paint()
          ..style = PaintingStyle.stroke
          ..shader = ui.Gradient.linear(
            face.outerRect.bottomCenter,
            face.outerRect.topCenter,
            [
              Colors.white.withValues(alpha: light ? .9 : .13),
              Colors.white.withValues(alpha: light ? .5 : .04),
            ],
          ),
      );
  }

  @override
  bool shouldRepaint(_SlabPainter old) => groundMoved(old);
}

class _WellPainter extends CustomPainter with GroundAware {
  _WellPainter({
    required this.well,
    required this.tone,
    required this.clock,
    required this.ratio,
  }) : super(repaint: Listenable.merge([clock, PoolShader.ready]));

  final _Well well;
  final Color tone;
  final PoolClock clock;
  final double ratio;

  static const tall = 98.0;
  static const _margin = 5.0;

  /// Every well has the same depth and front-to-back length on every screen;
  /// only its width gives.
  static BasinForm form(Size size) {
    const elevation = .68, scale = 70.0;
    return BasinForm(
      centre: Offset(size.width / 2, tall / 2),
      scale: scale,
      halfWidth: (size.width / 2 - _margin) / scale,
      halfLength: (tall / 2 - _margin) / scale / math.sin(elevation),
      corner: .36,
      depth: .86,
      elevation: elevation,
    );
  }

  @override
  void paint(Canvas canvas, Size size) => paintBasin(
    canvas,
    Offset.zero & size,
    shader: well.shader ??= PoolShader.ready.value?.fragmentShader(),
    form: form(size),
    amount: well.level.value,
    tone: tone,
    clay: poolClay,
    tide: bareWall,
    slosh: well.slosh,
    pixel: 1 / ratio,
  );

  @override
  bool shouldRepaint(_WellPainter old) =>
      groundMoved(old) ||
      old.well != well ||
      old.tone != tone ||
      old.ratio != ratio;
}
