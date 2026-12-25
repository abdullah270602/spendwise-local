import 'package:flutter/material.dart';

import '../../app/category_tones.dart';
import '../../app/motion.dart';
import '../../app/theme.dart';
import '../../main.dart';
import '../../widgets/glaze_kit.dart';
import '../../widgets/shape_kit.dart';
import '../capture/capture_state.dart';
import '../settings/home_period_screen.dart';
import '../settings/settings_screen.dart';
import '../shell/spendwise_view_model.dart';
import '../tour/spotlight.dart';
import '../transactions/ledger_screen.dart';
import 'home_categories.dart';
import 'home_savings.dart';
import 'month_form.dart';
import 'month_trail.dart';

/// Home is one figure and one object: what is still yours, and the month it
/// was turned from. Everything beneath is there because it was asked for or
/// because it would otherwise look like spending.
class DashboardScreen extends StatefulWidget {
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
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  /// The day being held on the form, or null for the period as it stands.
  int? _day;

  SpendWiseViewModel get viewModel => widget.viewModel;

  @override
  Widget build(BuildContext context) {
    // Home resolves a window of its own and asks every question against that
    // one. Figures, form, categories and moves all read [figures.from] and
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
          !local.isBefore(figures.from) &&
          local.isBefore(figures.to);
    }).toList();

    // The form takes a share of the screen rather than a number of pixels, and
    // a smaller share when there are rows to make room for.
    final usable =
        MediaQuery.sizeOf(context).height -
        MediaQuery.viewPaddingOf(context).vertical -
        96;
    final formHeight = categoryStyle == HomeCategories.off
        ? (usable * .37).clamp(190.0, 320.0)
        : (usable * .3).clamp(168.0, 260.0);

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
              child: _MonthAnswer(
                figures: figures,
                trail: monthTrail(viewModel, figures),
                days: daysInPeriod(period, figures),
                style: style,
                height: formHeight,
                day: _day,
                onDay: (day) => setState(() => _day = day),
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
                  share: categories.first.amount.minorUnits == 0
                      ? 0
                      : categories[index].amount.minorUnits /
                            categories.first.amount.minorUnits,
                  onTap: () {
                    ledgerCategoryRequest.value = categories[index].category;
                    widget.onSeeLedger();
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
                onTap: widget.onOpenAccounts,
              ),
            ),
          ],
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
        if (widget.onOpenReview case final open?)
          ReviewChip(count: widget.decisions, onTap: open),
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
      _SavingsStrip(accounts: viewModel.accounts, onTap: widget.onOpenAccounts);
}

/// The figure, the form it came from, and what came in against what left.
///
/// While a day is held on the form all three speak about that evening, then
/// return together.
class _MonthAnswer extends StatelessWidget {
  const _MonthAnswer({
    required this.figures,
    required this.trail,
    required this.days,
    required this.style,
    required this.height,
    required this.day,
    required this.onDay,
  });

  final HomeFigures figures;
  final List<DayClose> trail;
  final int days;
  final HomeSavingsStyle style;
  final double height;
  final int? day;
  final ValueChanged<int?> onDay;

