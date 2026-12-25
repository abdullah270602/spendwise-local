import 'package:flutter/material.dart';

import '../../app/motion.dart';
import '../../app/theme.dart';
import '../../main.dart';
import '../../widgets/glaze_kit.dart';
import '../accounts/accounts_screen.dart';
import '../dashboard/dashboard_screen.dart';
import '../insights/insights_screen.dart';
import '../looks/look_switcher.dart';
import '../looks/looks.dart';
import '../onboarding/onboarding_screen.dart';
import '../review/review_inbox_screen.dart';
import '../review/review_rules.dart';
import '../tour/spotlight.dart';
import '../transactions/ledger_screen.dart';
import '../transactions/manual_transaction_sheet.dart';
import 'spendwise_view_model.dart';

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
  final _navKey = GlobalKey();

  @override
  void initState() {
    super.initState();
    walkthroughRequested.addListener(_onWalkthroughRequested);
  }

  @override
  void dispose() {
    walkthroughRequested.removeListener(_onWalkthroughRequested);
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
    ),
    2 => InsightsScreen(viewModel: widget.viewModel),
    _ =>
      Look.of(widget.viewModel, 'accounts')?.accounts(widget.viewModel) ??
          AccountsScreen(viewModel: widget.viewModel),
  };

  /// Bumped to play a look's entrance again.
  int _replay = 0;

  void _openReview() => Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => ReviewPage(viewModel: widget.viewModel),
    ),
  );

  /// The guide asks for the tour from two routes above here, so unwind back
  /// to the tabs before pointing at them.
  void _onWalkthroughRequested() {
    if (!mounted) return;
    Navigator.of(context).popUntil((route) => route.isFirst);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) startWalkthrough();
    });
  }

  /// Where one tab sits on screen. The bar lays its words out in equal
  /// columns, so its box plus an index is enough.
  Rect? _tabRect(int destination) {
    final box = _navKey.currentContext?.findRenderObject() as RenderBox?;
    if (box == null || !box.attached || !box.hasSize) return null;
    final origin = box.localToGlobal(Offset.zero);
    final width = box.size.width / _tabs.length;
    return Rect.fromLTWH(
      origin.dx + width * destination,
      origin.dy,
      width,
      box.size.height,
    );
  }

  /// Four stops over the live app, in the order money moves through it.
  void startWalkthrough() {
    Spotlight.run(
      context,
      [
        SpotlightStop(
          title: 'Home',
          body:
              'What is still yours, and the month it came from. One disc a '
              'day. Drag along them to go back.',
          rect: () => _tabRect(0) ?? Rect.zero,
          onEnter: () => _selectPage(0),
        ),
        SpotlightStop(
          title: 'Ledger',
          body:
              'Every entry, newest first. Tap one to fix its category, its '
              'direction or its account. If SpendWise is unsure of something, '
              '"to review" appears at the top.',
          rect: () => _tabRect(1) ?? Rect.zero,
          onEnter: () => _selectPage(1),
        ),
        SpotlightStop(
          title: 'Insights',
          body: 'Where the money went, and when.',
          rect: () => _tabRect(2) ?? Rect.zero,
          onEnter: () => _selectPage(2),
        ),
        SpotlightStop(
          title: 'Accounts',
          body:
              'Where alerts land. Add the last digits and they file '
              'themselves.',
          rect: () => _tabRect(3) ?? Rect.zero,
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
      final decisions = buildReviewRules(
        transactions: widget.viewModel.transactions,
        reviews: widget.viewModel.reviews,
        accounts: widget.viewModel.accounts,
        unroutedAlerts: widget.viewModel.uiUnroutedAlerts,
        debts: widget.viewModel.uiDebts,
      ).length;

      return Scaffold(
        extendBody: true,
        body: Stack(
          children: [
            _TabStage(
              index: index,
              child: KeyedSubtree(
                key: ValueKey(_replay),
                child: _page(index, decisions),
              ),
            ),
            if (looksLab && (index == 0 || index == 3))
              Positioned(
                left: 0,
                right: 0,
                bottom: SpendWiseTheme.footer(context) - 26,
                child: Center(
                  child: LookSwitcher(
                    viewModel: widget.viewModel,
                    screen: index == 0 ? 'home' : 'accounts',
                    onReplay: () => setState(() => _replay++),
                  ),
                ),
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
        bottomNavigationBar: _WordBar(
          barKey: _navKey,
          words: _tabs,
          selected: index,
          onSelected: _selectPage,
          onAdd: widget.viewModel.accounts.isEmpty
              ? null
              : () => _showManual(context),
        ),
      );
    },
  );

  void _selectPage(int value) {
    if (value == index) return;
    // Told before Home is rebuilt, so the form knows it has been seen.
    if (value == 0) homeReturnRevision.value++;
    setState(() => index = value);
  }

  void _showManual(BuildContext context) => showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    useSafeArea: true,
    builder: (_) => ManualTransactionSheet(viewModel: widget.viewModel),
  );
}

/// Shows one tab at a time and moves between them the way they lie in the
/// bar: going right, the next page comes from the right.
///
/// Only the tab on screen exists. The one being left is kept just until it has
/// finished leaving, so a write never rebuilds four screens to show one.
class _TabStage extends StatefulWidget {
  const _TabStage({required this.index, required this.child});

  final int index;
  final Widget child;

  @override
  State<_TabStage> createState() => _TabStageState();
}

class _TabStageState extends State<_TabStage> {
  int _direction = 1;

  @override
  void didUpdateWidget(_TabStage old) {
    super.didUpdateWidget(old);
    if (old.index != widget.index) {
      _direction = widget.index > old.index ? 1 : -1;
    }
  }

  @override
  Widget build(BuildContext context) => AnimatedSwitcher(
    duration: Motion.of(context, Motion.base),
    switchInCurve: Motion.curve,
    switchOutCurve: Curves.easeInCubic,
    layoutBuilder: (current, previous) =>
        Stack(fit: StackFit.expand, children: [...previous, ?current]),
    transitionBuilder: (child, animation) {
      final arriving = child.key == ValueKey(widget.index);
      final from = .08 * _direction * (arriving ? 1 : -1);
      return IgnorePointer(
        ignoring: !arriving,
        child: FadeTransition(
          opacity: CurvedAnimation(
            parent: animation,
            // Fade through, not across: two ledgers overlaid is a smear.
            curve: const Interval(.35, 1),
          ),
          child: SlideTransition(
            position: Tween(
              begin: Offset(from, 0),
              end: Offset.zero,
            ).animate(animation),
            child: child,
          ),
        ),
      );
    },
    child: KeyedSubtree(
      key: ValueKey(widget.index),
      child: RepaintBoundary(child: widget.child),
    ),
  );
}

/// Four words and one action.
///
/// Words rather than icons, because none of these four has a picture people
/// already agree on. Adding an entry sits beside them, not among them: it is a
/// thing to do, not a place to be.
class _WordBar extends StatelessWidget {
  const _WordBar({
    required this.barKey,
    required this.words,
    required this.selected,
    required this.onSelected,
    required this.onAdd,
  });

  final Key barKey;
  final List<String> words;
  final int selected;
  final ValueChanged<int> onSelected;

  /// Null until there is an account to add to.
  final VoidCallback? onAdd;

  static const _height = 58.0;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    // The page dissolves under the bar instead of being cut by it.
    decoration: BoxDecoration(
      gradient: LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          SpendWiseColors.bg.withValues(alpha: 0),
          SpendWiseColors.bg.withValues(alpha: .94),
        ],
        stops: const [0, .55],
      ),
    ),
    child: SafeArea(
      top: false,
      child: Padding(
        // Clear of the system's buttons rather than resting on them: they are
        // a solid row on a phone that does not use gestures.
        padding: const EdgeInsets.fromLTRB(14, 18, 14, 12),
        child: Row(
          children: [
            Expanded(
              child: Material(
                key: barKey,
                color: SpendWiseColors.surfaceRaised,
                shape: StadiumBorder(
                  side: BorderSide(color: SpendWiseColors.line),
                ),
                child: SizedBox(
                  height: _height,
                  child: Padding(
                    padding: const EdgeInsets.all(5),
                    child: Stack(
                      children: [
                        AnimatedAlign(
                          duration: Motion.of(context, Motion.base),
                          curve: Motion.curve,
                          alignment: Alignment(
                            -1 + 2 * selected / (words.length - 1),
                            0,
                          ),
                          child: FractionallySizedBox(
                            widthFactor: 1 / words.length,
                            heightFactor: 1,
                            child: DecoratedBox(
                              decoration: ShapeDecoration(
                                color: SpendWiseColors.fg.withValues(
                                  alpha: .09,
                                ),
                                shape: const StadiumBorder(),
                              ),
                            ),
                          ),
                        ),
                        Row(
                          children: [
                            for (var i = 0; i < words.length; i++)
                              Expanded(child: _word(context, i)),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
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
        ),
      ),
    ),
  );

  Widget _word(BuildContext context, int i) => Semantics(
    selected: i == selected,
    button: true,
    child: InkWell(
      customBorder: const StadiumBorder(),
      onTap: () => onSelected(i),
      child: Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: AnimatedDefaultTextStyle(
              duration: Motion.of(context, Motion.quick),
              style: SpendWiseType.eyebrow.copyWith(
                fontSize: 13,
                letterSpacing: -.1,
                fontWeight: FontWeight.w600,
                color: i == selected ? SpendWiseColors.fg : SpendWiseColors.dim,
              ),
              // Held near one size: four words shrunk to fit by different
              // amounts read as four different kinds of thing.
              child: Text(
                words[i],
                maxLines: 1,
                textScaler: MediaQuery.textScalerOf(context)
                    .clamp(maxScaleFactor: 1.12),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}
