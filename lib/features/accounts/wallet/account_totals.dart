import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../app/currencies.dart';
import '../../../app/money_words.dart';
import '../../../app/motion.dart';
import '../../../app/theme.dart';
import '../../../widgets/currency_kit.dart';
import '../../../widgets/glaze_kit.dart';
import '../../../widgets/money_figure.dart';
import '../../../widgets/shape_kit.dart';
import '../../shell/spendwise_view_model.dart';

/// Which currency Accounts is showing, and the order its totals stand in.
///
/// It outlasts the screen, which is thrown away whenever another tab is up,
/// but not the app: cards still missing the next morning would look like
/// money that had gone.
class Chosen {
  Chosen._(this.order);

  static final _of = Expando<Chosen>();

  /// As left, unless an account coming or going since has made it untrue.
  factory Chosen.of(SpendWiseViewModel viewModel) {
    final all = viewModel.currencies;
    final kept = _of[viewModel];
    final holds =
        kept?.only != null &&
        kept!.order.length == all.length &&
        kept.order.every(all.contains) &&
        viewModel.accounts.any((item) => item.currency == kept.only);
    return holds ? kept : _of[viewModel] = Chosen._(all);
  }

  /// The large figure's currency, then the others from the left.
  final List<String> order;
  String? only;

  String get lead => order.first;

  /// It trades places with the large figure. Any third stays where it is.
  void choose(String currency) {
    order[order.indexOf(currency)] = lead;
    order[0] = only = currency;
  }

  static void showAll(SpendWiseViewModel viewModel) => _of[viewModel] = null;
}

/// What the accounts in each currency come to, which is also how to look at
/// one of them: there is no better name for a currency's cards than their
/// total.
class AccountTotals extends StatelessWidget {
  const AccountTotals({
    super.key,
    required this.viewModel,
    required this.chosen,
    required this.onChoose,
  });

  final SpendWiseViewModel viewModel;
  final Chosen chosen;

  /// Given a currency to show alone, or null for all of them.
  final ValueChanged<String?> onChoose;

  @override
  Widget build(BuildContext context) {
    final Chosen(:lead, :only, :order) = chosen;
    final stacked = typeStacks(context);
    final sums = viewModel.balanceIn(lead);
    final spendable = viewModel.accounts.any(
      (item) => item.isIncluded && (only == null || item.currency == only),
    );
    final shown = MoneyViewData(
      spendable ? sums.available : sums.saved,
      currency: lead,
    );
    final all = _ShowAll(
      shows: only != null,
      stacked: stacked,
      onTap: () => onChoose(null),
    );
    final capsules = [
      for (final (i, currency) in order.skip(1).indexed)
        _Capsule(
          key: ValueKey(i),
          money: MoneyViewData(
            viewModel.balanceIn(currency).available,
            currency: currency,
          ),
          tall: stacked,
          onTap: () => onChoose(currency),
        ),
    ];
    return Stack(
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Eyebrow(spendable ? 'Available to spend' : 'Savings'),
              const SizedBox(height: 4),
              _Total(
                label:
                    '${spoken(formatMoney(shown, cents: false))} '
                    '${spendable ? 'available' : 'saved'}. '
                    '${only == null ? 'Show only ${currencyWord(lead)}' : 'Showing only ${currencyWord(lead)}. Show all'}',
                onTap: () => onChoose(only == null ? lead : null),
                child: Turning(
                  turn: lead,
                  child: MoneyFigure(
                    shown,
                    style: SpendWiseType.figure.copyWith(
                      color: shown.minorUnits < 0
                          ? SpendWiseColors.spend
                          : SpendWiseColors.fg,
                    ),
                    cents: false,
                    travel: const Duration(milliseconds: 800),
                  ),
                ),
              ),
              if (sums.held > 0 && spendable)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    'Without ${formatMoney(MoneyViewData(sums.held, currency: lead))} '
                    'held for someone else',
                    style: SpendWiseType.meta,
                  ),
                ),
              // Larger type gives each a line, and the way back stands after the
              // last of them.
              if (stacked) ...[
                ...capsules.take(capsules.length - 1),
                Wrap(spacing: 22, children: [capsules.last, all]),
              ] else
                Wrap(spacing: 8, children: capsules),
            ],
          ),
        ),
        // Over the line rather than on it, so that nothing makes room for it.
        if (!stacked) Positioned(top: 1, right: 0, child: all),
      ],
    );
  }
}

/// A total that can be touched: one thing to a screen reader, said in words.
class _Total extends StatelessWidget {
  const _Total({required this.label, required this.onTap, required this.child});