  @override
  Widget build(BuildContext context) {
    final held = day == null || day! >= trail.length ? null : trail[day!];
    var received = 0, spent = 0;
    for (final close in trail.take(held == null ? 0 : day! + 1)) {
      received += close.received;
      spent += close.spent;
    }
    // Whether anything has come in is asked of the period, not of the day: a
    // share of nothing is not a share, but the 2nd of a month paid on the 5th
    // is still an evening of that month.
    final hasShare = figures.received > 0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(
            SpendWiseTheme.gutter,
            22,
            SpendWiseTheme.gutter,
            0,
          ),
          child: hasShare
              ? MonthHeadline(
                  kept: held?.kept ?? figures.kept,
                  savedMinor: held?.saved ?? figures.saved,
                  setsSavingAside: style.setsSavingAside,
                  on: held == null ? null : dayName(held.day),
                  large: true,
                )
              : _Headline(
                  label: held == null
                      ? 'Gone so far'
                      : 'Gone by ${dayName(held.day)}',
                  minor: held == null ? figures.spent : spent,
                  color: SpendWiseColors.spend,
                  large: true,
                  brisk: held != null,
                ),
        ),
        const SizedBox(height: 14),
        Semantics(
          container: true,
          label: hasShare
              ? 'Of ${formatMinor(figures.received)} received, '
                    '${formatMinor(figures.kept)} is still yours and '
                    '${formatMinor(figures.spent)} was spent.'
              : '${formatMinor(figures.spent)} has gone out and nothing has '
                    'come in.',
          child: ValueListenableBuilder<int>(
            valueListenable: homeReturnRevision,
            builder: (context, visits, _) => MonthForm(
              trail: trail,
              days: days,
              height: height,
              setsSavingAside: style.setsSavingAside,
              showsSaving: style == HomeSavingsStyle.divided,
              // Unfolded in full once; coming back to it is brisker.
              duration: visits == 0 ? Motion.hero : Motion.hero * .55,
              onDay: onDay,
              describe: (i) =>
                  '${dayName(trail[i].day)}, '
                  '${formatMinor(trail[i].kept, cents: false)} still yours',
            ),
          ),
        ),
        const SizedBox(height: 18),
        Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: SpendWiseTheme.gutter,
          ),
          child: hasShare
              ? MonthLegend(
                  received: held == null ? figures.received : received,
                  kept: held?.kept ?? figures.kept,
                  spent: held == null ? figures.spent : spent,
                  savedMinor: held?.saved ?? figures.saved,
                  setsSavingAside: style.setsSavingAside,
                  namesTheSaving: style.namesTheSaving,
                  brisk: held != null,
                )
              : Text(
                  'Nothing has come in yet, so there is no share to show. '
                  'It appears once money arrives.',
                  style: SpendWiseType.body,
                ),
        ),
      ],
    );
  }
}

/// "Tue 9 Dec".
String dayName(DateTime day) {
  const week = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
  const year = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];
  return '${week[day.weekday - 1]} ${day.day} ${year[day.month - 1]}';
}

/// Saving taken out of the figure, and never by more than there was to take:
/// moving old money into savings is not overspending.
int _aside({required int kept, required int saved, required bool setsAside}) =>
    setsAside && saved > 0 ? saved.clamp(0, kept < 0 ? 0 : kept) : 0;

/// What is left, named for what it counts.
///
/// Public so the settings previews draw the real thing.
class MonthHeadline extends StatelessWidget {
  const MonthHeadline({
    super.key,
    required this.kept,
    this.savedMinor = 0,
    this.setsSavingAside = false,
    this.on,
    this.large = false,
  });

  final int kept;
  final int savedMinor;
  final bool setsSavingAside;

  /// The evening being spoken about, when it is not now.
  final String? on;
  final bool large;

  @override
  Widget build(BuildContext context) {
    final aside = _aside(
      kept: kept,
      saved: savedMinor,
      setsAside: setsSavingAside,
    );
    final minor = kept - aside;
    // The label moves with the arithmetic, or one of them is lying.
    final label = minor < 0
        ? 'Overspent'
        : aside > 0
        ? 'Available'
        : 'Still yours';
    return _Headline(
      label: on == null ? label : '$label, $on',
      minor: minor,
      color: minor < 0 ? SpendWiseColors.spend : SpendWiseColors.fg,
      large: large,
      brisk: on != null,
    );
  }
}

class _Headline extends StatelessWidget {
  const _Headline({
    required this.label,
    required this.minor,
    required this.color,
    required this.large,
    this.brisk = false,
  });

  final String label;
  final int minor;
  final Color color;
  final bool large;

  /// Keeping up with a finger rather than settling on an answer.
  final bool brisk;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Eyebrow(label),
      const SizedBox(height: 4),
      FittedBox(
        fit: BoxFit.scaleDown,
        alignment: Alignment.centerLeft,
        child: AnimatedMinor(
          minor,
          cents: false,
          duration: brisk ? Motion.quick : const Duration(milliseconds: 800),
          style: (large ? SpendWiseType.hero : SpendWiseType.figure).copyWith(
            color: color,
          ),
        ),
      ),
    ],
  );
}

