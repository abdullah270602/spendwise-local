import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../app/currencies.dart';
import '../../app/theme.dart';
import '../../platform/incoming_bridge.dart';
import '../../widgets/choosing.dart';
import '../../widgets/glaze_kit.dart';
import '../../widgets/sheet.dart';
import '../accounts/wallet/accounts_wallet.dart';
import '../accounts/wallet/wallet_kit.dart';
import '../dashboard/dashboard_screen.dart';
import '../insights/insights_screen.dart';
import '../onboarding/onboarding_screen.dart';
import '../review/review_inbox_screen.dart';
import '../review/review_rules.dart';
import '../subscriptions/renewals.dart' show subscriptionsOf;
import '../subscriptions/subscription_screen.dart';
import '../tour/spotlight.dart';
import '../transactions/filing.dart';
import '../transactions/ledger_screen.dart';
import '../transactions/manual_transaction_sheet.dart';
import 'nav_bar.dart';
import 'spendwise_view_model.dart';
import 'tab_pages.dart';

class SpendWiseShell extends StatefulWidget {
  const SpendWiseShell({super.key, required this.viewModel});

  final SpendWiseViewModel viewModel;

  @override
  State<SpendWiseShell> createState() => _SpendWiseShellState();
}

class _SpendWiseShellState extends State<SpendWiseShell> {
  static const _tabs = ['Home', 'Ledger', 'Insights', 'Accounts'];

  int index = 0;

  /// Measured to place the walkthrough's spotlight over each tab.
  final _navKey = GlobalKey<NavBarState>();

  /// Where a finger has the pages, for the bar to follow.
  final _swipe = ValueNotifier<double?>(null);

  /// The entries being chosen on the Ledger. Another tab leaves them be, and
  /// they are there on the way back.
  final _choosing = Choosing();

  @override
  void initState() {
    super.initState();
    LeatherShader.load();
    walkthroughRequested.addListener(_onWalkthroughRequested);
    ledgerWaitingRequest.addListener(_onWaitingRequested);
    _incoming.listen(_openIncoming);
    // What the app was started for, once there is something to open it over.
    WidgetsBinding.instance.addPostFrameCallback((_) => _openIncoming());
  }

  static const _incoming = IncomingBridge();

