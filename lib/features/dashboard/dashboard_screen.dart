import 'package:flutter/material.dart';

import '../../app/currencies.dart';
import '../../app/category_tones.dart';
import '../../app/theme.dart';
import '../../widgets/entry_mark.dart';
import '../../widgets/glaze_kit.dart';
import '../../widgets/shape_kit.dart';
import '../accounts/account_mark.dart';
import '../capture/capture_state.dart';
import '../settings/home_period_screen.dart';
import '../settings/settings_screen.dart';
import '../shell/spendwise_view_model.dart';
import '../subscriptions/ways_in.dart';
import '../tour/spotlight.dart';
import '../transactions/ledger_screen.dart';
import 'home_categories.dart';
import 'home_savings.dart';
import 'coins/home_coins.dart';
import 'month_view.dart';
import 'month_trail.dart';

export 'month_trail.dart' show dayName;

/// Home is one figure and one picture: what is still yours, and the coins it
/// is counted in. Everything beneath is there because it was asked for or
/// because it would otherwise look like spending.
class DashboardScreen extends StatelessWidget {
  const DashboardScreen({
    super.key,
    required this.viewModel,
    required this.onSeeLedger,
    required this.onOpenAccounts,
    this.decisions = 0,
    this.onOpenReview,
  });

  final SpendWiseViewModel viewModel;
  final VoidCallback onSeeLedger;
  final VoidCallback onOpenAccounts;

  /// Questions waiting in Review, and the way to them.
  final int decisions;
  final VoidCallback? onOpenReview;

