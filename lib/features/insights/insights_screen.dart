import 'package:flutter/material.dart';

import '../../app/currencies.dart';
import '../../app/category_tones.dart';
import '../../app/motion.dart';
import '../../app/theme.dart';
import '../../widgets/currency_kit.dart';
import '../../widgets/glaze_kit.dart';
import '../../widgets/month_grid.dart';
import '../../widgets/shape_kit.dart';
import '../capture/capture_state.dart';
import '../reports/report_screen.dart';
import '../shell/spendwise_view_model.dart';
import '../subscriptions/ways_in.dart';
import 'category_entries_screen.dart';
import 'category_ranking.dart';
import 'chronograph.dart';
import 'day_columns.dart';
import 'gate.dart';
import 'insights_layout.dart';
import 'insights_period_sheet.dart';
import 'insights_sections_screen.dart';
import 'mixing_desk.dart';
import 'seismograph.dart';
import 'spending_analytics.dart';

/// How much and when, where it went, and what changed.
///
/// One figure answers whatever is being asked: the whole period, one day held
/// under the finger, or one category. The days and the list below are how the
/// question is put.
class InsightsScreen extends StatefulWidget {
  const InsightsScreen({super.key, required this.viewModel});

  final SpendWiseViewModel viewModel;

  @override
  State<InsightsScreen> createState() => _InsightsScreenState();
}

class _InsightsScreenState extends State<InsightsScreen> {
  final _scroll = ScrollController();

  /// Remembered, like every other choice about how a screen is drawn.
  late AnalyticsResolution resolution;

  /// The dates somebody picked. Not remembered: a month looked up once is not
  /// where Insights should open next week.
  DateSpan? dates;
  String? category;

  InsightsPeriod get _period => (resolution: resolution, dates: dates);

  /// The currency being read, once another than the leading one was asked for.
  /// Never kept, as on Home.
  String? _turned;

  String get _currency {
    final viewModel = widget.viewModel;
    return viewModel.keepsManyCurrencies &&
            viewModel.currencies.contains(_turned)
        ? _turned!
        : viewModel.homeCurrency;
  }

  /// The bucket being read, or null for the period as it stands.
  int? _held;

