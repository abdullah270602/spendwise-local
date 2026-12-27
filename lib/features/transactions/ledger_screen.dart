import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../app/currencies.dart';
import '../../app/category_tones.dart';
import '../../app/motion.dart';
import '../../app/theme.dart';
import '../../widgets/entry_mark.dart';
import '../../widgets/glaze_kit.dart';
import '../../widgets/shape_kit.dart';
import '../capture/capture_state.dart';
import '../shell/spendwise_view_model.dart';
import 'cost_sheet.dart';
import 'entry_row.dart';
import 'ledger_sheets.dart';
import 'ledger_summary.dart';

/// A category the Ledger should open filtered to, raised from elsewhere.
///
/// Home's breakdown names what a category cost, and its rows open what is in
/// it. The Ledger sits in a sibling tab with its own State, so the filter is
/// raised here rather than threaded through the shell's page list.
///
/// Set it, then switch tabs; the Ledger applies it and clears it.
final ledgerCategoryRequest = ValueNotifier<String?>(null);

/// Asks the Ledger to open on what is not counted yet, on one account or all of
/// them. The shell turns to it, from however deep it was asked.
final ledgerWaitingRequest = ValueNotifier<({String? accountId})?>(null);

/// Touching the line that says [waiting] is left out: one is asked about where
/// it stands, and several are shown together.
void openWaiting(
  BuildContext context,
  SpendWiseViewModel viewModel,
  List<TransactionViewData> waiting, {
  String? accountId,
}) {
  if (waiting.length == 1) {
    askCost(context, viewModel, waiting.single);
  } else {
    ledgerWaitingRequest.value = (accountId: accountId);
  }
}

/// What survives leaving the tab, whose State does not.
typedef _Place = ({DateTime month, LedgerFilter filter, String query});

/// Every entry, newest first: one month at a time, or the whole ledger.
class LedgerScreen extends StatefulWidget {
  const LedgerScreen({
    super.key,
    required this.viewModel,
    this.decisions = 0,
    this.onOpenReview,
  });

  final SpendWiseViewModel viewModel;

  /// Questions waiting in Review, and the way to them.
  final int decisions;
  final VoidCallback? onOpenReview;

  @override
  State<LedgerScreen> createState() => _LedgerScreenState();
}

class _LedgerScreenState extends State<LedgerScreen> {
  static const _spanKey = 'ledger_span';
  static const _placeKey = 'ledger_place';

  final searchController = TextEditingController();
  late DateTime month;

  /// Whether the whole ledger is shown rather than one month. A month is the
  /// default because it is the question people ask most.
  late bool allMonths;
  bool searching = false;
  String query = '';
  LedgerFilter filter = noFilter;

  /// Which way the list travels when the month changes: 1 is later, -1
  /// earlier, 0 neither.
  int _direction = 0;

  @override
  void initState() {
    super.initState();
    ledgerCategoryRequest.addListener(_hearRequest);
    ledgerWaitingRequest.addListener(_hearRequest);
    final now = DateTime.now();
    month = DateTime(now.year, now.month);
    allMonths = widget.viewModel.uiViewPreference(_spanKey) == 'all';
    final place = PageStorage.maybeOf(context)
        ?.readState(context, identifier: _placeKey);
    if (place is _Place) {
      month = place.month;
      filter = place.filter;
      query = searchController.text = place.query;
      searching = query.isNotEmpty;
    }
    // Tabs are built when they are first shown, so a request raised from
    // Home usually arrives before this State exists to hear it.
    if (_takeRequest() case final wanted?) {
      _narrowTo(wanted);
      _remember();
    }
  }

  @override
  void dispose() {
    ledgerCategoryRequest.removeListener(_hearRequest);
    ledgerWaitingRequest.removeListener(_hearRequest);
    searchController.dispose();
    super.dispose();
  }

  LedgerFilter? _takeRequest() {
    final category = ledgerCategoryRequest.value;
    final waiting = ledgerWaitingRequest.value;
    if (category == null && waiting == null) return null;
    ledgerCategoryRequest.value = null;
    ledgerWaitingRequest.value = null;
    return (
      kind: null,
      accountId: waiting?.accountId,
      category: category,
      waiting: waiting != null,
    );
  }

