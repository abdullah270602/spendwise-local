import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';

import '../../../app/motion.dart';
import '../../../app/theme.dart';
import '../../../widgets/shape_kit.dart';
import '../../accounts/account_mark.dart';
import '../../accounts/account_plates.dart';
import '../../accounts/account_screen.dart';
import '../../accounts/account_sheets.dart';
import '../../accounts/accounts_shared.dart';
import '../../shell/spendwise_view_model.dart';
import 'drum.dart';

/// Every account a ceramic tile on one heavy drum, dipped in glaze as far as
/// its balance reaches against the largest. The list is the page; turning it
/// is only scrolling.
class AccountsOrbit extends StatefulWidget {
  const AccountsOrbit({super.key, required this.viewModel});

  final SpendWiseViewModel viewModel;

  @override
  State<AccountsOrbit> createState() => _AccountsOrbitState();
}

class _AccountsOrbitState extends State<AccountsOrbit>
    with SingleTickerProviderStateMixin {
  /// How far the drum still has to turn before it is home.
  late final _roll = AnimationController.unbounded(vsync: this);
  static const _start = 1.15;
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    if (Motion.reduced(context)) return;
    _roll.value = _start;
    _roll.animateWith(
      SpringSimulation(
        const SpringDescription(mass: 1, stiffness: 42, damping: 9.6),
        _start,
        0,
        0,
        tolerance: const Tolerance(distance: .0004, velocity: .004),
        snapToEnd: true,
      ),
    );
  }

  @override
  void dispose() {
    _roll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final viewModel = widget.viewModel;
    final figures = AccountsFigures(viewModel);
    const side = EdgeInsets.symmetric(horizontal: SpendWiseTheme.gutter);
    return SafeArea(
      bottom: false,
      child: ListView(
        // The drum always turns under a thumb, even with nothing to reach.
        physics: const BouncingScrollPhysics(
          parent: AlwaysScrollableScrollPhysics(),
        ),
        padding: EdgeInsets.only(bottom: SpendWiseTheme.footer(context)),
        children: [
          if (figures.isEmpty)
            NoAccounts(viewModel: viewModel)
          else ...[
            AccountsHeader(viewModel: viewModel),
            Padding(
              padding: side.copyWith(top: 20, bottom: 18),
              child: _answer(figures),
            ),
            Padding(
              padding: side,
              child: Builder(builder: (context) => _drum(context, figures)),
            ),
            Padding(
              padding: side,
              child: AccountsNotes(viewModel: viewModel),
            ),
          ],
          if (figures.removed case final account?)
            RemovedAccount(viewModel: viewModel, account: account),
        ],
      ),
    );
  }

  Widget _answer(AccountsFigures figures) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Eyebrow(figures.everyday.isEmpty ? 'Savings' : 'Available to spend'),
      const SizedBox(height: 4),
      BalanceFigure(
        figures.everyday.isEmpty ? figures.saved : figures.available,
      ),
      if (figures.held > 0) ...[
        const SizedBox(height: 4),
        Text(
          'Without ${formatMinor(figures.held)} held for someone else',
          style: SpendWiseType.meta,
        ),
      ],
    ],
  );

  Widget _drum(BuildContext context, AccountsFigures figures) {
    final AccountsFigures(:accounts, :everyday, :savings) = figures;
    final scroll = Scrollable.of(context).position;
    final largest = accounts.fold<int>(
      1,
      (best, account) => math.max(best, account.balance.minorUnits.abs()),
    );
    Widget tile(AccountViewData account) => _Tile(
      key: ValueKey(account.id),
      viewModel: widget.viewModel,
      account: account,
      share: account.balance.minorUnits.abs() / largest,
      tight: accounts.length > 6,
      scroll: scroll,
      roll: _roll,
    );
    // Nothing that has a size of its own may come between this column and a
    // tile: a tile is seen, and touched, beside where it was laid out.
    return Column(
      spacing: 12,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final account in everyday) tile(account),
        if (everyday.isNotEmpty && savings.isNotEmpty)
          OnDrum(
            scroll: scroll,
            roll: _roll,
            child: Padding(
              padding: const EdgeInsets.only(top: 16),
              child: Eyebrow(
                'Savings',
                trailing: Text(
                  formatBalance(figures.saved),
                  style: SpendWiseType.eyebrow,
                ),
              ),
            ),
          ),
        for (final account in savings) tile(account),
      ],
    );
  }
}