  @override
  void initState() {
    super.initState();
    resolution = _resolutionFromId(
      widget.viewModel.uiViewPreference(InsightsPreference.period),
    );
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  /// Stored by name rather than by index, so reordering the enum cannot
  /// silently reinterpret somebody's saved choice as a different period.
  static AnalyticsResolution _resolutionFromId(String? id) {
    for (final value in AnalyticsResolution.values) {
      if (value.name == id && value != AnalyticsResolution.dates) return value;
    }
    return AnalyticsResolution.thisMonth;
  }

  void _choosePeriod(InsightsPeriod value) {
    setState(() {
      resolution = value.resolution;
      dates = value.dates;
      _held = null;
    });
    if (value.dates != null) return;
    widget.viewModel.uiSetViewPreference(
      InsightsPreference.period,
      value.resolution.name,
    );
  }

  /// What was being asked was asked of the other one.
  void _turn(String currency) => setState(() {
    _turned = currency;
    _held = null;
    category = null;
  });

  void _select(String? value) {
    setState(() {
      category = value;
      _held = null;
    });
    // The answer is at the top, and a category far down the list was tapped
    // to read it.
    if (value == null || !_scroll.hasClients || _scroll.offset <= 0) return;
    if (Motion.reduced(context)) {
      _scroll.jumpTo(0);
    } else {
      _scroll.animateTo(0, duration: Motion.slow, curve: Motion.curve);
    }
  }

  Future<void> _open(Widget screen) async {
    await Navigator.push(
      context,
      MaterialPageRoute<void>(builder: (_) => screen),
    );
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: widget.viewModel,
    builder: (context, _) {
      final viewModel = widget.viewModel;
      final gap = captureGap(viewModel);
      return SafeArea(
        bottom: false,
        child: CustomScrollView(
          controller: _scroll,
          slivers: [
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(
                  SpendWiseTheme.gutter,
                  10,
                  SpendWiseTheme.gutter,
                  0,
                ),
                child: _head(context),
              ),
            ),
            if (viewModel.transactions.isEmpty)
              SliverToBoxAdapter(
                child: RestState(
                  headline: 'Nothing to compare yet.',
                  // "Once transactions reach your ledger" is a promise that
                  // something will arrive. With nothing being read nothing
                  // will, so then it says that, and offers the way out.
                  detail:
                      gap?.detail ??
                      'Once transactions reach your ledger, this shows what '
                          'you spent, on which days, and what it went on.',
                  action: gap?.action,
                ),
              )
            else
              SliverPadding(
                padding: EdgeInsets.fromLTRB(
                  SpendWiseTheme.gutter,
                  22,
                  SpendWiseTheme.gutter,
                  SpendWiseTheme.footer(context),
                ),
                sliver: SliverList.list(children: _sections(context)),
              ),
          ],
        ),
      );
    },
  );

  /// The two things everything below is a figure of: how long, and in what.
  Widget _head(BuildContext context) {
    final viewModel = widget.viewModel;
    final earliest = firstEntryOf(viewModel);
    final back = stepPeriod(_period, back: true);
    final on = stepPeriod(_period, back: false);
    final title = Row(
      children: [
        Expanded(
          child: _PeriodTitle(
            label: _period.label,
            onTap: () async {
              final picked = await pickInsightsPeriod(
                context,
                current: _period,
                first: earliest,
              );
              if (picked != null && mounted) _choosePeriod(picked);
            },
          ),
        ),
        // A year is looked at whole, so only what steps has these.
        if (viewModel.transactions.isNotEmpty && (back ?? on) != null) ...[
          StepArrow(
            icon: Icons.chevron_left_rounded,
            tooltip: 'Earlier',
            onPressed: back == null || _isBefore(back, earliest)
                ? null
                : () => _choosePeriod(back),
          ),
          // Lined up with the edge of everything under it.
          Transform.translate(
            offset: const Offset(13, 0),
            child: StepArrow(
              icon: Icons.chevron_right_rounded,
              tooltip: 'Later',
              onPressed: on == null ? null : () => _choosePeriod(on),
            ),
          ),
        ],
      ],
    );
    if (!viewModel.keepsManyCurrencies || viewModel.transactions.isEmpty) {
      return title;
    }
    final stacked =
        typeStacks(context) || MediaQuery.sizeOf(context).width < 360;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        title,
        Align(
          alignment: Alignment.centerLeft,
          child: CurrencyToggle(
            selected: _currency,
            among: viewModel.currencies,
            onSelected: _turn,
            wide: stacked,
          ),
        ),
      ],
    );
  }

  static bool _isBefore(InsightsPeriod period, DateTime earliest) =>
      period.dates != null && period.dates!.last.isBefore(earliest);

  List<Widget> _sections(BuildContext context) {
    final viewModel = widget.viewModel;
    final currency = _currency;
    final marked = viewModel.unlessHome(currency);
    Widget turning(Widget child) => Turning(turn: currency, child: child);
    Widget list(Widget child) => viewModel.keepsManyCurrencies
        ? TurningList(turn: currency, child: child)
        : child;
    final analytics = SpendingAnalytics.calculate(
      transactions: viewModel.transactions,
      currency: currency,
      resolution: resolution,
      dates: dates,
      category: category,
    );
    // Keyed to the ledger's own order, so a category holds one colour from
    // one period to the next and Home agrees about which colour it is.
    final tones = viewModel.tonesFor(
      viewModel.transactions.map((item) => item.category),
    );
    final overTime = InsightsOverTime.fromId(
      viewModel.uiViewPreference(InsightsPreference.overTime),
    );
    final share = InsightsShare.fromId(
      viewModel.uiViewPreference(InsightsPreference.share),
    );
    final change = InsightsChange.fromId(
      viewModel.uiViewPreference(InsightsPreference.change),
    );
    final folded = change == InsightsChange.amounts && analytics.comparable;
    // The day held can leave the period under it: midnight, or a sync.
    final held = _held != null && _held! < analytics.buckets.length
        ? _held
        : null;

    // Every total below is counted across all categories whatever is
    // selected, so nothing here moves or leaves when one is.
    final where = analytics.categories.isEmpty && !folded
        ? null
        : switch (share) {
            InsightsShare.off => null,
            InsightsShare.bars => CategoryRanking(
              categories: analytics.categories,
              changes: folded ? analytics.categoryChanges : const [],
              tones: tones,
              selected: category,
              onSelect: _select,
              marked: marked,
            ),
            InsightsShare.chronograph => Chronograph(
              categories: analytics.categories,
              tones: tones,
              selected: category,
              onSelect: _select,
              currency: analytics.currency,
            ),
            InsightsShare.mixingDesk => MixingDesk(
              categories: analytics.categories,
              tones: tones,
              selected: category,
              onSelect: _select,
              currency: analytics.currency,
              marked: marked,
            ),
          };
    final changed = switch (change) {
      InsightsChange.off => null,
      InsightsChange.amounts when !analytics.comparable => Text(
        'There is no earlier period to set this against yet.',
        style: SpendWiseType.meta,
      ),
      // Said beside each category already.
      InsightsChange.amounts when share == InsightsShare.bars => null,
      InsightsChange.amounts => ChangeList(
        changes: analytics.categoryChanges,
        tones: tones,
        selected: category,
        onSelect: _select,
        marked: marked,
      ),
      InsightsChange.seismograph => Seismograph(
        changes: analytics.categoryChanges,
        tones: tones,
        selected: category,
        onSelect: _select,
        currency: analytics.currency,
      ),
      InsightsChange.gate => Gate(
        changes: analytics.categoryChanges,
        tones: tones,
        sensitivity: GateSensitivity.fromId(
          viewModel.uiViewPreference(InsightsPreference.gateSensitivity),
        ),
        // Of everything spent, not of the category chosen: which rows count
        // as trivial must not change because one of them was tapped.
        totalSpendingMinor: analytics.categories.fold(
          0,
          (sum, item) => sum + item.amountMinor,
        ),
        selected: category,
        onSelect: _select,
        currency: analytics.currency,
      ),
    };

    return [
      turning(
        _Answer(
          analytics: analytics,
          held: held,
          named: viewModel.keepsManyCurrencies,
          marked: marked,
        ),
      ),
      if (overTime.isOn) ...[
        const SizedBox(height: 26),
        DayColumns(
          analytics: analytics,
          marked: marked,
          held: held,
          onHold: (value) => setState(() => _held = value),
        ),
      ],
      const SizedBox(height: 24),
      if (where != null || category != null)
        _WhereHeading(
          category: category,
          entries: category == null
              ? 0
              : analytics.entriesFor(category!, viewModel.transactions).length,
          onClear: () => _select(null),
          onEntries: () => _open(
            CategoryEntriesScreen(
              viewModel: viewModel,
              currency: currency,
              category: category!,
              resolution: resolution,
              dates: dates,
              tone: tones.of(category!),
            ),
          ),
        ),
      if (where != null) ...[list(where), const SizedBox(height: 28)],
      if (changed != null) ...[list(changed), const SizedBox(height: 28)],
      if (InsightsSubscriptions.fromId(
            viewModel.uiViewPreference(InsightsPreference.subscriptions),
          ) ==
          InsightsSubscriptions.shown) ...[
        SubscriptionsDoor(viewModel: viewModel),
        const SizedBox(height: 18),
      ],
      Text(
        'Excludes moves between your own accounts, '
        'and money lent, borrowed or held.',
        style: SpendWiseType.meta,
      ),
      if (_leftOut(analytics) case final words?)
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text(words, style: SpendWiseType.meta),
        ),
      const SizedBox(height: 10),
      // The report opens with whatever is drawn here, so its door is here as
      // well as in Settings.
      _Link(
        label: 'Save this as a report',
        onTap: () => _open(
          ReportScreen(
            viewModel: viewModel,
            dates: switch (dates) {
              null => null,
              final it => DateTimeRange(start: it.first, end: it.last),
            },
          ),
        ),
      ),
      _Link(
        label: 'Change what Insights shows',
        onTap: () => _open(
          InsightsSectionsScreen(
            viewModel: viewModel,
            currency: currency,
            resolution: resolution,
            dates: dates,
          ),
        ),
      ),
    ];
  }

  /// What was spent and is in none of this, because nobody has said what it
  /// cost. The leading currency says it for all of them, as Home does.
  String? _leftOut(SpendingAnalytics analytics) {
    final viewModel = widget.viewModel;
    if (analytics.currency != viewModel.homeCurrency) return null;
    final waiting = viewModel.waitingEntries().where((item) {
      final at = item.occurredAt.toLocal();
      return item.kind == TransactionKind.expense &&
          !at.isBefore(analytics.buckets.first.start) &&
          at.isBefore(analytics.endExclusive);
    }).toList();
    return switch (waiting) {
      [] => null,
      [final one] =>
        'Leaves out ${formatMoney(viewModel.moneyOf(one).lead.absolute)} '
            'until its cost is added.',
      _ => 'Leaves out ${waiting.length} payments until their costs are added.',
    };
  }
}

