import 'dart:async';
import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:intl/intl.dart' show DateFormat;

import '../core/now.dart';
import '../core/currency.dart';
import '../core/money.dart';
import '../core/perf.dart';
import '../core/source_label.dart';
import '../data/ledger_exporter.dart';
import '../data/local_ledger.dart';
import '../data/parser_health.dart';
import '../domain/domain.dart' as domain;
import '../features/dashboard/home_savings.dart';
import '../features/dashboard/home_widget_snapshot.dart';
import '../features/shell/spendwise_view_model.dart';
import '../features/subscriptions/reminders.dart';
import '../platform/document_bridge.dart';
import '../platform/notification_bridge.dart';
import '../platform/reminder_bridge.dart';
import '../platform/widget_bridge.dart';
import 'money_words.dart';
import 'palette.dart';
import 'theme.dart';

final class SpendWiseController extends ChangeNotifier
    with WidgetsBindingObserver
    implements
        SpendWiseAdvancedViewModel,
        CategoryLessonSource,
        EntryGuessSource,
        CategoryFiler,
        QuietLedger,
        CaptureHealthSource,
        CurrencySource,
        BackupKeeper,
        BankCheckSource,
        DebtTotalSource {
  SpendWiseController._(this._ledger, this._bridge, this._snapshot);

  @visibleForTesting
  /// [reopen] is what is opened once everything was erased.
  factory SpendWiseController.forTests(
    LocalLedger ledger, {
    Future<LocalLedger> Function()? reopen,
  }) {
    final controller = SpendWiseController._(
      ledger,
      const NotificationBridge(),
      ledger.snapshot(),
    );
    if (reopen != null) controller._reopen = reopen;
    return controller;
  }

  Future<LocalLedger> Function() _reopen = LocalLedger.open;

  LocalLedger _ledger;
  final NotificationBridge _bridge;
  final WidgetBridge _widgetBridge = const WidgetBridge();
  LedgerSnapshot _snapshot;
  // What the Home-screen widget was last told, so a notify that changed
  // nothing it draws -- a scroll position, an unrelated preference -- costs
  // nothing beyond this comparison: no channel call, no waking the widget
  // host, no battery spent redrawing a shape that already matches.
  HomeWidgetSnapshot? _lastPublishedWidgetSnapshot;
  int? _lastPublishedKeepColor;
  int? _lastPublishedSpendColor;
  int? _lastPublishedMineColor;
  bool _notificationAccess = false;
  List<NotificationSource> _nativeSources = const [];
  NotificationIngestionHealth? _ingestionHealth;
  bool _busy = false;
  String? _errorMessage;
  List<AccountViewData>? _accountsCache;
  List<TransactionViewData>? _transactionsCache;
  DashboardViewData? _dashboardCache;
  List<ReviewViewData>? _reviewsCache;
  // Read on every shell rebuild for the Review badge, so it is cached
  // alongside the rest and invalidated by the same reload.
  List<AlertViewData>? _unroutedAlertsCache;
  List<CategoryViewData>? _categoriesCache;
  List<DebtViewData>? _debtsCache;
  Map<String, Map<String, int>>? _runningCache;
  final _bankChecks = <String, BankCheckViewData?>{};
  HomePeriod? _homePeriodCache;

  static Future<SpendWiseController> create() async {
    final ledger = await timedAsync('ledgerOpen', LocalLedger.open);
    final controller = SpendWiseController._(
      ledger,
      const NotificationBridge(),
      ledger.snapshot(),
    );
    // `main.dart` applies this same preference to `SpendWiseColors` right
    // after `create` returns, "before the first frame, so the app never
    // flashes the default" -- but `_publishWidgetSnapshot` below reads
    // those same static colours immediately, not after `main.dart` gets a
    // turn. Applying the palette here first, rather than trusting whatever
    // `SpendWiseColors` already happened to hold, is what keeps a widget's
    // very first picture in the colours the person actually chose instead
    // of the default palette that is only ever true before anyone has
    // looked at their preference; `main.dart`'s own apply call immediately
    // afterwards then just repeats the same value.
    SpendWiseColors.apply(
      SpendWisePalette.byId(controller.viewPreference('palette')),
    );
    // A widget can be sitting on the home screen before the app has ever
    // been opened, and a fresh install's first launch is the only chance it
    // gets to stop being empty without the person also having to touch the
    // ledger. Publishing straight off the snapshot already opened above,
    // rather than waiting for `_refreshPlatform` below, is what makes that
    // one launch enough: `_refreshPlatform`'s notification-bridge calls can
    // throw on a device that is briefly rejecting package queries, and
    // until now that swallowed the widget publish that happened to sit at
    // the end of the same method along with everything else in it.
    controller._publishWidgetSnapshot();
    controller._publishReminders();
    WidgetsBinding.instance.addObserver(controller);
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => unawaited(controller._refreshPlatform()),
    );
    return controller;
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _ledger.close();
    super.dispose();
  }

  /// Every screen that reads this controller learns of a change here -- see
  /// the comment on [setViewPreference] for why that is already the app's
  /// one signal for "something a screen draws is different now". The
  /// Home-screen widget is one more such screen, just one that cannot be
  /// handed a `Listenable` because it runs in another process. Piggybacking
  /// on the same signal, rather than hunting down every call site that
  /// changes a figure or a palette, is what keeps the widget from quietly
  /// going stale the next time a new one is added.
  @override
  void notifyListeners() {
    super.notifyListeners();
    _publishWidgetSnapshot();
    _publishReminders();
  }

  static const _reminders = ReminderBridge();
  String? _lastReminders;

  /// Hands Android the mornings to come, whenever they are not the ones it
  /// was last handed. The same signal as the widget, for the same reason: a
  /// payment, an answer and an erased ledger all come through here.
  void _publishReminders() {
    final list = jsonEncode(remindersFor(this));
    if (list == _lastReminders) return;
    _lastReminders = list;
    unawaited(
      _reminders.publish(list).then((taken) {
        // Tried again with the next change rather than believed.
        if (!taken && _lastReminders == list) _lastReminders = null;
      }),
    );
  }

  /// Sends the widget the one thing it draws: the kept fraction, the saved
  /// fraction the one branching style needs, and the three tones the ribbon
  /// is currently painted in. Never the ledger, never an amount -- see
  /// [WidgetBridge.publish] for exactly what crosses.
  ///
  /// The style itself is read from `home_savings` -- the same preference
  /// Home's own screen reads -- rather than a setting of the widget's own.
  /// A widget with its own picker would let two objects claiming to draw
  /// "this month's shape" disagree about what shape that is, and would need
  /// a stored choice per placed widget rather than one choice the whole app
  /// already keeps; reading Home's is what keeps them the same object.
  ///
  /// [SpendWiseColors] is read directly rather than through this view
  /// model's own interface because the palette was never routed through it
  /// either -- it is process-wide mutable state that every screen already
  /// reads the same way, `main.dart` applies it before the first frame, and
  /// giving the widget a second path to the same colours would be a second
  /// place for them to disagree.
  void _publishWidgetSnapshot() {
    final snapshot = HomeWidgetSnapshot.from(
      homeFigures(this),
      HomeSavingsStyle.fromId(viewPreference('home_savings')),
    );
    // The chosen palette in its graphite form, not the one the app is
    // currently drawing with. A widget sits on the user's wallpaper, not on
    // either of SpendWise's grounds, and SpendWiseHomeWidgetRenderer.kt is
    // built for that -- it outlines every shape with a two-tone keyline so
    // the picture reads on anything behind it. Publishing paper-relit tones
    // because the phone happens to be in light mode would darken that
    // picture for a reason the widget cannot see and cannot answer.
    final published = SpendWiseColors.palette;
    final keepColor = published.keep.toARGB32();
    final spendColor = published.spend.toARGB32();
    final mineColor = published.mine.toARGB32();
    if (snapshot == _lastPublishedWidgetSnapshot &&
        keepColor == _lastPublishedKeepColor &&
        spendColor == _lastPublishedSpendColor &&
        mineColor == _lastPublishedMineColor) {
      return;
    }
    _lastPublishedWidgetSnapshot = snapshot;
    _lastPublishedKeepColor = keepColor;
    _lastPublishedSpendColor = spendColor;
    _lastPublishedMineColor = mineColor;
    unawaited(
      _widgetBridge
          .publish(
            hasData: snapshot.hasData,
            keptFraction: snapshot.keptFraction,
            hasSavedBranch: snapshot.hasSavedBranch,
            savedFraction: snapshot.savedOfKept,
            keepColor: keepColor,
            spendColor: spendColor,
            mineColor: mineColor,
          )
          .catchError(
            // Tests and non-Android hosts have nothing on the other end of
            // this channel -- none of that is a reason to fail whatever
            // change just happened to the ledger.
            (Object _) {},
            test: (error) =>
                error is MissingPluginException || error is PlatformException,
          ),
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) return;
    // Explicit and unconditional, for the same reason `create` publishes
    // before `_refreshPlatform` runs rather than only after it succeeds: a
    // widget added while the app was closed gets its first chance to catch
    // up right here, and that chance should not depend on the notification
    // bridge -- an unrelated system -- happening to answer cleanly on this
    // particular resume.
    _publishWidgetSnapshot();
    _publishReminders();
    _refreshPlatform();
  }

  Future<void> _refreshPlatform() async {
    try {
      _notificationAccess = await _bridge.hasAccess();
      _nativeSources = await _bridge.listSources();
      _ingestionHealth = await _bridge.health();
      _ledger.rememberAndroidSources(
        _nativeSources.map(
          (source) => <String, Object?>{
            'packageName': source.packageName,
            'label': source.label,
            'configured': source.configured,
            'lastObservedAt': source.lastObservedAt?.millisecondsSinceEpoch,
            'iconPng': source.iconPng,
          },
        ),
      );
      await _drainNotificationQueue();
      _reload();
    } on MissingPluginException {
      // Tests and non-Android hosts intentionally have no native listener.
    } on PlatformException {
      // Android can briefly reject package queries while settings changes.
    }
  }

  static const _drainYieldBatchSize = 25;

  Future<void> _drainNotificationQueue() async {
    final queued = await _bridge.peek();
    debugPrint('SpendWiseNotif: drain peeked ${queued.length} queued event(s)');
    final acknowledged = <int>[];
    var ingestedAny = false;
    // Store every notification first and reconcile once at the end.
    // Reconciliation rebuilds the whole ledger, so folding it into each
    // notification made a backlog quadratic and froze the app. Inserts still
    // yield periodically so even the storing pass can't hold the UI isolate
    // for one unbroken stretch.
    for (var start = 0; start < queued.length; start += _drainYieldBatchSize) {
      final chunk = queued.sublist(
        start,
        (start + _drainYieldBatchSize).clamp(0, queued.length),
      );
      final results = _ledger.ingestNotifications(chunk, reconcile: false);
      for (var index = 0; index < chunk.length; index++) {
        if (!results[index]) continue;
        ingestedAny = true;
        final id = (chunk[index]['id'] as num?)?.toInt();
        if (id != null) acknowledged.add(id);
      }
      if (start + _drainYieldBatchSize < queued.length) {
        await Future<void>.delayed(Duration.zero);
      }
    }
    if (ingestedAny) _ledger.reconcilePendingEvidence();
    if (acknowledged.isNotEmpty) await _bridge.acknowledge(acknowledged);
    debugPrint(
      'SpendWiseNotif: drain acknowledged ${acknowledged.length} event(s)',
    );
  }

  void _reload() {
    _snapshot = _ledger.snapshot();
    _accountsCache = null;
    _transactionsCache = null;
    _dashboardCache = null;
    _reviewsCache = null;
    _unroutedAlertsCache = null;
    _categoriesCache = null;
    _debtsCache = null;
    _runningCache = null;
    _bankChecks.clear();
    notifyListeners();
  }

  @override
  bool get onboardingComplete => _snapshot.onboardingComplete;

  @override
  bool get notificationAccessGranted => _notificationAccess;

  @override
  bool get busy => _busy;

  @override
  String? get errorMessage => _errorMessage;

  @override
  bool get demoDataEnabled => _ledger.demoDataEnabled;

  @override
  bool get showSavingsOnHome => _ledger.showSavingsOnHome;

  @override
  List<String> get ownNames => _ledger.ownNames;

  @override
  DeletedAccountViewData? get lastDeletedAccount {
    final account = _ledger.latestArchivedAccount();
    return account == null
        ? null
        : DeletedAccountViewData(id: account.id, name: account.name);
  }

  @override
  List<AccountViewData> get accounts {
    final cached = _accountsCache;
    if (cached != null) return cached;
    final rows = {
      for (final row in _ledger.exportAccounts()) row['id'] as String: row,
    };
    final sources = {for (final source in _ledger.sources()) source.id: source};
    final pockets = _snapshot.accounts
        .where((item) => item.type == domain.AccountType.cash)
        .length;
    return _accountsCache = _snapshot.accounts
        .map((account) {
          final row = rows[account.id] ?? const <String, Object?>{};
          final sourceIds =
              (row['sourceIds'] as List?)?.cast<String>() ?? const [];
          return AccountViewData(
            id: account.id,
            // "Cash" says enough until there are riyals in the other pocket.
            name:
                pockets > 1 &&
                    account.type == domain.AccountType.cash &&
                    account.name == 'Cash'
                ? '${account.currency} Cash'
                : account.name,
            type: account.type.name,
            isIncluded: account.type != domain.AccountType.savings,
            balance: MoneyViewData(
              _snapshot.accountBalanceMinor(account.id),
              currency: account.currency,
            ),
            currency: account.currency,
            institution: row['institution'] as String? ?? '',
            suffix: row['suffix'] as String? ?? '',
            sources: sourceIds
                .map((id) => sources[id])
                .whereType<StoredSource>()
                .map(
                  (source) => AccountSourceViewData(
                    id: source.id,
                    label: source.displayName,
                    packageName: source.packageName ?? '',
                    kind: source.kind,
                  ),
                )
                .toList(growable: false),
          );
        })
        .toList(growable: false);
  }

  bool _isSavings(String? id) => _snapshot.accounts
      .where((item) => item.id == id)
      .any((item) => item.type == domain.AccountType.savings);

  String _accountName(String? id) =>
      accounts
          .where((item) => item.id == id)
          .map((item) => item.name)
          .firstOrNull ??
      'Unassigned';

  Map<String, Map<String, int>> get _running =>
      _runningCache ??= _snapshot.accountRunningBalances();

  @override
  BankCheckViewData? bankCheck(String accountId) =>
      _bankChecks.putIfAbsent(accountId, () {
        final check = _ledger.checkAgainstBank(
          accountId,
          ledger: _snapshot,
          running: _running,
        );
        if (check == null) return null;
        final currency = _snapshot.currencies[accountId]!;
        final entries = {for (final item in transactions) item.id: item};
        final gap = check.gap;
        return (
          at: check.last.at.toLocal(),
          said: MoneyViewData(check.last.saidMinor, currency: currency),
          gap: gap == null
              ? null
              : (
                  missing: MoneyViewData(gap.missingMinor, currency: currency),
                  before: entries[gap.before.entryId]!,
                  after: entries[gap.after.entryId]!,
                ),
        );
      });

  @override
  List<TransactionViewData> get transactions {
    final cached = _transactionsCache;
    if (cached != null) return cached;
    final categories = _ledger.transactionCategories();
    // Walked once for the whole ledger rather than per row: the walk is over
    // every entry there is, and doing it inside the map would make drawing a
    // list quadratic in the size of somebody's history.
    final running = _running;
    return _transactionsCache = _snapshot.transactions
        .map((item) {
          final kind = switch (item.kind) {
            domain.TransactionKind.expense => TransactionKind.expense,
            domain.TransactionKind.income => TransactionKind.income,
            domain.TransactionKind.transfer => TransactionKind.transfer,
          };
          final accountLabel = item.kind == domain.TransactionKind.transfer
              ? '${_accountName(item.fromAccountId)} → ${_accountName(item.toAccountId)}'
              : _accountName(item.accountId);
          final evidence = _ledger.evidenceForTransaction(item.id);
          final transactionKind = item.kind;
          final asks = _snapshot.asks(item);
          String keeps(String? id) =>
              _snapshot.currencies[id] ?? _snapshot.homeCurrency;
          final own =
              item.amountIn(keeps(item.fromAccountId ?? item.accountId)) ??
              item.amount;
          final other = own == item.amount ? item.other : item.amount;
          final between =
              item.kind == domain.TransactionKind.transfer &&
                  item.fromAccountId != null &&
                  item.toAccountId != null &&
                  keeps(item.fromAccountId) != keeps(item.toAccountId)
              ? (from: keeps(item.fromAccountId), to: keeps(item.toAccountId))
              : null;
          return TransactionViewData(
            id: item.id,
            title: item.description?.trim().isNotEmpty == true
                ? item.description!.trim()
                : switch (item.kind) {
                    domain.TransactionKind.expense => 'Payment',
                    domain.TransactionKind.income => 'Money received',
                    // Moving money to yourself is not one event. Putting it
                    // into savings is a decision worth seeing in the register;
                    // taking it back out is a different decision again, and
                    // "Account transfer" hid both behind one word.
                    domain.TransactionKind.transfer =>
                      between != null
                          ? 'Exchange'
                          : _isSavings(item.toAccountId)
                          ? 'Moved into savings'
                          : _isSavings(item.fromAccountId)
                          ? 'Taken out of savings'
                          : 'Account transfer',
                  },
            subtitle: accountLabel,
            amount: MoneyViewData(
              item.kind == domain.TransactionKind.expense
                  ? -own.minorUnits.abs()
                  : own.minorUnits.abs(),
              currency: own.currency,
            ),
            other: other == null
                ? null
                : MoneyViewData(
                    other.minorUnits.abs(),
                    currency: other.currency,
                  ),
            asks: asks,
            between: between,
            kind: kind,
            occurredAt: item.occurredAt.toLocal(),
            category:
                categories[item.id] ??
                (item.kind == domain.TransactionKind.transfer
                    ? 'Transfer'
                    : 'Other'),
            accountName: accountLabel,
            note: item.note ?? '',
            accountId: item.kind == domain.TransactionKind.transfer
                ? item.fromAccountId
                : item.accountId,
            toAccountId: item.toAccountId,
            evidenceCount: evidence.isEmpty
                ? item.evidenceIds.length
                : evidence.length,
            evidence: evidence.indexed
                .map((entry) {
                  final index = entry.$1;
                  final item = entry.$2;
                  return EvidenceViewData(
                    id: item.id,
                    sourceLabel: _appLabel(item.sourceKind, item.sourceName),
                    packageName: item.sourceKind,
                    observedAt: item.observedAt.toLocal(),
                    state: item.parserId.isEmpty
                        ? EvidenceState.unparsed
                        : transactionKind == domain.TransactionKind.transfer
                        ? EvidenceState.matched
                        : index == 0
                        ? EvidenceState.accepted
                        : EvidenceState.duplicate,
                    title: item.rawTitle ?? '',
                    body: item.rawBody,
                    parserId: item.parserId,
                    confidence: item.confidence / 100,
                    reasons: item.reasonCodes,
                  );
                })
                .toList(growable: false),
            isReviewed: !item.needsReview,
            isLocked: item.locked,
            debtId: item.debtId,
            uncounted: asks != null,
            balances: [
              for (final entry
                  in (running[item.id] ?? const <String, int>{}).entries)
                AccountBalanceChange(
                  accountId: entry.key,
                  accountName: _accountName(entry.key),
                  currency: keeps(entry.key),
                  // The walk stores where each account landed. What it held
                  // before is that, less what this entry did to it -- so the
                  // two figures cannot disagree with each other or with the
                  // amount printed between them.
                  beforeMinor:
                      entry.value - (_snapshot.effectOn(item, entry.key) ?? 0),
                  afterMinor: entry.value,
                ),
            ],
          );
        })
        .toList(growable: false);
  }

  /// What was spent per category over an arbitrary window.
  ///
  /// Home needs this for the window it resolves itself, not the one the
  /// dashboard cache happens to hold. Those two come apart whenever the
  /// clock crosses a period boundary with the app open -- every midnight on
  /// a rolling seven- or thirty-day window -- and the breakdown then
  /// described a different stretch of time than the shape directly above it.
  @override
  List<CategorySpendViewData> categorySpendingIn({
    required DateTime from,
    required DateTime to,
  }) => categorySpendingOf(_snapshot.homeCurrency, from: from, to: to);

  @override
  List<CategorySpendViewData> categorySpendingOf(
    String currency, {
    required DateTime from,
    required DateTime to,
  }) {
    final totals = _ledger.spendingByCategory(
      from: from,
      to: to,
      currency: currency,
    );
    final largest = totals.values.fold<int>(0, (a, b) => a > b ? a : b);
    return [
      for (final entry in totals.entries)
        CategorySpendViewData(
          category: entry.key,
          amount: MoneyViewData(entry.value, currency: currency),
          fraction: largest == 0 ? 0 : entry.value / largest,
        ),
    ];
  }

  @override
  DashboardViewData get dashboard {
    final cached = _dashboardCache;
    if (cached != null) return cached;
    final now = clockNow();
    final (from, to) = homePeriod.resolve(now);
    final home = _snapshot.homeCurrency;
    MoneyViewData money(int minor) => MoneyViewData(minor, currency: home);
    var income = 0, spending = 0;
    for (final item in transactions) {
      if (!item.countsIn(home)) continue;
      final local = item.occurredAt;
      if (local.isBefore(from) || !local.isBefore(to)) continue;
      // Money lent out is still yours and money borrowed is not: neither
      // belongs in the month's income or spending. They get their own line.
      if (item.debtId != null) continue;
      final amount = item.amount.minorUnits.abs();
      if (item.kind == TransactionKind.income) income += amount;
      if (item.kind == TransactionKind.expense) spending += amount;
    }
    final change = income == 0
        ? (spending == 0 ? 0.0 : -100.0)
        : ((income - spending) / income) * 100;
    return _dashboardCache = DashboardViewData(
      netWorth: money(_snapshot.netWorthMinor),
      spendableBalance: money(_snapshot.spendableBalanceMinor),
      savingsBalance: money(_snapshot.savingsBalanceMinor),
      incomeThisMonth: money(income),
      spendingThisMonth: money(spending),
      monthlyChangePercent: change,
      netCashFlow: money(income - spending),
      categorySpending: categorySpendingOf(home, from: from, to: to),
      recentTransfers: transactions
          .where((item) => item.kind == TransactionKind.transfer)
          .take(5)
          .toList(growable: false),
    );
  }

  @override
  List<ReviewViewData> get reviews => _reviewsCache ??= [
    ...transactions
        .where((item) => !item.isReviewed)
        .map(
          (item) => ReviewViewData(
            id: item.id,
            reason: item.kind == TransactionKind.transfer
                ? ReviewReason.possibleTransfer
                : ReviewReason.lowConfidence,
            title: 'Review this transaction',
            description: 'The evidence was parsed, but SpendWise needs your confirmation before locking this result.',
            transactions: [item],
          ),
        ),
    // Grouped per app: a single "N observations need setup" total gave no
    // clue which app to fix, so the whole pile stayed untouched.
    for (final source in _ledger.unparsedBySource()) _unparsedReview(source),
  ];

  /// One "we could not read these" question, named after the app a person
  /// would recognise rather than the package id the database happened to
  /// store.
  ReviewViewData _unparsedReview(UnparsedSourceSummary source) {
    final app = _appLabel(source.packageName, source.displayName);
    return ReviewViewData(
      id: '$_unparsedPrefix${source.packageName ?? ''}',
      reason: ReviewReason.parseFailed,
      title:
          '${source.count} unread alert${source.count == 1 ? '' : 's'} from $app',
      description: source.needsAccount
          ? 'These are not linked to an account yet, so nothing from $app reaches your ledger.'
          : '${source.reason ?? 'SpendWise could not read these as transactions.'} If $app does not send payment alerts, dismiss them.',
      transactions: const [],
    );
  }

  @override
  List<SourceViewData> get sources => _nativeSources
      .map(
        (item) => SourceViewData(
          packageName: item.packageName,
          label: item.label,
          enabled: item.configured,
          lastSeenAt: item.lastObservedAt?.toLocal(),
          observationCount: item.observationCount,
          iconPng: item.iconPng,
          health: !item.configured
              ? SourceHealth.idle
              : !_notificationAccess
              ? SourceHealth.permissionRequired
              : !item.installed || !item.enabled
              ? SourceHealth.error
              : item.listenerConnected
              ? SourceHealth.healthy
              : SourceHealth.idle,
          statusDetail: !item.configured
              ? 'Disabled — no notifications captured'
              : !_notificationAccess
              ? 'Notification access required'
              : !item.installed
              ? 'App is no longer installed'
              : '${item.observationCount} captured · ${_ingestionHealth?.pendingCount ?? 0} pending${(_ingestionHealth?.evictedCount ?? 0) > 0 ? ' · ${_ingestionHealth!.evictedCount} queue evicted' : ''}',
        ),
      )
      .toList(growable: false);

  @override
  Future<void> completeOnboarding() async {
    _ledger.completeOnboarding();
    _reload();
  }

  @override
  CaptureHealth? get captureHealth => switch (_ingestionHealth) {
    final it? => (connected: it.listenerConnected, lastAlert: it.lastCaptureAt),
    _ => null,
  };

  @override
  Future<void> checkCapture() async {
    final before = (captureHealth, _notificationAccess);
    try {
      _notificationAccess = await _bridge.hasAccess();
      _ingestionHealth = await _bridge.health();
    } on MissingPluginException {
      return;
    } on PlatformException {
      return;
    }
    if (before != (captureHealth, _notificationAccess)) notifyListeners();
  }

  @override
  Future<void> requestNotificationAccess() => _bridge.openAccessSettings();

  @override
  Future<void> setSourceEnabled(String packageName, bool enabled) async {
    await _bridge.setSourceEnabled(packageName, enabled);
    await _refreshPlatform();
  }

  @override
  Future<NotificationTrayScanViewData> scanNotificationTray() async {
    _busy = true;
    _errorMessage = null;
    notifyListeners();
    try {
      final result = await _bridge.scanCurrentTray();
      if (result.status == NotificationTrayScanStatus.completed) {
        await _drainNotificationQueue();
        _ingestionHealth = await _bridge.health();
        _nativeSources = await _bridge.listSources();
      }
      _notificationAccess = await _bridge.hasAccess();
      return NotificationTrayScanViewData(
        status: switch (result.status) {
          NotificationTrayScanStatus.completed =>
            NotificationTrayScanViewStatus.completed,
          NotificationTrayScanStatus.accessRequired =>
            NotificationTrayScanViewStatus.accessRequired,
          NotificationTrayScanStatus.listenerUnavailable =>
            NotificationTrayScanViewStatus.listenerUnavailable,
        },
        activeCount: result.activeCount,
        eligibleCount: result.eligibleCount,
        queuedCount: result.queuedCount,
        duplicateCount: result.duplicateCount,
        failedCount: result.failedCount,
      );
    } catch (error) {
      _errorMessage = error.toString().replaceFirst('PlatformException: ', '');
      rethrow;
    } finally {
      _busy = false;
      _reload();
    }
  }

  @override
  Future<void> addAccount(
    String name,
    String type,
    MoneyViewData openingBalance,
  ) async {
    final accountType = switch (type.toLowerCase()) {
      String value when value.contains('saving') => domain.AccountType.savings,
      String value when value.contains('wallet') => domain.AccountType.wallet,
      String value when value.contains('cash') => domain.AccountType.cash,
      String value when value.contains('card') => domain.AccountType.card,
      _ => domain.AccountType.bank,
    };
    _ledger.addAccount(
      name: name,
      type: accountType,
      currency: _offered(openingBalance.currency),
      openingBalanceMinor: openingBalance.minorUnits,
    );
    _reload();
  }

  /// An account opens in one of the currencies on offer or not at all.
  static String _offered(String currency) {
    final code = currency.toUpperCase();
    if (ledgerCurrencies.contains(code)) return code;
    throw FormatException(
      'SpendWise keeps accounts in ${ledgerCurrencies.join(', ')} for now.',
    );
  }

  @override
  Future<void> addDetailedAccount(
    AccountCreationDraft draft,
  ) => _runBusy(() async {
    final currency = _offered(draft.currency);
    final accountType = switch (draft.type.toLowerCase()) {
      String value when value.contains('saving') => domain.AccountType.savings,
      String value when value.contains('wallet') => domain.AccountType.wallet,
      String value when value.contains('cash') => domain.AccountType.cash,
      String value when value.contains('card') => domain.AccountType.card,
      _ => domain.AccountType.bank,
    };
    final storedSources = _ledger.sources();
    final sourceIds = storedSources
        .where(
          (source) =>
              source.packageName != null &&
              draft.sourcePackages.contains(source.packageName),
        )
        .map((source) => source.id)
        .toList();
    final sender = draft.smsSenderPattern.trim();
    if (sender.isNotEmpty) {
      final messages = storedSources.where(
        (source) =>
            source.packageName != null &&
            draft.sourcePackages.contains(source.packageName) &&
            (source.packageName!.contains('messaging') ||
                source.packageName!.contains('messages')),
      );
      for (final source in messages) {
        sourceIds.add(
          _ledger.addSmsSenderSource(
            packageName: source.packageName!,
            senderPattern: sender,
            displayName:
                '${draft.institution.trim().isEmpty ? draft.name : draft.institution.trim()} SMS',
            institutionName: draft.institution.trim().isEmpty
                ? null
                : draft.institution.trim(),
          ),
        );
        sourceIds.remove(source.id);
      }
    }
    _ledger.addAccount(
      name: draft.name,
      type: accountType,
      currency: currency,
      institutionName: draft.institution.trim().isEmpty
          ? null
          : draft.institution.trim(),
      accountSuffix: draft.suffix.trim().isEmpty ? null : draft.suffix.trim(),
      openingBalanceMinor: draft.openingBalance.minorUnits,
      sourceIds: sourceIds,
    );
  });

  @override
  Future<void> updateDetailedAccount(String id, AccountUpdateDraft draft) =>
      _runBusy(() async {
        if (draft.name.trim().isEmpty) {
          throw const FormatException('Enter an account name.');
        }
        _ledger.updateAccount(
          id: id,
          name: draft.name,
          type: switch (draft.type.toLowerCase()) {
            String value when value.contains('saving') =>
              domain.AccountType.savings,
            String value when value.contains('wallet') =>
              domain.AccountType.wallet,
            String value when value.contains('cash') => domain.AccountType.cash,
            String value when value.contains('card') => domain.AccountType.card,
            _ => domain.AccountType.bank,
          },
          institutionName: draft.institution.trim().isEmpty
              ? null
              : draft.institution,
          accountSuffix: draft.suffix.trim().isEmpty ? null : draft.suffix,
        );
        final attached = _ledger.sources(accountId: id);
        final attachedPackages = attached
            .map((source) => source.packageName)
            .whereType<String>()
            .toSet();
        final all = _ledger.sources();
        for (final source in attached) {
          if (source.packageName != null &&
              !draft.sourcePackages.contains(source.packageName)) {
            _ledger.detachSource(accountId: id, sourceId: source.id);
          }
        }
        // Only newly-checked sources need attaching (which reparses that
        // source's history and rebuilds the ledger) -- re-attaching sources
        // that were already selected is a costly no-op that made every save
        // feel slow, even when nothing about the sources actually changed.
        for (final source in all) {
          if (source.packageName != null &&
              draft.sourcePackages.contains(source.packageName) &&
              !attachedPackages.contains(source.packageName)) {
            _ledger.attachSource(accountId: id, sourceId: source.id);
          }
        }
      });

  @override
  Future<void> setAccountCurrentBalance(String id, MoneyViewData balance) =>
      _runBusy(() async {
        final account = accounts.where((item) => item.id == id).firstOrNull;
        if (account == null) throw StateError('Account was not found.');
        if (balance.currency != account.currency) {
          throw const FormatException(
            'Balance currency must match the account.',
          );
        }
        _ledger.setAccountCurrentBalance(
          id: id,
          currentBalanceMinor: account.balance.minorUnits,
          targetBalanceMinor: balance.minorUnits,
        );
      });

  @override
  Future<void> archiveAccount(String id) => _runBusy(() async {
    _ledger.archiveAccount(id);
  });

  @override
  Future<void> restoreAccount(String id) => _runBusy(() async {
    _ledger.restoreAccount(id);
  });

  @override
  String? guessCategory(String name, TransactionKind kind) {
    final found = _ledger.categoryName(
      _ledger
          .classifyDescription(text: name, kind: _domainKind(kind))
          .categoryId,
    );
    final fits = categories.any((it) => it.name == found && it.suits(kind));
    return found == 'Other' || !fits ? null : found;
  }

  @override
  MessageReading readMessage(String text) {
    final read = _ledger.readMessage(text);
    final found = read.candidate;
    final at = domain.readWrittenDate(text, DateTime.now());
    if (found == null) return MessageReading(at: at);
    final currency = found.amount.currency;
    final keeping = accounts.where((it) => it.currency == currency);
    final pocket = keeping.where((it) => it.isCash).firstOrNull?.id;
    final from =
        read.accountId ??
        (keeping.any((it) => it.id == accounts.first.id)
            // Nothing to say about it: the usual one will do.
            ? null
            : keeping.firstOrNull?.id);
    final drawn =
        found.type == domain.CandidateType.cashWithdrawal &&
        pocket != null &&
        from != null &&
        from != pocket;
    return MessageReading(
      kind: drawn
          ? TransactionKind.transfer
          : found.direction == domain.EntryDirection.debit
          ? TransactionKind.expense
          : TransactionKind.income,
      saysWhichWay: read.saysWhichWay,
      amount: MoneyViewData(found.amount.minorUnits.abs(), currency: currency),
      name: domain.NotificationParser.readableName(found.counterparty),
      accountId: from,
      toAccountId: drawn ? pocket : null,
      at: at,
    );
  }

  static domain.TransactionKind _domainKind(TransactionKind kind) =>
      domain.TransactionKind.values.byName(kind.name);

  @override
  Future<void> saveManualTransaction(ManualTransactionDraft draft) async {
    final kind = _domainKind(draft.kind);
    _ledger.addManualTransaction(
      kind: kind,
      amountMinor: draft.amount.minorUnits.abs(),
      currency: draft.amount.currency,
      occurredAt: draft.occurredAt,
      accountId: kind == domain.TransactionKind.transfer
          ? null
          : draft.accountId,
      fromAccountId: kind == domain.TransactionKind.transfer
          ? draft.accountId
          : null,
      toAccountId: kind == domain.TransactionKind.transfer
          ? draft.toAccountId
          : null,
      description: draft.title,
      note: draft.note,
      categoryId: _categoryId(draft.category),
    );
    _reload();
  }

  @override
  Future<void> deleteTransaction(String id) async {
    _ledger.deleteTransaction(id);
    _reload();
  }

  @override
  VoidCallback deleteQuietly(String id) {
    _ledger.deleteTransaction(id);
    return _reload;
  }

  @override
  Object get book => _ledger.book;

  @override
  void keepQuietly(String key, String value, {required Object book}) {
    // Somebody who has just erased everything is not to find any of it kept.
    if (!identical(book, _ledger.book) || !onboardingComplete) return;
    if (_ledger.viewPreference(key) != value) {
      _ledger.setViewPreference(key, value);
    }
  }

  @override
  Future<void> restoreTransaction(String id) async {
    _ledger.restoreTransaction(id);
    _reload();
  }

  static const _unparsedPrefix = 'unparsed:';

  /// Real app names for everything Android currently reports, so Review can
  /// name the app instead of quoting its package id.
  Map<String, String> get _installedLabels => {
    for (final source in _nativeSources) source.packageName: source.label,
  };

  String _appLabel(String? packageName, String stored) => sourceLabel(
    packageName: packageName,
    stored: stored,
    installedLabels: _installedLabels,
  );

  @override
  Future<void> resolveReview(String id, {required bool merge}) async {
    if (id == 'unparsed') {
      _ledger.dismissUnparsed();
    } else if (id.startsWith(_unparsedPrefix)) {
      final package = id.substring(_unparsedPrefix.length);
      _ledger.dismissUnparsed(packageName: package.isEmpty ? null : package);
    } else {
      _ledger.confirmTransaction(id);
    }
    _reload();
  }

  String? _categoryId(String name) => _ledger
      .categories()
      .where((item) => item.name.toLowerCase() == name.toLowerCase())
      .map((item) => item.id)
      .firstOrNull;

  Future<void> _runBusy(Future<void> Function() operation) async {
    _busy = true;
    _errorMessage = null;
    notifyListeners();
    try {
      await operation();
    } catch (error) {
      _errorMessage = error.toString().replaceFirst('FormatException: ', '');
      rethrow;
    } finally {
      _busy = false;
      _reload();
    }
  }

  @override
  Future<void> correctTransaction(
    String id,
    TransactionCorrectionDraft draft,
  ) => _runBusy(() async {
    final current = _snapshot.transactions.where((item) => item.id == id).first;
    final kind = switch (draft.kind) {
      TransactionKind.expense => domain.TransactionKind.expense,
      TransactionKind.income => domain.TransactionKind.income,
      TransactionKind.transfer => domain.TransactionKind.transfer,
    };
    final payee = draft.payee?.trim();
    final renamed =
        payee != null && payee.isNotEmpty && payee != current.description;
    _ledger.updateTransaction(
      id: id,
      kind: kind,
      payeeAuthored: renamed,
      rememberCategory: draft.rememberPayeeCategory,
      description: renamed ? payee : (current.description ?? current.kind.name),
      occurredAt: draft.occurredAt ?? current.occurredAt,
      amountMinor: draft.amountMinor ?? current.amount.minorUnits,
      currency: draft.currency ?? current.amount.currency,
      accountId: kind == domain.TransactionKind.transfer
          ? null
          : draft.accountId,
      fromAccountId: kind == domain.TransactionKind.transfer
          ? draft.accountId
          : null,
      toAccountId: kind == domain.TransactionKind.transfer
          ? draft.toAccountId
          : null,
      categoryId: _categoryId(draft.category),
    );
  });
  @override
  void dismissError() {
    if (_errorMessage == null) return;
    _errorMessage = null;
    notifyListeners();
  }

  @override
  Future<void> exportLedger(ExportRequest request) => _runBusy(() async {
    final kinds = request.kinds
        .map(
          (kind) => switch (kind) {
            TransactionKind.expense => domain.TransactionKind.expense,
            TransactionKind.income => domain.TransactionKind.income,
            TransactionKind.transfer => domain.TransactionKind.transfer,
          },
        )
        .toSet();
    final categoryIds = _ledger
        .categories()
        .where((item) => request.categories.contains(item.name))
        .map((item) => item.id)
        .toSet();
    final filter = LedgerExportFilter(
      from: request.from,
      to: request.to?.add(const Duration(days: 1)),
      accountIds: request.accountIds,
      kinds: kinds,
      categoryIds: categoryIds,
      includeEvidence: request.includeEvidence,
    );
    final exporter = LedgerExporter(_ledger);
    final isJson = request.format == ExportFormat.json;
    final result = await FilePicker.platform.saveFile(
      dialogTitle: 'Export plaintext SpendWise data',
      fileName: isJson ? 'spendwise-export.json' : 'spendwise-ledger.csv',
      type: FileType.custom,
      allowedExtensions: [isJson ? 'json' : 'csv'],
      bytes: isJson ? exporter.json(filter) : exporter.csv(filter),
    );
    if (result == null) throw const ExportCancelledException();
  });

  @override
  Future<void> setDemoDataEnabled(bool enabled) => _runBusy(() async {
    enabled ? _ledger.seedDemoData() : _ledger.removeDemoData();
  });

  @override
  Future<void> setShowSavingsOnHome(bool enabled) => _runBusy(() async {
    _ledger.setShowSavingsOnHome(enabled);
  });

  @override
  Future<void> setOwnNames(List<String> names) => _runBusy(() async {
    _ledger.setOwnNames(names);
    // Reconciliation is the only thing that reads these, and it runs on
    // ingest -- so without this, naming yourself changed nothing until the
    // next bank alert happened to arrive, and the setting looked broken
    // because for the whole gap it was. Everything already resolved by hand
    // stays as the user left it; that is what `locked` is for.
    _ledger.reconcilePendingEvidence();
  });

  /// One Review rule, applied to every alert it covers, with a single
  /// reconciliation pass at the end. The old screen ran one round-trip per
  /// item, which is why clearing an inbox of six felt like work.
  @override
  Map<String, String> unresolvedAlertStatuses(String? packageName) =>
      _ledger.unresolvedAlertStatuses(
        packageName: packageName == null || packageName.isEmpty
            ? null
            : packageName,
      );

  @override
  Future<void> restoreAlerts(Map<String, String> statuses) =>
      _runBusy(() async => _ledger.restoreAlertStatuses(statuses));

  @override
  Future<void> applyReviewDecision(ReviewDecision decision) =>
      _runBusy(() async {
        switch (decision.kind) {
          case ReviewDecisionKind.confirm:
            _ledger.confirmTransactions(decision.transactionIds);
          case ReviewDecisionKind.settleLoan:
            final debtId = decision.debtId;
            if (debtId == null) {
              throw ArgumentError('Settling needs a loan');
            }
            // Each entry goes onto the loan for its own full amount. The
            // ledger takes an entry out of the month by its debt_id and
            // nothing else, so recording a smaller figure than the entry
            // carries would still exclude the whole of it.
            for (final id in decision.transactionIds) {
              final entry = _snapshot.transactions
                  .where((item) => item.id == id)
                  .firstOrNull;
              if (entry == null) continue;
              _settle(debtId, id);
            }
          case ReviewDecisionKind.categorize:
            _ledger.categorizeTransactions(
              decision.transactionIds,
              _categoryId(decision.category ?? ''),
            );
          case ReviewDecisionKind.route:
            final accountId = decision.accountId;
            if (accountId == null) {
              throw ArgumentError('Routing needs an account');
            }
            _ledger.routeTransactions(decision.transactionIds, accountId);
          case ReviewDecisionKind.redirect:
            _ledger.redirectTransactions(
              decision.transactionIds,
              expense: decision.expense,
            );
          case ReviewDecisionKind.routeAlerts:
            final target = decision.accountId;
            if (target == null) {
              throw ArgumentError('Routing needs an account');
            }
            // The rule names an app, and only some of its stuck alerts are
            // known by id here. Widening an empty list the way filing and
            // dropping already do keeps all three answers covering exactly
            // the same alerts -- otherwise "attach them" would quietly settle
            // fewer than the count printed above the button.
            final routing = decision.packageName;
            final alertIds = decision.alertIds.isNotEmpty
                ? decision.alertIds
                : _ledger
                      .alerts(
                        packageName: routing == null || routing.isEmpty
                            ? null
                            : routing,
                      )
                      .map((alert) => alert.id)
                      .toList(growable: false);
            _ledger.routeAlerts(alertIds, target);
          case ReviewDecisionKind.fileAlerts:
            // The rule names an app, not a list of ids -- the same way
            // dismissing does, so both answers cover exactly the same alerts.
            final source = decision.packageName;
            final ids = decision.alertIds.isNotEmpty
                ? decision.alertIds
                : _ledger
                      .alerts(
                        packageName: source == null || source.isEmpty
                            ? null
                            : source,
                      )
                      .map((alert) => alert.id)
                      .toList(growable: false);
            _ledger.fileAlerts(
              ids,
              direction: decision.expense
                  ? domain.EntryDirection.debit
                  : domain.EntryDirection.credit,
              accountId: decision.accountId,
            );
          case ReviewDecisionKind.dismissSource:
            final package = decision.packageName;
            _ledger.dismissUnparsed(
              packageName: package == null || package.isEmpty ? null : package,
            );
        }
      });

  @override
  List<AlertViewData> alerts({
    String? packageName,
    bool onlyUnresolved = true,
  }) => _ledger
      .alerts(packageName: packageName, onlyUnresolved: onlyUnresolved)
      .map(_alertView)
      .toList(growable: false);

  @override
  List<AlertViewData> get unroutedAlerts => _unroutedAlertsCache ??= _ledger
      .unroutedAlerts()
      .map(_alertView)
      .toList(growable: false);

  /// Not cached: opened rarely, and a page-stale answer to "what did you
  /// skip" would be worse than no answer.
  @override
  List<AlertViewData> skippedAlerts({String? packageName}) => _ledger
      .skippedAlerts(packageName: packageName)
      .map(_alertView)
      .toList(growable: false);

  @override
  bool isSharedSource(String packageName) =>
      _ledger.isSharedSource(packageName);

  @override
  ParserHealth parserHealth() => _ledger.parserHealth();

  @override
  CategoryLesson? takeCategoryLesson() => _ledger.takeCategoryLesson();

  @override
  Future<({int filed, Undo undo})> fileEntries(
    Iterable<String> ids,
    String category, {
    bool learn = false,
  }) async {
    var filed = 0;
    final undo = await _undoable(() {
      final id = _categoryId(category);
      if (id == null) throw FormatException('No category called $category.');
      final done = _ledger.fileTransactions(ids, id, learn: learn);
      filed = done.filed;
      return done.undo;
    });
    return (filed: filed, undo: undo);
  }

  @override
  bool filesItself(String merchant) => _ledger.filesItself(merchant);

  @override
  void forgetCategoryRule(String merchant) {
    _ledger.forgetCategoryRule(merchant);
    _reload();
  }

  /// Not static: naming an app needs the live Android labels, and an alert
  /// that skips that step reaches Review as "com.google.android.apps.messaging",
  /// which reads as a question about somebody else's phone. The transaction
  /// path has always normalised; this one quietly did not.
  AlertViewData _alertView(StoredAlert alert) => AlertViewData(
    id: alert.id,
    observedAt: alert.observedAt.toLocal(),
    title: alert.title,
    body: alert.body,
    sourceLabel: _appLabel(alert.packageName, alert.sourceLabel),
    packageName: alert.packageName,
    status: alert.status,
    reason: alert.reason,
    accountName: alert.accountName,
  );

  @override
  List<DebtViewData> get debts {
    final cached = _debtsCache;
    if (cached != null) return cached;
    // Where each loan's money landed, read once rather than per debt: the
    // ledger can hold thousands of entries and this runs on the UI isolate.
    final accountOf = <String, String?>{
      for (final item in _snapshot.transactions) item.id: item.accountId,
    };
    final names = {for (final item in accounts) item.id: item.name};
    final moves = _ledger.debtMoves();
    return _debtsCache = _ledger
        .debts()
        .map(
          (item) => DebtViewData(
            id: item.id,
            kind: item.kind,
            counterparty: item.counterparty,
            principal: MoneyViewData(
              item.principalMinor,
              currency: item.currency,
            ),
            settled: MoneyViewData(item.settledMinor, currency: item.currency),
            settledByHand: MoneyViewData(
              item.settledByHandMinor,
              currency: item.currency,
            ),
            outstanding: MoneyViewData(
              item.outstandingMinor,
              currency: item.currency,
            ),
            openedAt: item.openedAt.toLocal(),
            isSettled: item.isSettled,
            accountId: accountOf[item.openingTransactionId],
            note: item.note,
            closedAt: item.closedAt?.toLocal(),
            isTotal: item.isTotal,
            handNet: MoneyViewData(item.handNetMinor, currency: item.currency),
            moves: [
              for (final move in moves[item.id] ?? const <DebtMove>[])
                (
                  at: move.at.toLocal(),
                  amount: MoneyViewData(
                    move.amountMinor,
                    currency: item.currency,
                  ),
                  wentToThem: move.wentToThem,
                  began: move.began,
                  account: names[accountOf[move.transactionId]],
                  byHand: move.byHand,
                ),
            ],
          ),
        )
        .toList(growable: false);
  }

  @override
  Future<void> openDebt({
    required String transactionId,
    required DebtKind kind,
    required String counterparty,
    String? note,
  }) => _runBusy(() async {
    _ledger.openDebt(
      transactionId: transactionId,
      kind: kind,
      counterparty: counterparty,
      note: note,
    );
  });

  @override
  Future<void> joinDebt({required String debtId, required String entryId}) =>
      _runBusy(
        () async => _ledger.joinDebt(debtId: debtId, transactionId: entryId),
      );

  @override
  Future<void> leaveDebt(String entryId) =>
      _runBusy(() async => _ledger.leaveDebt(entryId));

  @override
  Future<void> mergeDebts({required String from, required String into}) =>
      _runBusy(() async => _ledger.mergeDebts(from: from, into: into));

  @override
  Future<void> changeDebtKind({
    required String debtId,
    required DebtKind kind,
  }) => _runBusy(() async => _ledger.changeDebtKind(debtId, kind));

  @override
  Future<void> settleDebt({
    required String debtId,
    required MoneyViewData amount,
    String? transactionId,
    bool replacingByHand = false,
  }) => _runBusy(
    () async => _settle(
      debtId,
      transactionId,
      amount: amount,
      replacingByHand: replacingByHand,
    ),
  );

  /// Puts money against a loan in the loan's own currency: the figure given,
  /// or the one the entry carries. An entry with none is a question -- how
  /// much of the hundred dollars did these rupees settle -- and only the owner
  /// can answer it.
  void _settle(
    String debtId,
    String? entryId, {
    MoneyViewData? amount,
    bool replacingByHand = false,
  }) {
    final currency = _ledger.debt(debtId)?.currency;
    final figure = amount?.currency == currency
        ? amount
        : transactions
              .where((item) => item.id == entryId)
              .firstOrNull
              ?.figureIn(currency ?? '');
    if (figure == null) {
      throw FormatException(
        'Say how much of the loan this settles, in $currency.',
      );
    }
    _ledger.settleDebt(
      debtId: debtId,
      amountMinor: figure.minorUnits.abs(),
      currency: figure.currency,
      transactionId: entryId,
      replacingByHand: replacingByHand,
    );
  }

  @override
  CostPreviewData previewCost(String id, MoneyViewData cost) {
    final preview = _ledger.previewCost(id, _money(cost), on: _snapshot);
    TransactionViewData find(String id) =>
        transactions.firstWhere((item) => item.id == id);
    final entry = find(id);
    final charge = [
      entry.amount.absolute,
      ?entry.other,
    ].where((it) => it.currency != cost.currency).lastOrNull;
    final rate = charge == null ? null : rateBetween(charge, cost);
    // The last time these two currencies met, whichever way round.
    final last = charge == null
        ? null
        : transactions
              .where(
                (item) =>
                    item.id != id &&
                    item.other != null &&
                    item.figureIn(charge.currency) != null &&
                    item.figureIn(cost.currency) != null,
              )
              .firstOrNull;
    final was = last?.figureIn(charge!.currency);
    final then = last?.figureIn(cost.currency);
    final off = rate == null || was == null || then == null
        ? 1.0
        : rate / (rateBetween(was, then) ?? rate);
    final corrected = preview.balances
        .map((it) => it.correctionId)
        .nonNulls
        .firstOrNull;
    return CostPreviewData(
      balances: [
        for (final move in preview.balances)
          (
            account: _accountName(move.accountId),
            before: MoneyViewData(move.beforeMinor, currency: move.currency),
            after: MoneyViewData(move.afterMinor, currency: move.currency),
          ),
      ],
      correctedOn: corrected == null ? null : find(corrected).occurredAt,
      matches: [for (final it in preview.matchIds) find(it)],
      rate: charge == null ? null : rateWords(charge, cost),
      unlike: off < 5 && off > .2 ? null : _apart(charge!, cost, was!, then!),
    );
  }

  /// Both rates by the same unit, whichever way round the new one falls.
  static ({MoneyViewData now, MoneyViewData last, String unit, bool low})
  _apart(
    MoneyViewData charge,
    MoneyViewData cost,
    MoneyViewData was,
    MoneyViewData then,
  ) {
    final byCharge = rateBetween(was, then)! >= 1;
    return (
      now: byCharge ? perOne(charge, cost)! : perOne(cost, charge)!,
      last: byCharge ? perOne(was, then)! : perOne(then, was)!,
      unit: byCharge ? charge.currency : cost.currency,
      low: rateBetween(charge, cost)! < rateBetween(was, then)!,
    );
  }

  static Money _money(MoneyViewData money) =>
      Money(minorUnits: money.minorUnits.abs(), currency: money.currency);

  @override
  Future<Undo> priceTransaction(
    String id,
    MoneyViewData cost, {
    bool alreadyInBalance = false,
  }) => _undoable(
    () => _ledger.priceTransaction(
      id,
      _money(cost),
      alreadyInBalance: alreadyInBalance,
    ),
  );

  @override
  Future<Undo> joinTransactions(String a, String b) =>
      _undoable(() => _ledger.joinTransactions(a, b));

  Future<Undo> _undoable(void Function() Function() change) async {
    late final void Function() undo;
    await _runBusy(() async => undo = change());
    return () => _runBusy(() async => undo());
  }

  @override
  String? currencyChangeRefusal(String accountId, String currency) {
    final entries = _ledger.entriesWithout(accountId, currency, on: _snapshot);
    return entries == 0
        ? null
        : '$entries of its entries ${entries == 1 ? 'has' : 'have'} no '
              '${currencyWord(currency, one: true)} amount. '
              'For ${currencyWord(currency)}, add a new account.';
  }

  @override
  Future<void> changeAccountCurrency(String accountId, MoneyViewData balance) =>
      _runBusy(
        () async => _ledger.changeAccountCurrency(
          id: accountId,
          currency: _offered(balance.currency),
          balanceMinor: balance.minorUnits,
        ),
      );

  @override
  Future<void> closeDebt(String id) => _runBusy(() async {
    _ledger.closeDebt(id);
  });

  @override
  Future<void> removeDebt(String id) => _runBusy(() async {
    _ledger.removeDebt(id);
  });

  @override
  List<CategoryViewData> get categories => _categoriesCache ??= _ledger
      .categories()
      .map(
        (item) => CategoryViewData(
          id: item.id,
          name: item.name,
          kind: item.kind,
          isSystem: !item.id.startsWith('custom:'),
        ),
      )
      .toList(growable: false);

  @override
  Future<String> addCategory(String name, {String kind = 'expense'}) async {
    final created = _ledger.addCategory(name, kind: kind);
    _categoriesCache = null;
    notifyListeners();
    return created.name;
  }

  @override
  Future<void> removeCategory(String id) async {
    _ledger.removeCategory(id);
    _categoriesCache = null;
    _reload();
  }

  @override
  HomePeriod get homePeriod => _homePeriodCache ??= HomePeriod.decode(
    _ledger.viewPreference('home_period'),
  );

  @override
  void setHomePeriod(HomePeriod period) {
    _ledger.setViewPreference('home_period', period.encode());
    _homePeriodCache = period;
    _dashboardCache = null;
    notifyListeners();
  }

  @override
  Future<List<String>> declaredPermissions() => _bridge.declaredPermissions();

  @override
  String? viewPreference(String key) => _ledger.viewPreference(key);

  @override
  /// Stored, then announced.
  ///
  /// Every other setter that changes what a screen draws notifies --
  /// [setHomePeriod] explicitly, [setShowSavingsOnHome] through `_runBusy`.
  /// This one only wrote, so a screen already built kept whatever it had
  /// computed and the setting looked like it did nothing at all. The savings
  /// chooser hid the fault by also calling [setShowSavingsOnHome], and the
  /// palette by bumping its own repaint counter; the first setting to rely on
  /// this alone was the first one that visibly failed.
  void setViewPreference(String key, String value) {
    if (_ledger.viewPreference(key) == value) return;
    _ledger.setViewPreference(key, value);
    // Which currency leads decides which entries count, so it is not only
    // drawing that has to happen again.
    key == 'home_currency' ? _reload() : notifyListeners();
  }

  @override
  Future<void> exportData() async {
    final buffer = StringBuffer(
      'date,type,description,amount_minor,currency,other_amount_minor,'
      'other_currency,account\r\n',
    );
    for (final item in transactions) {
      String escaped(String value) => '"${value.replaceAll('"', '""')}"';
      buffer.writeln(
        [
          item.occurredAt.toIso8601String(),
          item.kind.name,
          escaped(item.title),
          item.amount.minorUnits,
          item.amount.currency,
          item.other?.minorUnits ?? '',
          item.other?.currency ?? '',
          escaped(item.accountName),
        ].join(','),
      );
    }
    await FilePicker.platform.saveFile(
      dialogTitle: 'Export SpendWise ledger',
      fileName: 'spendwise-ledger.csv',
      type: FileType.custom,
      allowedExtensions: const ['csv'],
      bytes: Uint8List.fromList(utf8.encode(buffer.toString())),
    );
  }

  @override
  Future<BackupContents?> saveBackup(String password) async {
    final day = DateFormat('d-MMM-yyyy').format(DateTime.now()).toLowerCase();
    final made = await _ledger.backUp(
      password,
      (file) => const DocumentBridge().save(file, as: 'spendwise-$day.backup'),
    );
    notifyListeners();
    return made;
  }

  @override
  bool get canRestore => _ledger.isEmpty;

  @override
  Future<String?> pickBackup() async {
    final picked = await FilePicker.platform.pickFiles();
    final path = picked?.files.single.path;
    if (path != null) await LocalLedger.checkBackupFile(path);
    return path;
  }

  @override
  Future<BackupContents> lookInto(String file, String password) =>
      _ledger.lookInto(file, password);

  @override
  Future<void> restoreBackup(String file, String password) async {
    try {
      await _ledger.restore(file, password);
    } finally {
      _homePeriodCache = null;
      _reload();
    }
    try {
      // The picker made a copy of its own, locked like the original.
      await FilePicker.platform.clearTemporaryFiles();
    } catch (_) {
      // It is in the cache, and Android empties that.
    }
  }

  @override
  Future<void> eraseAllData() async {
    await _bridge.clear();
    await _ledger.wipe();
    _ledger = await _reopen();
    _nativeSources = const [];
    _homePeriodCache = null;
    _reload();
  }
}