  @override
  Widget build(BuildContext context) {
    // Home resolves a window of its own and asks every question against that
    // one. Figures, coins, categories and moves all read [figures.from] and
    // [figures.to]; none of them may resolve another.
    final now = DateTime.now();
    final period = viewModel.uiHomePeriod;
    final month = period.label(now);
    final figures = homeFigures(viewModel, now: now);
    final anything = figures.received != 0 || figures.spent != 0;

    final categoryStyle = HomeCategories.fromId(
      viewModel.uiViewPreference('home_categories'),
    );
    final categories = categoriesForHome(
      viewModel.uiCategorySpendingIn(from: figures.from, to: figures.to),
      categoryStyle,
    );
    final tones = viewModel.tonesFor(categories.map((item) => item.category));
    final categoryTotal = categories.fold<int>(
      0,
      (sum, item) => sum + item.amount.minorUnits,
    );
    final style = HomeSavingsStyle.fromId(
      viewModel.uiViewPreference('home_savings'),
    );
    final extra = HomeSavingsExtra.resolve(
      viewModel.uiViewPreference('home_savings_extra'),
      viewModel.uiViewPreference('home_savings'),
      legacyOn: viewModel.uiShowSavingsOnHome,
    );
    final ownMoves = viewModel.transactions.where((item) {
      final local = item.occurredAt.toLocal();
      return item.kind == TransactionKind.transfer &&
          item.countsIn(figures.currency) &&
          !local.isBefore(figures.from) &&
          local.isBefore(figures.to);
    }).toList();

    // The coins take a share of the screen rather than a number of pixels, and
    // a smaller share when there are rows to make room for.
    final usable =
        MediaQuery.sizeOf(context).height -
        MediaQuery.viewPaddingOf(context).vertical -
        96;
    final height = categoryStyle == HomeCategories.off
        ? (usable * .31).clamp(190.0, 260.0)
        : (usable * .28).clamp(176.0, 240.0);

    const side = EdgeInsets.symmetric(horizontal: SpendWiseTheme.gutter);

    return SafeArea(
      bottom: false,
      child: CustomScrollView(
        slivers: [
          SliverToBoxAdapter(child: _header(context, month)),
          if (viewModel.uiViewPreference('tour_seen') != 'true' &&
              viewModel.accounts.isNotEmpty)
            SliverToBoxAdapter(child: _TourOffer(viewModel: viewModel)),
          if (!anything) ...[
            SliverToBoxAdapter(child: _rest(month)),
            if (extra == HomeSavingsExtra.balance)
              SliverToBoxAdapter(child: _savings()),
          ] else ...[
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.only(top: 18),
                child: HomeCoins(
                  view: MonthView(
                    figures: figures,
                    trail: monthTrail(viewModel, figures),
                    days: daysInPeriod(period, figures),
                    style: style,
                    height: height,
                    loans: loansIn(viewModel, figures),
                    memory: viewModel,
                  ),
                ),
              ),
            ),
            if (categories.isNotEmpty)
              SliverPadding(
                padding: side.copyWith(top: 34),
                sliver: SliverToBoxAdapter(
                  child: SegmentBar(
                    weights: [
                      for (final item in categories)
                        categoryTotal == 0
                            ? 1
                            : item.amount.minorUnits / categoryTotal,
                    ],
                    colors: [
                      for (final item in categories) categoryColor(item, tones),
                    ],
                    // A category's rank can move between two periods, so its
                    // name -- not its position -- says which segment is which.
                    ids: [for (final item in categories) item.category],
                  ),
                ),
              ),
            SliverPadding(
              padding: side.copyWith(top: categories.isEmpty ? 0 : 8),
              sliver: SliverList.builder(
                itemCount: categories.length,
                itemBuilder: (context, index) => CategoryRow(
                  key: ValueKey(categories[index].category),
                  item: categories[index],
                  color: categoryColor(categories[index], tones),
                  onTap: () {
                    ledgerCategoryRequest.value = categories[index].category;
                    onSeeLedger();
                  },
                ),
              ),
            ),
            if (extra == HomeSavingsExtra.balance)
              SliverToBoxAdapter(child: _savings()),
            SliverToBoxAdapter(
              child: _AsideNotes(
                viewModel: viewModel,
                moves: ownMoves,
                putAway: extra == HomeSavingsExtra.moved ? figures.saved : 0,
                onTap: onOpenAccounts,
              ),
            ),
          ],
          SliverToBoxAdapter(child: RenewsSoon(viewModel: viewModel)),
          // Falls to the foot of the screen when there is room and follows the
          // content when there is not. Offered whether or not anything was
          // captured: it is the recovery for alerts Android dropped, and the
          // state that produces is the one with nothing on screen.
          SliverFillRemaining(
            hasScrollBody: false,
            child: Padding(
              padding: EdgeInsets.only(bottom: SpendWiseTheme.footer(context)),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [_TrayScan(viewModel: viewModel)],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _header(BuildContext context, String month) => Padding(
    padding: const EdgeInsets.fromLTRB(
      SpendWiseTheme.gutter,
      10,
      SpendWiseTheme.gutter - 12,
      0,
    ),
    child: Row(
      children: [
        // The period is the denominator of everything on the screen, so its
        // name is also the control that changes it.
        Expanded(
          child: Align(
            alignment: Alignment.centerLeft,
            child: Semantics(
              button: true,
              label: 'Period: $month. Choose how much time Home shows',
              excludeSemantics: true,
              child: Pressable(
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute<void>(
                    builder: (_) => HomePeriodScreen(viewModel: viewModel),
                  ),
                ),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(
                    minHeight: kMinInteractiveDimension,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Flexible(
                        child: Text(
                          month,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: SpendWiseType.lead,
                        ),
                      ),
                      const SizedBox(width: 3),
                      Icon(
                        Icons.expand_more_rounded,
                        size: 18,
                        color: SpendWiseColors.dim,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
        if (onOpenReview case final open?)
          ReviewChip(count: decisions, onTap: open),
        IconButton(
          onPressed: () => Navigator.push(
            context,
            MaterialPageRoute<void>(
              builder: (_) => SettingsScreen(viewModel: viewModel),
            ),
          ),
          tooltip: 'Settings and privacy',
          icon: Icon(Icons.tune_rounded, size: 21, color: SpendWiseColors.dim),
        ),
      ],
    ),
  );

  Widget _rest(String month) => RestState(
    headline: 'Nothing has moved in $month yet.',
    // The promise is only worth making when something is being read.
    detail: !viewModel.notificationAccessGranted
        ? 'Turn on notification access and SpendWise will start '
              'reading your bank alerts.'
        : captureIsOff(viewModel)
        ? captureOffDetail
        : 'The moment a bank alert arrives, this becomes the shape '
              'of your month.',
    action: !viewModel.notificationAccessGranted
        ? FilledButton(
            onPressed: viewModel.requestNotificationAccess,
            child: const Text('Turn on notification access'),
          )
        : captureIsOff(viewModel)
        ? ChooseSourcesButton(viewModel: viewModel)
        : null,
  );

  Widget _savings() =>
      _SavingsStrip(viewModel: viewModel, onTap: onOpenAccounts);
}

/// The tone a category is drawn in.
///
/// The folded remainder is deliberately not given the next colour in the ramp:
/// it is not a sixth category, it is the absence of a list of them, and
/// colouring it like one invites the reader to look for its name in the list.
Color categoryColor(CategorySpendViewData item, CategoryTones tones) =>
    isRemainder(item) ? SpendWiseColors.dim : tones.of(item.category);

/// Public so the settings preview draws the real row rather than an imitation.
class CategoryRow extends StatelessWidget {
  const CategoryRow({
    super.key,
    required this.item,
    required this.color,
    required this.onTap,
  });

  final CategorySpendViewData item;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Pressable(
    onTap: onTap,
    child: ConstrainedBox(
      constraints: const BoxConstraints(minHeight: kMinInteractiveDimension),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 9),
        child: Row(
          children: [
            isRemainder(item)
                ? Icon(Icons.more_horiz_rounded, size: 24, color: color)
                : SizedBox.square(
                    dimension: 24,
                    // The glyph itself stands on the gutter, not its box.
                    child: OverflowBox(
                      maxWidth: 38,
                      maxHeight: 38,
                      child: CategoryMark(item.category, tone: color, size: 37),
                    ),
                  ),
            const SizedBox(width: 14),
            Expanded(
              child: Text(
                item.category,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: SpendWiseType.row,
              ),
            ),
            const SizedBox(width: 12),
            ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: MediaQuery.sizeOf(context).width * .4,
              ),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: AnimatedMinor(
                  item.amount.minorUnits,
                  cents: false,
                  style: SpendWiseType.rowStrong,
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

/// The savings balance, when asked for. It sits apart from the coins because
/// money set aside is neither kept nor spent this month.
class _SavingsStrip extends StatelessWidget {
  const _SavingsStrip({required this.viewModel, required this.onTap});

  final SpendWiseViewModel viewModel;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final home = savingsIn(viewModel, viewModel.homeCurrency);
    final savings = viewModel.accounts
        .where((account) => home.contains(account.id))
        .toList();
    if (savings.isEmpty) return const SizedBox.shrink();
    final total = savings.fold<int>(
      0,
      (sum, account) => sum + account.balance.minorUnits,
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        SpendWiseTheme.gutter,
        30,
        SpendWiseTheme.gutter,
        0,
      ),
      child: Pressable(
        onTap: onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Eyebrow(
              'Savings',
              trailing: Text(
                formatMinor(total, cents: false),
                style: SpendWiseType.rowStrong,
              ),
            ),
            const SizedBox(height: 8),
            for (final account in savings)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 5),
                child: Row(
                  children: [
                    AccountMark(
                      viewModel: viewModel,
                      account: account,
                      size: 24,
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Text(
                        account.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: SpendWiseType.row,
                      ),
                    ),
                    Text(
                      formatMinor(account.balance.minorUnits, cents: false),
                      style: SpendWiseType.rowStrong,
                    ),
                  ],
                ),
              ),
            const SizedBox(height: 4),
            Text(
              'Not counted as kept or spent this month.',
              style: SpendWiseType.meta,
            ),
          ],
        ),
      ),
    );
  }
}

/// Money that moved without being spending: put away, lent, owed, held, or
/// shifted between your own accounts. One block, one grid, absent when empty.
class _AsideNotes extends StatelessWidget {
  const _AsideNotes({
    required this.viewModel,
    required this.moves,
    required this.putAway,
    required this.onTap,
  });

  final SpendWiseViewModel viewModel;
  final List<TransactionViewData> moves;

  /// Net into savings this period, or zero when it was not asked for.
  final int putAway;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final home = viewModel.homeCurrency;
    final open = viewModel.uiDebts.where(
      (item) => !item.isSettled && item.outstanding.currency == home,
    );
    int owing(DebtKind kind) => open
        .where((item) => item.kind == kind)
        .fold<int>(0, (sum, item) => sum + item.outstanding.minorUnits);
    final moved = moves.fold<int>(
      0,
      (sum, item) => sum + item.amount.minorUnits.abs(),
    );
    final lines = [
      (
        putAway.abs(),
        putAway < 0 ? 'taken back out of savings' : 'put away this period',
      ),
      (owing(DebtKind.lent), 'out on loan'),
      (owing(DebtKind.borrowed), 'you owe'),
      (owing(DebtKind.holding), 'held for someone else'),
      (moved, 'moved between your own accounts'),
    ].where((line) => line.$1 > 0).toList();
    if (lines.isEmpty) return const SizedBox.shrink();

    return Padding(
      padding: const EdgeInsets.fromLTRB(
        SpendWiseTheme.gutter,
        30,
        SpendWiseTheme.gutter,
        0,
      ),
      child: Pressable(
        onTap: onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final (amount, tail) in lines)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 3),
                child: Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(
                        text: '${formatMinor(amount, cents: false)} ',
                        style: SpendWiseType.rowStrong.copyWith(
                          color: SpendWiseColors.fg,
                        ),
                      ),
                      TextSpan(text: tail, style: SpendWiseType.body),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Deliberately the quietest control on the screen. It exists because Android
/// can drop a notification before the listener wakes, not because anyone should
/// be pressing it every day.
class _TrayScan extends StatefulWidget {
  const _TrayScan({required this.viewModel});

  final SpendWiseViewModel viewModel;

  @override
  State<_TrayScan> createState() => _TrayScanState();
}

class _TrayScanState extends State<_TrayScan> {
  bool running = false;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(
      SpendWiseTheme.gutter,
      28,
      SpendWiseTheme.gutter,
      0,
    ),
    child: TextButton(
      onPressed: running ? null : _scan,
      style: TextButton.styleFrom(
        foregroundColor: SpendWiseColors.dim,
        disabledForegroundColor: SpendWiseColors.dim,
        minimumSize: const Size(48, 48),
        textStyle: SpendWiseType.eyebrow,
      ),
      child: Text(
        running ? 'Scanning…' : 'Missing something? Scan',
        textAlign: TextAlign.center,
      ),
    ),
  );

  Future<void> _scan() async {
    setState(() => running = true);
    try {
      final result = await widget.viewModel.uiScanNotificationTray();
      if (!mounted) return;
      final message = switch (result.status) {
        NotificationTrayScanViewStatus.accessRequired =>
          'Notification access is off, so there is nothing to scan.',
        NotificationTrayScanViewStatus.listenerUnavailable =>
          'The capture service is not running yet. Try again in a moment.',
        NotificationTrayScanViewStatus.completed when result.queuedCount == 0 =>
          'Nothing new. Everything there is already recorded.',
        NotificationTrayScanViewStatus.completed =>
          'Picked up ${result.queuedCount} '
              '${result.queuedCount == 1 ? 'alert' : 'alerts'} you were missing.',
      };
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Could not scan: $error')));
    } finally {
      if (mounted) setState(() => running = false);
    }
  }
}

/// A single line, once, and then never again.
///
/// The evidence on walkthroughs is that the ones people finish are the ones
/// they chose to start, so the tour needs somewhere to be offered -- but Home
/// earns its keep by having nothing on it, so this leaves for good the moment
/// it is taken or waved off.
class _TourOffer extends StatelessWidget {
  const _TourOffer({required this.viewModel});

  final SpendWiseViewModel viewModel;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(
      SpendWiseTheme.gutter,
      6,
      SpendWiseTheme.gutter - 12,
      2,
    ),
    child: Row(
      children: [
        Expanded(
          child: InkWell(
            onTap: () => walkthroughRequested.value++,
            child: Container(
              alignment: Alignment.centerLeft,
              constraints: const BoxConstraints(
                minHeight: kMinInteractiveDimension,
              ),
              child: Text(
                'New here? Show me around',
                style: SpendWiseType.eyebrow.copyWith(
                  color: SpendWiseColors.keep,
                ),
              ),
            ),
          ),
        ),
        // The dismissal sits hard against the offer it dismisses, so of the
        // two it is the one a thumb is likeliest to miss.
        IconButton(
          onPressed: () => viewModel.uiSetViewPreference('tour_seen', 'true'),
          tooltip: 'Dismiss',
          icon: Icon(Icons.close_rounded, size: 18, color: SpendWiseColors.dim),
        ),
      ],
    ),
  );
}