/// The period is the denominator of everything below it, so its name is also
/// the control that changes it.
class _PeriodTitle extends StatelessWidget {
  const _PeriodTitle({required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.centerLeft,
    child: Semantics(
      button: true,
      label: 'Period: $label. Choose another',
      excludeSemantics: true,
      child: Pressable(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            minHeight: kMinInteractiveDimension,
          ),
          // Shrinks before it is cut: a month with its year missing is
          // another month.
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(label, maxLines: 1, style: SpendWiseType.lead),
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
  );
}

/// What was spent, on whatever is being asked about.
class _Answer extends StatelessWidget {
  const _Answer({
    required this.analytics,
    required this.held,
    required this.named,
    required this.marked,
  });

  /// Whether the figure says its currency, and the currency where every other
  /// amount has to say it too.
  final bool named;
  final String? marked;

  final SpendingAnalytics analytics;
  final int? held;

  @override
  Widget build(BuildContext context) {
    final bucket = held == null ? null : analytics.buckets[held!];
    final on = bucket == null ? null : bucketName(analytics, bucket.start);
    final comparison = _comparison();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Named on the figure itself, or the figure is read as something else
        // before the line that says so is reached.
        Eyebrow(switch ((analytics.category, on)) {
          (null, null) => 'Spent',
          (final category?, null) => 'Spent on $category',
          (null, final on?) => 'Spent, $on',
          (final category?, final on?) => '$category, $on',
        }),
        const SizedBox(height: 4),
        SpentFigure(
          bucket?.spendingMinor ?? analytics.totalSpendingMinor,
          currency: named ? analytics.currency : null,
          travel: bucket == null ? Motion.slow : Motion.quick,
        ),
        // It speaks for the whole period, so it steps back while a day is
        // being read, and keeps its place so nothing below it jumps.
        if (comparison != null)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: AnimatedOpacity(
              opacity: bucket == null ? 1 : 0,
              duration: Motion.of(context, Motion.quick),
              child: Text(comparison, style: SpendWiseType.body),
            ),
          ),
      ],
    );
  }

  /// Against the same stretch of the period before, or nothing at all when
  /// there is no honest one to be against.
  String? _comparison() {
    if (!analytics.comparable || analytics.previousSpendingMinor == 0) {
      return null;
    }
    final before = analytics.before;
    final by = analytics.totalSpendingMinor - analytics.previousSpendingMinor;
    if (by == 0) return 'The same as $before.';
    return '${amountInWords(by, marked)} ${by < 0 ? 'less' : 'more'} '
        'than $before.';
  }
}