  void _hearRequest() {
    if (!mounted) return;
    if (_takeRequest() case final wanted?) _change(() => _narrowTo(wanted));
  }

  /// What was asked for is a question about the whole ledger; keeping anything
  /// else that was narrowing it would answer a different one.
  void _narrowTo(LedgerFilter wanted) {
    filter = wanted;
    query = '';
    searchController.clear();
    searching = false;
  }

  void _change(VoidCallback change) {
    setState(() {
      _direction = 0;
      change();
    });
    _remember();
  }

  void _remember() => PageStorage.maybeOf(context)?.writeState(context, (
    month: month,
    filter: filter,
    query: query,
  ), identifier: _placeKey);

  /// A search or a filter is a question about the whole ledger, not about one
  /// month, so it drops the month scope rather than quietly hiding matches.
  bool get narrowed => query.isNotEmpty || filter != noFilter;
  bool get scoped => !allMonths && !narrowed;

  @override
  Widget build(BuildContext context) {
    final page = scoped
        ? 'month $month'
        : narrowed
        ? 'matches'
        : 'all';
    return PopScope(
      // Back leaves the search before it leaves the app.
      canPop: !searching,
      onPopInvokedWithResult: (popped, _) {
        if (!popped) _closeSearch();
      },
      child: SafeArea(
        bottom: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _header(context),
            _filters(context),
            Expanded(
              child: AnimatedSwitcher(
                duration: Motion.of(context, Motion.base),
                switchInCurve: Motion.curve,
                switchOutCurve: Curves.easeInCubic,
                layoutBuilder: (current, previous) => Stack(
                  fit: StackFit.expand,
                  children: [...previous, ?current],
                ),
                transitionBuilder: (child, animation) {
                  final arriving = child.key == ValueKey(page);
                  return IgnorePointer(
                    ignoring: !arriving,
                    child: FadeTransition(
                      opacity: CurvedAnimation(
                        parent: animation,
                        curve: const Interval(.35, 1),
                      ),
                      child: SlideTransition(
                        position: Tween(
                          begin: Offset(
                            .16 * _direction * (arriving ? 1 : -1),
                            0,
                          ),
                          end: Offset.zero,
                        ).animate(animation),
                        child: child,
                      ),
                    ),
                  );
                },
                child: KeyedSubtree(
                  key: ValueKey(page),
                  child: _list(context, page),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ---- header ----------------------------------------------------------

  Widget _header(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(
      SpendWiseTheme.gutter,
      10,
      SpendWiseTheme.gutter - 12,
      0,
    ),
    child: Row(
      children: [
        // The search takes the title's place rather than a line of its own.
        Expanded(
          child: AnimatedSwitcher(
            duration: Motion.of(context, Motion.base),
            switchInCurve: Motion.curve,
            switchOutCurve: Curves.easeInCubic,
            transitionBuilder: (child, animation) => FadeTransition(
              opacity: animation,
              child: SlideTransition(
                position: Tween(
                  begin: Offset(
                    child.key == const ValueKey('search') ? .1 : 0,
                    0,
                  ),
                  end: Offset.zero,
                ).animate(animation),
                child: child,
              ),
            ),
            child: searching
                ? _searchField()
                : Row(
                    key: const ValueKey('title'),
                    children: [
                      Expanded(child: _title(context)),
                      if (scoped) ...[
                        _Action(
                          icon: Icons.chevron_left_rounded,
                          tooltip: 'Previous month',
                          onPressed: () => _stepMonth(-1),
                        ),
                        _Action(
                          icon: Icons.chevron_right_rounded,
                          tooltip: 'Next month',
                          onPressed: _atCurrentMonth
                              ? null
                              : () => _stepMonth(1),
                        ),
                      ],
                      _Action(
                        icon: Icons.search_rounded,
                        tooltip: 'Search the ledger',
                        onPressed: () => setState(() => searching = true),
                      ),
                    ],
                  ),
          ),
        ),
        _Action(
          icon: Icons.tune_rounded,
          tooltip: 'Filter the ledger',
          active: filter != noFilter,
          onPressed: _pickFilter,
        ),
      ],
    ),
  );

  Widget _searchField() => TextField(
    key: const ValueKey('search'),
    controller: searchController,
    // Coming back to a search that is already there should not raise the
    // keyboard over it.
    autofocus: query.isEmpty,
    textInputAction: TextInputAction.search,
    onChanged: (value) => _change(() => query = value),
    style: SpendWiseType.row,
    decoration: InputDecoration(
      isDense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
      hintText: 'Name, account or category',
      // It has taken the title's place; it needs no ring to say it is active.
      focusedBorder: const OutlineInputBorder(
        borderRadius: SpendWiseRadius.control,
        borderSide: BorderSide.none,
      ),
      suffixIcon: IconButton(
        onPressed: _closeSearch,
        tooltip: 'Close search',
        icon: const Icon(Icons.close_rounded, size: 18),
      ),
    ),
  );

  Widget _title(BuildContext context) {
    final words = narrowed
        ? 'Every match'
        : allMonths
        ? 'All months'
        : DateFormat(month.year == DateTime.now().year ? 'MMMM' : 'MMMM yyyy')
              .format(month);
    // Shrinks before it is cut: a month with its end missing is not a month.
    final title = FittedBox(
      fit: BoxFit.scaleDown,
      alignment: Alignment.centerLeft,
      child: Row(
        children: [
          Text(words, maxLines: 1, style: SpendWiseType.lead),
          if (!narrowed) ...[
            const SizedBox(width: 3),
            Icon(
              Icons.expand_more_rounded,
              size: 18,
              color: SpendWiseColors.dim,
            ),
          ],
        ],
      ),
    );
    final box = Container(
      height: kMinInteractiveDimension,
      alignment: Alignment.centerLeft,
      child: AnimatedSwitcher(
        duration: Motion.of(context, Motion.quick),
        layoutBuilder: (current, previous) => Stack(
          alignment: Alignment.centerLeft,
          children: [...previous, ?current],
        ),
        child: KeyedSubtree(key: ValueKey(words), child: title),
      ),
    );
    if (narrowed) return Semantics(header: true, child: box);
    return Semantics(
      button: true,
      label: 'Showing $words. Choose a month, or all of them',
      excludeSemantics: true,
      onTap: _pickMonth,
      child: Pressable(onTap: _pickMonth, child: box),
    );
  }

  /// What is narrowing the ledger, each with one tap to stop it.
  Widget _filters(BuildContext context) {
    final account = widget.viewModel.accounts
        .where((item) => item.id == filter.accountId)
        .firstOrNull;
    final active = <(String, LedgerFilter)>[
      if (filter.kind case final kind?)
        (
          kindWords(kind),
          (
            kind: null,
            accountId: filter.accountId,
            category: filter.category,
            waiting: filter.waiting,
          ),
        ),
      if (filter.accountId != null)
        (
          account?.name ?? 'One account',
          (
            kind: filter.kind,
            accountId: null,
            category: filter.category,
            waiting: filter.waiting,
          ),
        ),
      if (filter.category case final category?)
        (
          category,
          (
            kind: filter.kind,
            accountId: filter.accountId,
            category: null,
            waiting: filter.waiting,
          ),
        ),
      if (filter.waiting)
        (
          waitingWords,
          (
            kind: filter.kind,
            accountId: filter.accountId,
            category: filter.category,
            waiting: false,
          ),
        ),
    ];
    return AnimatedSize(
      duration: Motion.of(context, Motion.base),
      curve: Motion.curve,
      alignment: Alignment.topLeft,
      child: active.isEmpty
          ? const SizedBox(width: double.infinity)
          : SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(
                horizontal: SpendWiseTheme.gutter,
              ),
              child: Row(
                children: [
                  for (final (label, without) in active)
                    _FilterChip(
                      key: ValueKey(label),
                      label: label,
                      onDrop: () => _change(() => filter = without),
                    ),
                ],
              ),
            ),
    );
  }

  // ---- list ------------------------------------------------------------

  Widget _list(BuildContext context, String page) {
    final all = widget.viewModel.transactions;
    final visible = all.where((item) {
      if (!scoped) return _matches(item, filter);
      final local = item.occurredAt.toLocal();
      return local.year == month.year && local.month == month.month;
    }).toList()..sort((a, b) => b.occurredAt.compareTo(a.occurredAt));

    final days = <DateTime, List<TransactionViewData>>{};
    for (final item in visible) {
      final local = item.occurredAt.toLocal();
      days
          .putIfAbsent(DateTime(local.year, local.month, local.day), () => [])
          .add(item);
    }
    final flows = _flows(visible);
    final dayList = days.entries.toList();
    final tones = widget.viewModel.tonesFor(
      visible.map((item) => item.category),
    );

    final marks = EntryMarks(widget.viewModel);

    Widget row(TransactionViewData item) => Padding(
      padding: const EdgeInsets.symmetric(horizontal: SpendWiseTheme.gutter),
      child: _row(item, tone: tones.of(item.category), marks: marks),
    );

    return CustomScrollView(
      // One place per question, so a month is where it was left and a new
      // filter starts at its top.
      key: PageStorageKey('ledger $page $filter $query'),
      // Two lists exist while one leaves; they cannot share a controller.
      primary: false,
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      slivers: [
        if (narrowed)
          SliverToBoxAdapter(child: _matchCount(visible, flows))
        else
          SliverToBoxAdapter(
            child: LedgerSummary(
              balances: [
                MoneyViewData(
                  _currentBalance,
                  currency: widget.viewModel.homeCurrency,
                ),
                for (final it in widget.viewModel.balances.skip(1))
                  MoneyViewData(it.available, currency: it.currency),
              ],
              flows: flows,
              review: widget.onOpenReview == null
                  ? null
                  : ReviewChip(
                      count: widget.decisions,
                      onTap: widget.onOpenReview!,
                    ),
            ),
          ),
        if (visible.isEmpty)
          SliverToBoxAdapter(child: _nothing(all.isEmpty))
        // ponytail: a pinned day costs a sliver that is built whether or not
        // it is on screen, so years of ledger scroll with plain headers.
        else if (days.length <= 62)
          for (final MapEntry(key: day, value: rows) in dayList)
            SliverMainAxisGroup(
              slivers: [
                PinnedHeaderSliver(child: _dayHeader(day, rows)),
                SliverList.builder(
                  itemCount: rows.length,
                  itemBuilder: (context, index) => row(rows[index]),
                ),
              ],
            )
        else
          SliverList.builder(
            itemCount: days.length,
            itemBuilder: (context, index) {
              final MapEntry(key: day, value: rows) = dayList[index];
              return Column(
                children: [
                  _dayHeader(day, rows),
                  for (final item in rows) row(item),
                ],
              );
            },
          ),
        SliverToBoxAdapter(
          child: SizedBox(height: SpendWiseTheme.footer(context)),
        ),
      ],
    );
  }

  Widget _matchCount(
    List<TransactionViewData> visible,
    List<CurrencyFlow> flows,
  ) => Padding(
    padding: const EdgeInsets.fromLTRB(
      SpendWiseTheme.gutter,
      6,
      SpendWiseTheme.gutter,
      0,
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Eyebrow(
                '${visible.length} '
                '${visible.length == 1 ? 'match' : 'matches'} '
                'across all months',
              ),
            ),
            TextButton(
              onPressed: () => _change(() {
                query = '';
                filter = noFilter;
                searching = false;
                searchController.clear();
              }),
              // The label ends at the gutter; the box behind it is full size.
              style: TextButton.styleFrom(
                padding: EdgeInsets.zero,
                alignment: Alignment.centerRight,
                minimumSize: const Size.square(kMinInteractiveDimension),
              ),
              child: const Text('Clear'),
            ),
          ],
        ),
        if (visible.isNotEmpty) LedgerFlows(flows: flows, named: _several),
      ],
    ),
  );

  Widget _nothing(bool ledgerEmpty) {
    final before = DateTime(month.year, month.month - 1);
    return RestState(
      headline: ledgerEmpty
          ? 'Nothing recorded yet.'
          : scoped
          ? 'Nothing in ${DateFormat('MMMM').format(month)}.'
          : _allCounted
          ? 'Everything is counted.'
          : 'No transaction matches that.',
      detail: ledgerEmpty
          ? captureIsOff(widget.viewModel)
                ? captureOffDetail
                : 'Bank alerts land here automatically once '
                      'notification access is on. You can also add '
                      'one by hand.'
          : scoped
          ? 'Step back a month, or show every month.'
          : _allCounted
          ? 'Nothing is waiting for you to say what it cost.'
          : 'Try fewer words, or clear the filters.',
      action: ledgerEmpty && captureIsOff(widget.viewModel)
          ? ChooseSourcesButton(viewModel: widget.viewModel)
          : scoped && !ledgerEmpty
          ? OutlinedButton(
              onPressed: () => _stepMonth(-1),
              child: Text('Go to ${DateFormat('MMMM').format(before)}'),
            )
          : null,
    );
  }

  Widget _dayHeader(DateTime day, List<TransactionViewData> rows) {
    final moved = [
      for (final it in widget.viewModel.flowOf(rows))
        MoneyViewData(it.inMinor - it.outMinor, currency: it.currency),
    ];
    return ColoredBox(
      color: SpendWiseColors.bg,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: SpendWiseTheme.gutter),
        child: RegisterDay(
          // Out of the month scope no month is named anywhere else on screen.
          label: DateFormat(scoped ? 'EEE d' : 'EEE d MMM yyyy').format(day),
          total: switch (moved) {
            // A day of one entry is already its own total.
            _ when rows.length == 1 => '',
            // Nothing moved that can be added up yet, which is not nothing.
            [] when rows.any((item) => item.uncounted) => '',
            [] => formatMinor(0, signed: true),
            [final one] => widget.viewModel.wordsFor(one, signed: true),
            _ =>
              moved.map((it) => formatMoney(it, signed: true)).join('\u2003'),
          },
        ),
      ),
    );
  }

  Widget _row(
    TransactionViewData item, {
    required Color tone,
    required EntryMarks marks,
  }) {
    return EntryRow(
      // By name, so that a row keeps its own figures when others leave.
      key: ValueKey(item.id),
      viewModel: widget.viewModel,
      entry: item,
      marks: marks,
      tone: tone,
      meta: item.kind == TransactionKind.transfer
          // Where it left and where it landed.
          ? item.subtitle
          : [
              item.category,
              if (item.accountName.isNotEmpty) item.accountName,
            ].join(' · '),
    );
  }

  // ---- data ------------------------------------------------------------

  bool get _atCurrentMonth {
    final now = DateTime.now();
    return month.year == now.year && month.month == now.month;
  }

  /// What the owner can actually spend right now.
  ///
  /// Money held for somebody else landed in an account and looks exactly like
  /// their own money, so an account total overstates it: a balance is not a
  /// permission to spend. Accounts already takes it off the top for
  /// "Available to spend" (`accounts_screen.dart`), and "Balance now" is the
  /// same idea under a different name -- so it comes off here too. Without
  /// it, one everyday account holding nothing but a relative's 100,000 reads
  /// as 0 on Accounts and 100,000 on the Ledger, about the same money on the
  /// same day.
  ///
  /// It is derived from `uiDebts` rather than from a figure of its own
  /// because `uiDebts` is where Accounts derives it, and a second derivation
  /// of one number is a second chance for two screens to disagree.
  /// `LocalLedger.heldOutstandingMinor()` computes the same total, but it is
  /// not reachable from a view model, so nothing on screen can ask it.
  int get _currentBalance {
    final dashboard = widget.viewModel.dashboard;
    final balance =
        (dashboard.spendableBalance ?? dashboard.netWorth).minorUnits;
    return balance - _heldForOthers;
  }

  /// The money sitting in the everyday accounts that belongs to somebody
  /// else.
  ///
  /// Only what landed in an everyday account. A relative's funds paid
  /// straight into savings are not in this figure to begin with, so taking
  /// them off it would show the owner less of their own money than they
  /// have. A holding whose opening entry reached no account at all is
  /// counted, because the alternative is losing it entirely and a balance
  /// that is too high is the more dangerous of the two mistakes.
  int get _heldForOthers =>
      widget.viewModel.balanceIn(widget.viewModel.homeCurrency).held;

  /// Whether figures here have to say which currency they are in.
  bool get _several => widget.viewModel.currencies.length > 1;

  bool get _allCounted =>
      query.isEmpty &&
      filter.waiting &&
      widget.viewModel.waitingEntries().isEmpty;

  /// In and out, one for each currency.
  List<CurrencyFlow> _flows(List<TransactionViewData> rows) => [
    for (final it in widget.viewModel.flowOf(rows))
      // Everything in one currency, so nothing here says which. A figure in
      // another cannot be shown as though it were in it.
      if (_several || it.currency == widget.viewModel.homeCurrency) it,
  ];

  bool _matches(TransactionViewData item, LedgerFilter by) {
    if (by.kind != null && item.kind != by.kind) return false;
    if (by.waiting && !item.uncounted) return false;
    if (by.category != null && item.category != by.category) return false;
    if (by.accountId != null &&
        item.accountId != by.accountId &&
        item.toAccountId != by.accountId) {
      return false;
    }
    if (query.isEmpty) return true;
    // The codes of an entry with something other than the home currency on it.
    final home = widget.viewModel.homeCurrency;
    final codes = item.amount.currency == home && item.other == null
        ? ''
        : '${item.amount.currency} ${item.other?.currency ?? ''}';
    final haystack =
        '${item.title} ${item.subtitle} ${item.category} ${item.accountName} '
        '$codes ${item.uncounted ? waitingWords : ''}';
    return haystack.toLowerCase().contains(query.toLowerCase());
  }

  // ---- actions ---------------------------------------------------------

  void _stepMonth(int by) => _change(() {
    month = DateTime(month.year, month.month + by);
    _direction = by;
  });

  void _closeSearch() => _change(() {
    searching = false;
    query = '';
    searchController.clear();
  });

  Future<void> _pickMonth() async {
    final first = widget.viewModel.transactions.fold(month, (first, item) {
      final local = item.occurredAt.toLocal();
      final own = DateTime(local.year, local.month);
      return own.isBefore(first) ? own : first;
    });
    final picked = await pickLedgerMonth(
      context,
      current: allMonths ? null : month,
      first: first,
    );
    if (picked == null || !mounted) return;
    _change(() {
      allMonths = picked.month == null;
      if (picked.month case final next?) {
        _direction = next.compareTo(month);
        month = next;
      }
    });
    widget.viewModel.uiSetViewPreference(_spanKey, allMonths ? 'all' : 'month');
  }

  Future<void> _pickFilter() async {
    final picked = await pickLedgerFilter(
      context,
      viewModel: widget.viewModel,
      current: filter,
      count: (by) =>
          widget.viewModel.transactions.where((t) => _matches(t, by)).length,
    );
    if (picked != null && mounted) _change(() => filter = picked);
  }
}