/// What came in against what left, to true proportion.
///
/// Public so the settings previews draw the real thing.
class MonthLegend extends StatelessWidget {
  const MonthLegend({
    super.key,
    required this.received,
    required this.kept,
    required this.spent,
    this.savedMinor = 0,
    this.setsSavingAside = false,
    this.namesTheSaving = true,
    this.brisk = false,
  });

  final int received;
  final int kept;
  final int spent;
  final int savedMinor;
  final bool setsSavingAside;

  /// Whether the amount set aside is named as well as taken out.
  final bool namesTheSaving;
  final bool brisk;

  @override
  Widget build(BuildContext context) {
    final aside = _aside(
      kept: kept,
      saved: savedMinor,
      setsAside: setsSavingAside,
    );
    final named = aside > 0 && namesTheSaving;
    final left = (kept - aside).clamp(0, 1 << 62).toDouble();
    return Column(
      children: [
        ExcludeSemantics(
          child: SegmentBar(
            weights: [left, if (named) aside.toDouble(), spent.toDouble()],
            colors: [
              SpendWiseColors.keep,
              if (named) SpendWiseColors.mine,
              SpendWiseColors.spend,
            ],
            ids: ['kept', if (named) 'saved', 'gone'],
          ),
        ),
        const SizedBox(height: 14),
        // Every entry is flexible, so a raised system font shrinks a figure
        // rather than pushing its neighbour off the screen.
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: _entry('In', received, SpendWiseColors.fg)),
            if (named)
              Expanded(
                child: _entry(
                  'Saved',
                  aside,
                  SpendWiseColors.mine,
                  align: CrossAxisAlignment.center,
                ),
              ),
            Expanded(
              child: _entry(
                'Gone',
                spent,
                SpendWiseColors.spend,
                align: CrossAxisAlignment.end,
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _entry(
    String label,
    int minor,
    Color color, {
    CrossAxisAlignment align = CrossAxisAlignment.start,
  }) => Column(
    crossAxisAlignment: align,
    children: [
      Eyebrow(label),
      const SizedBox(height: 2),
      FittedBox(
        fit: BoxFit.scaleDown,
        child: AnimatedMinor(
          minor,
          cents: false,
          duration: brisk ? Motion.quick : const Duration(milliseconds: 800),
          style: SpendWiseType.amount.copyWith(color: color),
        ),
      ),
    ],
  );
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
    this.share = 1,
  });

  final CategorySpendViewData item;
  final Color color;

  /// Against the largest category shown, 0..1.
  final double share;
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
            Disc(color: color, share: share, size: 26),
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
            Flexible(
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

/// The savings balance, when asked for. It sits apart from the form because
/// money set aside is neither kept nor spent this month.
class _SavingsStrip extends StatelessWidget {
  const _SavingsStrip({required this.accounts, required this.onTap});

  final List<AccountViewData> accounts;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final savings = accounts.where((a) => !a.isIncluded).toList();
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
                    Disc(
                      color: SpendWiseColors.mine,
                      share: total <= 0
                          ? 0
                          : account.balance.minorUnits / total,
                      size: 22,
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
    final open = viewModel.uiDebts.where((item) => !item.isSettled);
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
        running ? 'Scanning the tray…' : 'Missing something? Scan the tray',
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
          'Notification access is off, so the tray cannot be read.',
        NotificationTrayScanViewStatus.listenerUnavailable =>
          'The capture service is not running yet. Try again in a moment.',
        NotificationTrayScanViewStatus.completed when result.queuedCount == 0 =>
          'Nothing new in the tray. Everything there is already recorded.',
        NotificationTrayScanViewStatus.completed =>
          'Picked up ${result.queuedCount} '
              '${result.queuedCount == 1 ? 'alert' : 'alerts'} from the tray.',
      };
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not read the tray: $error')),
      );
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