class _Tile extends StatefulWidget {
  const _Tile({
    super.key,
    required this.viewModel,
    required this.account,
    required this.share,
    required this.tight,
    required this.scroll,
    required this.roll,
  });

  final SpendWiseViewModel viewModel;
  final AccountViewData account;

  /// Against the largest account, 0..1.
  final double share;

  /// Many accounts: a little less air in each.
  final bool tight;
  final ScrollPosition scroll;
  final Animation<double> roll;

  @override
  State<_Tile> createState() => _TileState();
}

class _TileState extends State<_Tile> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    final account = widget.account;
    final tone = accountTone(account);
    final still = Motion.of(context, Motion.slow);
    return TweenAnimationBuilder<double>(
      tween: Tween(end: widget.share),
      duration: still,
      curve: Motion.curve,
      builder: (context, dip, _) => TweenAnimationBuilder<double>(
        tween: Tween(end: _down ? 1 : 0),
        duration: Motion.of(context, _down ? Motion.quick : Motion.base),
        curve: Curves.easeOut,
        builder: (context, press, _) => OnDrum(
          scroll: widget.scroll,
          roll: widget.roll,
          tile: DrumTile(glaze: tone, dip: dip, press: press),
          child: Builder(builder: (context) => _face(context, dip)),
        ),
      ),
    );
  }

  Widget _face(BuildContext context, double dip) {
    final account = widget.account;
    void open() => openAccount(context, widget.viewModel, account);
    return Semantics(
      button: true,
      label:
          '${account.name}, ${accountDetail(account)}, '
          '${formatBalance(account.balance.minorUnits)}',
      onTap: open,
      excludeSemantics: true,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: open,
          onHighlightChanged: (down) => setState(() => _down = down),
          highlightColor: Colors.transparent,
          borderRadius: const BorderRadius.all(DrumTile.radius),
          // Written once in each ink and cut where the glaze stops, so a
          // figure stays legible across the line.
          child: Stack(
            children: [
              ClipRect(
                clipper: _Side(dip, glazed: false),
                child: _words(context, SpendWiseColors.fg, SpendWiseColors.dim),
              ),
              ClipRect(
                clipper: _Side(dip, glazed: true),
                child: _words(context, SpendWiseColors.bg, SpendWiseColors.bg),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _words(BuildContext context, Color ink, Color quiet) {
    final account = widget.account;
    final detail = accountDetail(account);
    final large = MediaQuery.textScalerOf(context).scale(10) > 14;
    final figure = FittedBox(
      fit: BoxFit.scaleDown,
      child: Text(
        formatBalance(account.balance.minorUnits),
        style: SpendWiseType.amount.copyWith(color: ink),
      ),
    );
    return Padding(
      padding: EdgeInsets.symmetric(
        horizontal: 16,
        vertical: widget.tight ? 10 : 16,
      ),
      child: Row(
        children: [
          AccountMark(
            viewModel: widget.viewModel,
            account: account,
            size: widget.tight ? 38 : 44,
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  account.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: SpendWiseType.rowStrong.copyWith(color: ink),
                ),
                if (large)
                  figure
                else if (detail != account.name)
                  Text(
                    detail,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: SpendWiseType.meta.copyWith(color: quiet),
                  ),
              ],
            ),
          ),
          if (!large) ...[
            const SizedBox(width: 12),
            ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: MediaQuery.sizeOf(context).width * .38,
              ),
              child: figure,
            ),
          ],
        ],
      ),
    );
  }
}

/// One side of the line the glaze stops at.
class _Side extends CustomClipper<Rect> {
  const _Side(this.dip, {required this.glazed});

  final double dip;
  final bool glazed;

  @override
  Rect getClip(Size size) => glazed
      ? Rect.fromLTRB(0, 0, size.width * dip, size.height)
      : Rect.fromLTRB(size.width * dip, 0, size.width, size.height);

  @override
  bool shouldReclip(_Side old) => old.dip != dip || old.glazed != glazed;
}