class _Action extends StatelessWidget {
  const _Action({
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.active = false,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;
  final bool active;

  @override
  Widget build(BuildContext context) => IconButton(
    onPressed: onPressed,
    tooltip: tooltip,
    // Packed side by side, where a small target costs the wrong month.
    constraints: const BoxConstraints(
      minWidth: kMinInteractiveDimension,
      minHeight: kMinInteractiveDimension,
    ),
    icon: Icon(
      icon,
      size: 21,
      color: onPressed == null
          ? SpendWiseColors.edge
          : active
          ? SpendWiseColors.fg
          : SpendWiseColors.dim,
    ),
  );
}

/// One thing narrowing the ledger. The whole of it is the way to stop it.
class _FilterChip extends StatelessWidget {
  const _FilterChip({super.key, required this.label, required this.onDrop});

  final String label;
  final VoidCallback onDrop;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: 'Filter: $label. Tap to remove',
    excludeSemantics: true,
    onTap: onDrop,
    child: Pressable(
      onTap: onDrop,
      borderRadius: BorderRadius.circular(24),
      child: Container(
        constraints: const BoxConstraints(minHeight: kMinInteractiveDimension),
        padding: const EdgeInsets.only(right: 8),
        alignment: Alignment.center,
        child: Container(
          padding: const EdgeInsets.fromLTRB(13, 7, 9, 7),
          decoration: ShapeDecoration(
            color: SpendWiseColors.fg.withValues(alpha: .08),
            shape: const StadiumBorder(),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                label,
                style: SpendWiseType.eyebrow.copyWith(
                  color: SpendWiseColors.fg,
                ),
              ),
              const SizedBox(width: 5),
              Icon(Icons.close_rounded, size: 15, color: SpendWiseColors.dim),
            ],
          ),
        ),
      ),
    ),
  );
}