  /// Opens what came from outside the app. While the app is locked this is
  /// behind the lock, like every other page.
  Future<void> _openIncoming() async {
    final came = await _incoming.take();
    if (came == null || !mounted) return;
    if (came.text case final text?) {
      if (!widget.viewModel.onboardingComplete ||
          widget.viewModel.accounts.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Add an account first, then send that again.'),
          ),
        );
        return;
      }
      _showManual(context, message: text);
      return;
    }
    // One that is gone since has nothing to show, and the app is open.
    final item = subscriptionsOf(widget.viewModel)
        .where((item) => item.key == came.subscription)
        .firstOrNull;
    if (item == null) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) =>
            SubscriptionScreen(viewModel: widget.viewModel, item: item),
      ),
    );
  }

  @override
  void dispose() {
    walkthroughRequested.removeListener(_onWalkthroughRequested);
    ledgerWaitingRequest.removeListener(_onWaitingRequested);
    _incoming.listen(null);
    _swipe.dispose();
    _choosing.dispose();
    super.dispose();
  }

  Widget _page(int tab, int decisions) => switch (tab) {
    0 => DashboardScreen(
      viewModel: widget.viewModel,
      onSeeLedger: () => _selectPage(1),
      onOpenAccounts: () => _selectPage(3),
      decisions: decisions,
      onOpenReview: _openReview,
    ),
    1 => LedgerScreen(
      viewModel: widget.viewModel,
      decisions: decisions,
      onOpenReview: _openReview,
      choosing: _choosing,
    ),
    2 => InsightsScreen(viewModel: widget.viewModel),
    _ => AccountsWallet(viewModel: widget.viewModel),
  };

  void _openReview() => Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => ReviewPage(viewModel: widget.viewModel),
    ),
  );

  /// Asked for from an account's page as well as from Home, so whatever stands
  /// over the tabs goes first.
  void _onWaitingRequested() {
    if (!mounted || ledgerWaitingRequest.value == null) return;
    Navigator.of(context).popUntil((route) => route.isFirst);
    _selectPage(1);
  }

  /// The guide asks for the tour from two routes above here, so unwind back
  /// to the tabs before pointing at them.
  void _onWalkthroughRequested() {
    if (!mounted) return;
    Navigator.of(context).popUntil((route) => route.isFirst);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) startWalkthrough();
    });
  }

  /// Four stops over the live app, in the order money moves through it.
  void startWalkthrough() {
    _choosing.stop();
    final several = widget.viewModel.keepsManyCurrencies;
    final strip = several && widget.viewModel.homeShowsAllCurrencies
        ? ' Under them is what you have in each currency. Tap one to turn '
              'Home to it.'
        : '';
    Spotlight.run(
      context,
      [
        SpotlightStop(
          title: 'Home',
          body:
              'What is still yours, and what has gone, in coins. Drag across '
              'them to go back through the days.'
              '$strip',
          rect: () => _navKey.currentState?.placeOf(0) ?? Rect.zero,
          onEnter: () => _selectPage(0),
        ),
        SpotlightStop(
          title: 'Ledger',
          body:
              'Every entry, newest first. Tap one to fix its category, its '
              'direction or its account. If SpendWise is unsure of something, '
              '"to review" appears at the top.',
          rect: () => _navKey.currentState?.placeOf(1) ?? Rect.zero,
          onEnter: () => _selectPage(1),
        ),
        SpotlightStop(
          title: 'Insights',
          body: 'Where the money went, and when.',
          rect: () => _navKey.currentState?.placeOf(2) ?? Rect.zero,
          onEnter: () => _selectPage(2),
        ),
        SpotlightStop(
          title: 'Accounts',
          body:
              'Your wallet, a card for each account. Add the last digits and '
              'alerts file themselves.'
              '${several ? ' Tap a total to see one currency.' : ''}',
          rect: () => _navKey.currentState?.placeOf(3) ?? Rect.zero,
          onEnter: () => _selectPage(3),
        ),
      ],
      onDone: () {
        widget.viewModel.uiSetViewPreference('tour_seen', 'true');
        if (mounted) _selectPage(0);
      },
    );
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: widget.viewModel,
    builder: (context, _) {
      if (!widget.viewModel.onboardingComplete) {
        return OnboardingScreen(viewModel: widget.viewModel);
      }
      // The badge counts decisions, not alerts: fourteen unread alerts that
      // collapse into two questions is a "2", and promising fourteen would be
      // the same lie the old inbox told.
      final decisions = reviewRulesFor(widget.viewModel).length;

      return Scaffold(
        extendBody: true,
        body: Stack(
          children: [
            TabPages(
              index: index,
              count: _tabs.length,
              page: (tab) => _page(tab, decisions),
              swipe: _swipe,
              onTurned: _selectPage,
            ),
            // Inset by hand, because there is nothing above it to do the
            // insetting. The shell has no app bar, so the Scaffold does not
            // push its body down, and the status bar is transparent -- a bar
            // at zero is drawn behind the clock. Every page below carries its
            // own SafeArea; this sits outside all of them, so it needs its
            // own. It was invisible on every path except the tray scan, which
            // happens to have a spinner of its own.
            if (widget.viewModel.uiBusy)
              Positioned(
                top: MediaQuery.viewPaddingOf(context).top,
                left: 0,
                right: 0,
                child: const LinearProgressIndicator(minHeight: 2),
              ),
            if (widget.viewModel.uiErrorMessage case final message?)
              Positioned(
                left: SpendWiseTheme.gutter,
                right: SpendWiseTheme.gutter,
                bottom: SpendWiseTheme.footer(context),
                child: Material(
                  color: SpendWiseColors.spend,
                  borderRadius: SpendWiseRadius.control,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 10, 4, 10),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            message,
                            style: SpendWiseType.row.copyWith(
                              color: SpendWiseColors.bg,
                            ),
                          ),
                        ),
                        IconButton(
                          onPressed: widget.viewModel.uiDismissError,
                          tooltip: 'Dismiss',
                          visualDensity: VisualDensity.compact,
                          icon: Icon(
                            Icons.close_rounded,
                            size: 18,
                            color: SpendWiseColors.bg,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
        bottomNavigationBar: ListenableBuilder(
          listenable: _choosing,
          builder: (context, foot) {
            // Counted from what is there: one may have gone since.
            final chosen = [
              if (_choosing.on)
                for (final entry in widget.viewModel.transactions)
                  if (_choosing.has(entry.id)) entry,
            ];
            return FloatingFoot(
              child: ChoosingBar(
                on: _choosing.on && index == 1,
                count: chosen.length,
                all: _choosing.hasAll,
                onAll: _choosing.toggleAll,
                onFile: () async {
                  if (await askAndFile(context, widget.viewModel, chosen)) {
                    _choosing.stop();
                  }
                },
                onLeave: _choosing.stop,
                instead: foot,
              ),
            );
          },
          child: _Foot(
            barKey: _navKey,
            names: _tabs,
            selected: index,
            swipe: _swipe,
            onSelected: _selectPage,
            onAdd: widget.viewModel.accounts.isEmpty
                ? null
                : () => _showManual(context),
          ),
        ),
      );
    },
  );

  void _selectPage(int value) {
    if (value == index) return;
    setState(() => index = value);
  }

  void _showManual(BuildContext context, {String? message}) =>
      showEntrySheet<void>(
        context,
        (_) => ManualTransactionSheet(
          viewModel: widget.viewModel,
          message: message,
        ),
      );
}

/// Four places and one action.
///
/// Adding an entry sits beside the places, not among them: it is a thing to
/// do, not somewhere to be.
class _Foot extends StatelessWidget {
  const _Foot({
    required this.barKey,
    required this.names,
    required this.selected,
    required this.swipe,
    required this.onSelected,
    required this.onAdd,
  });

  final Key barKey;
  final List<String> names;
  final int selected;
  final ValueListenable<double?> swipe;
  final ValueChanged<int> onSelected;

  /// Null until there is an account to add to.
  final VoidCallback? onAdd;

  static const _height = NavBar.height;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(
        child: NavBar(
          key: barKey,
          names: names,
          selected: selected,
          swipe: swipe,
          onSelected: onSelected,
        ),
      ),
      if (onAdd != null) ...[
        const SizedBox(width: 10),
        Tooltip(
          message: 'Record something by hand',
          child: Pressable(
            onTap: onAdd,
            borderRadius: BorderRadius.circular(_height / 2),
            child: Container(
              width: _height,
              height: _height,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: SpendWiseColors.keep,
              ),
              child: Icon(
                Icons.add_rounded,
                size: 26,
                color: SpendWiseColors.ground.isLight
                    ? Colors.white
                    : SpendWiseColors.bg,
              ),
            ),
          ),
        ),
      ],
    ],
  );
}