  final String label;
  final VoidCallback onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: Semantics(
      button: true,
      label: label,
      child: Pressable(
        onTap: onTap,
        child: ExcludeSemantics(child: child),
      ),
    ),
  );
}

class _Capsule extends StatelessWidget {
  const _Capsule({
    super.key,
    required this.money,
    required this.tall,
    required this.onTap,
  });

  final MoneyViewData money;

  final bool tall;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => _Total(
    label:
        '${spoken(formatMoney(money, cents: false))} available. '
        'Show only ${currencyWord(money.currency)}',
    onTap: onTap,
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: DecoratedBox(
        decoration: ShapeDecoration(
          shape: const StadiumBorder(),
          color: SpendWiseColors.ground.isLight
              ? SpendWiseColors.fg.withValues(alpha: .06)
              : SpendWiseColors.ground.raised,
        ),
        child: Padding(
          padding: const EdgeInsets.only(left: 14, right: 15),
          child: SizedBox(
            height: tall ? 54 : 38,
            child: Growing(
              alignment: Alignment.centerLeft,
              child: Turning(
                turn: money.currency,
                snug: true,
                child: MoneyFigure(
                  money,
                  cents: false,
                  style: SpendWiseType.amount.copyWith(
                    fontSize: 18,
                    color: money.minorUnits < 0
                        ? SpendWiseColors.spend
                        : SpendWiseColors.fg,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

class _ShowAll extends StatelessWidget {
  const _ShowAll({
    required this.shows,
    required this.stacked,
    required this.onTap,
  });

  final bool shows;
  final bool stacked;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => AnimatedSwitcher(
    duration: Motion.of(context, Motion.quick),
    child: !shows
        ? const SizedBox.shrink()
        : Semantics(
            button: true,
            child: Pressable(
              onTap: onTap,
              child: SizedBox(
                height: stacked ? 64 : 48,
                child: Align(
                  widthFactor: 1,
                  child: Text(
                    'Show all',
                    style: SpendWiseType.rowStrong.copyWith(fontSize: 14.5),
                  ),
                ),
              ),
            ),
          ),
  );
}

/// What is put away, over the pouch: named and totalled on one line, or under
/// its name where it comes to more than one sum.
class SavedTotals extends StatelessWidget {
  const SavedTotals({super.key, required this.viewModel, required this.only});

  final SpendWiseViewModel viewModel;
  final String? only;

  @override
  Widget build(BuildContext context) {
    final kept = {
      for (final item in viewModel.accounts)
        if (!item.isIncluded) item.currency,
    };
    final shown = [
      for (final currency in viewModel.currencies)
        if (kept.contains(currency) && (only == null || only == currency))
          currency,
    ];
    final figures = [
      for (final currency in shown)
        MoneyFigure(
          MoneyViewData(
            viewModel.balanceIn(currency).saved,
            currency: currency,
          ),
          style: SpendWiseType.rowStrong,
        ),
    ];
    return Growing(
      child: Turning(
        turn: shown.join(),
        child: figures.length == 1
            ? Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  const Expanded(child: Eyebrow('Savings')),
                  const SizedBox(width: 12),
                  ConstrainedBox(
                    constraints: BoxConstraints(
                      maxWidth: MediaQuery.sizeOf(context).width * .55,
                    ),
                    child: figures.single,
                  ),
                ],
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Eyebrow('Savings'),
                  const SizedBox(height: 3),
                  Wrap(spacing: 18, children: figures),
                ],
              ),
      ),
    );
  }
}

/// A part of the page that closes over what is in it while that is still on
/// its way out.
class Folding extends StatelessWidget {
  const Folding({super.key, required this.open, required this.child});

  final bool open;
  final Widget child;

  @override
  Widget build(BuildContext context) => ClipRect(
    clipper: const _Loosely(),
    child: AnimatedAlign(
      duration: Motion.of(context, Motion.base),
      curve: Motion.curve,
      alignment: Alignment.topCenter,
      heightFactor: open ? 1 : 0,
      child: ExcludeSemantics(
        excluding: !open,
        child: IgnorePointer(
          ignoring: !open,
          child: SizedBox(width: double.infinity, child: child),
        ),
      ),
    ),
  );
}

/// With room for the shadow under what is open.
class _Loosely extends CustomClipper<Rect> {
  const _Loosely();

  @override
  Rect getClip(Size size) => Rect.fromLTRB(
    0,
    // A card on its way to its page or back goes well above its wallet.
    size.height > 0 ? -4000 : 0,
    size.width,
    size.height + math.min(48.0, size.height),
  );

  @override
  bool shouldReclip(_Loosely old) => false;
}