/// The line over the breakdown. With a category chosen it becomes the two
/// things to do about it, in the same height, so no row moves under a thumb.
class _WhereHeading extends StatelessWidget {
  const _WhereHeading({
    required this.category,
    required this.entries,
    required this.onClear,
    required this.onEntries,
  });

  final String? category;
  final int entries;
  final VoidCallback onClear;
  final VoidCallback onEntries;

  @override
  Widget build(BuildContext context) => AnimatedSwitcher(
    duration: Motion.of(context, Motion.base),
    child: category == null
        ? Container(
            constraints: const BoxConstraints(
              minHeight: kMinInteractiveDimension,
            ),
            alignment: Alignment.centerLeft,
            child: const Eyebrow('Where it went'),
          )
        : Row(
            key: const ValueKey('chosen'),
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Flexible(
                child: _Link(label: 'Show all spending', onTap: onClear),
              ),
              if (entries > 0) ...[
                const SizedBox(width: 16),
                Flexible(
                  child: _Link(
                    label: entries == 1
                        ? 'See the entry'
                        : 'See $entries entries',
                    onTap: onEntries,
                  ),
                ),
              ],
            ],
          ),
  );
}

/// Somewhere to go, in words.
class _Link extends StatelessWidget {
  const _Link({required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    child: Align(
      alignment: Alignment.centerLeft,
      widthFactor: 1,
      child: Pressable(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            minHeight: kMinInteractiveDimension,
          ),
          child: Align(
            alignment: Alignment.centerLeft,
            widthFactor: 1,
            heightFactor: 1,
            child: Text(
              label,
              style: SpendWiseType.eyebrow.copyWith(
                color: SpendWiseColors.fg,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ),
      ),
    ),
  );
}
