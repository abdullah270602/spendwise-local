import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app/category_tones.dart';
import '../../app/currencies.dart';
import '../../app/failure_text.dart';
import '../../app/motion.dart';
import '../../app/theme.dart';
import '../../widgets/category_picker.dart';
import '../../widgets/entry_mark.dart';
import '../../widgets/glaze_kit.dart';
import '../../widgets/shape_kit.dart';
import '../accounts/account_mark.dart';
import '../capture/capture_state.dart';
import '../settings/source_selection_screen.dart';
import '../shell/spendwise_view_model.dart';
import '../transactions/cost_sheet.dart';
import '../transactions/entry_row.dart';
import '../transactions/transaction_details_screen.dart'
    show categoryLessonSentence;
import 'alert_card.dart';
import 'review_rules.dart';

/// What the ledger held at one moment: how many entries it has, and how much
/// of the question being answered was still open.
typedef _Reading = ({int entries, int waiting});

/// Review as a place you go to, not a tab you live beside.
class ReviewPage extends StatelessWidget {
  const ReviewPage({super.key, required this.viewModel});

  final SpendWiseViewModel viewModel;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Review')),
    body: ListenableBuilder(
      listenable: viewModel,
      builder: (context, _) => ReviewInboxScreen(viewModel: viewModel),
    ),
  );
}

/// Review asks questions, not permissions. Fourteen uncertain alerts are not
/// fourteen decisions — they are usually two, and answering one settles the
/// whole group. One-by-one is still there for anyone who wants it.
///
/// It asks them one at a time. A list of questions is an inbox, and an inbox
/// is a chore; one question with its evidence and its answers is a thing you
/// can simply answer.
class ReviewInboxScreen extends StatefulWidget {
  const ReviewInboxScreen({super.key, required this.viewModel});

  final SpendWiseViewModel viewModel;

  @override
  State<ReviewInboxScreen> createState() => _ReviewInboxScreenState();
}

class _ReviewInboxScreenState extends State<ReviewInboxScreen> {
  /// The question being answered, held on screen until the ledger is done
  /// with it, and which of its answers is running.
  ReviewRule? applying;
  ReviewAction? applyingAction;

  /// Questions put off, oldest first. They go to the back of the queue rather
  /// than away: with one question on screen, the one you cannot answer yet
  /// must not stand in front of the rest.
  final _later = <String>[];

  /// How the question on screen will go.
  _Exit _exit = _Exit.settled;

  /// The last answer, until it has had time to be read and taken back.
  _Receipt? receipt;
  Timer? _receiptTimer;

  @override
  void dispose() {
    _receiptTimer?.cancel();
    super.dispose();
  }

  List<ReviewRule> get _queue {
    final rules = reviewRulesFor(widget.viewModel);
    return [
      for (final rule in rules)
        if (!_later.contains(rule.id)) rule,
      for (final id in _later) ...rules.where((rule) => rule.id == id),
    ];
  }

  /// Read once for each question: an answer changes the ledger while the alert
  /// it was given about is still on the table.
  AlertSample _sampleFor(ReviewRule rule) {
    if (_sample?.$1 != rule.id) {
      _sample = (rule.id, AlertSample.of(rule, widget.viewModel));
    }
    return _sample!.$2;
  }

  (String, AlertSample)? _sample;

  void _putOff(ReviewRule rule) => setState(() {
    _exit = _Exit.later;
    _later
      ..remove(rule.id)
      ..add(rule.id);
  });

  @override
  Widget build(BuildContext context) {
    final queue = _queue;
    final rule = applying ?? queue.firstOrNull;
    final said = receipt;
    return SafeArea(
      top: false,
      child: Column(
        children: [
          if (rule != null)
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: SpendWiseTheme.gutter,
              ),
              child: ConstrainedBox(
                constraints: const BoxConstraints(
                  minHeight: kMinInteractiveDimension,
                ),
                child: AnimatedSwitcher(
                  duration: Motion.of(context, Motion.base),
                  child: said == null
                      ? _Remaining(
                          count: math.max(queue.length, 1),
                          onLater: queue.length > 1 && applying == null
                              ? () => _putOff(rule)
                              : null,
                        )
                      : _ReceiptLine(receipt: said, onUndo: _undo),
                ),
              ),
            ),
          Expanded(
            child: _Table(
              exit: _exit,
              child: rule != null
                  ? _Question(
                      key: ValueKey(rule.id),
                      rule: rule,
                      sample: _sampleFor(rule),
                      viewModel: widget.viewModel,
                      busyAction: applyingAction,
                      onApply: (action) => _apply(rule, action),
                      onAlternative: () => _alternative(rule),
                    )
                  // The rest state waits until the answer has been read. An
                  // answer that clears the last question is the one most worth
                  // reading, and if it settled less than it was asked to, an
                  // empty screen would be the app claiming otherwise.
                  : said != null
                  ? _LastReceipt(
                      key: const ValueKey('receipt'),
                      receipt: said,
                      onUndo: _undo,
                    )
                  : KeyedSubtree(
                      key: const ValueKey('rest'),
                      child: SingleChildScrollView(child: _rest(context)),
                    ),
            ),
          ),
        ],
      ),
    );
  }

  /// An empty inbox means the app is working only when capture is running, so
  /// a silent one says why instead of congratulating anybody.
  Widget _rest(BuildContext context) {
    final gap = captureGap(widget.viewModel);
    if (gap != null) {
      return RestState(
        headline: 'Nothing has been captured.',
        detail: gap.detail,
        action: gap.action,
      );
    }
    return RestState(
      headline: 'Nothing needs you.',
      detail:
          'Every alert was clear enough to file on its own. Anything '
          'SpendWise cannot read turns up here as a question.',
      action: Navigator.canPop(context)
          ? OutlinedButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Go back'),
            )
          : null,
    );
  }

  Future<void> _apply(ReviewRule rule, ReviewAction action) async {
    var decision = action.decision;
    if (action.needsCost) {
      setState(() => _exit = _Exit.settled);
      final entry = widget.viewModel.transactions
          .where((item) => decision.transactionIds.contains(item.id))
          .firstOrNull;
      if (entry != null) await askCost(context, widget.viewModel, entry);
      return;
    }

    // Asked one after another rather than one instead of another: filing needs
    // both the account and the direction, and collecting only the direction
    // was how the answer came to be applied with nothing to apply it to. The
    // account goes first because it is the question that can turn out to have
    // no answer at all, and finding that out afterwards wastes the other one.
    if (action.needsAccount) {
      final accountId = await _pickAccount();
      if (accountId == null || !mounted) return;
      decision = _answered(decision, accountId: accountId);
    }
    if (action.needsDirection) {
      final expense = await _askDirection(rule);
      if (expense == null || !mounted) return;
      decision = _answered(decision, expense: expense);
    }
    if (action.needsCategory) {
      final category = await _pickCategory();
      if (category == null || !mounted) return;
      decision = _answered(decision, category: category);
    }

    // Captured before the change, because afterwards there is no query that
    // can tell which rows this particular answer touched.
    final undo = decision.kind == ReviewDecisionKind.dismissSource
        ? widget.viewModel.uiUnresolvedAlertStatuses(decision.packageName)
        : null;

    // What the rule covers is what the answer is meant to settle; what the
    // ledger managed is a different number, and it is the one the user is
    // owed. Filing cannot rescue an alert with no readable amount, and an
    // answer about an app names the app rather than a list of rows, so the
    // size of the job is not knowable until it has run. Reading the ledger on
    // either side of the answer is the only figure that is a fact rather than
    // an expectation, and this screen exists to print facts.
    final before = _read(decision);

    setState(() {
      applying = rule;
      applyingAction = action;
      _exit = decision.kind == ReviewDecisionKind.dismissSource
          ? _Exit.dropped
          : _Exit.settled;
    });
    try {
      await widget.viewModel.uiApplyReviewDecision(decision);
      if (!mounted) return;
      _show(
        _Receipt(
          count: _settledBetween(decision, before, _read(decision)),
          of: before.waiting,
          mark: _markFor(decision),
          lesson: widget.viewModel.uiTakeCategoryLesson(),
          undo: undo != null && undo.isNotEmpty ? undo : null,
        ),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(failureText('Could not apply that', error))),
      );
    } finally {
      if (mounted) {
        setState(() {
          applying = null;
          applyingAction = null;
        });
      }
    }
  }

  /// What stands for the place an answer sent them.
  Widget Function(double size) _markFor(ReviewDecision decision) {
    final account = widget.viewModel.accounts
        .where((item) => item.id == decision.accountId)
        .firstOrNull;
    if (account != null) {
      return (size) => AccountMark(
        viewModel: widget.viewModel,
        account: account,
        size: size,
      );
    }
    if (decision.category case final category?) {
      final tone = widget.viewModel.tonesFor([category]).of(category);
      return (size) => CategoryMark(category, tone: tone, size: size);
    }
    final dropped = decision.kind == ReviewDecisionKind.dismissSource;
    return (size) => Icon(
      dropped ? Icons.delete_outline_rounded : Icons.check_circle_rounded,
      size: size,
      color: dropped ? SpendWiseColors.dim : SpendWiseColors.keep,
    );
  }

  /// One question answered, folded back into the decision. Every other field
  /// is carried through: a rule that needs two answers would otherwise lose
  /// the first one to the second, and an alert answer that loses its package
  /// name stops naming the alerts it is about.
  ReviewDecision _answered(
    ReviewDecision decision, {
    String? accountId,
    bool? expense,
    String? category,
  }) => ReviewDecision(
    kind: decision.kind,
    transactionIds: decision.transactionIds,
    alertIds: decision.alertIds,
    packageName: decision.packageName,
    accountId: accountId ?? decision.accountId,
    expense: expense ?? decision.expense,
    category: category ?? decision.category,
  );

  /// One reading of the ledger. Taken either side of an answer, the difference
  /// between two of them is what the answer did, which is not always what it
  /// was asked to do.
  _Reading _read(ReviewDecision decision) => (
    entries: widget.viewModel.transactions.length,
    waiting: switch (decision.kind) {
      ReviewDecisionKind.fileAlerts ||
      ReviewDecisionKind.routeAlerts ||
      ReviewDecisionKind.dismissSource =>
        widget.viewModel.uiUnresolvedAlertStatuses(decision.packageName).length,
      _ =>
        widget.viewModel.transactions
            .where(
              (item) =>
                  decision.transactionIds.contains(item.id) && !item.isReviewed,
            )
            .length,
    },
  );

  /// What an answer settled, in the terms that answer was given in.
  ///
  /// Filing and attaching are judged by what they wrote, not by how much of
  /// the inbox they emptied: an alert whose amount is still unreadable is
  /// marked read-and-ignored rather than left waiting, so an inbox that empties
  /// is no evidence at all that anything reached the ledger. Everything else
  /// settles by leaving the queue, which is exactly what it promised to do.
  int _settledBetween(
    ReviewDecision decision,
    _Reading before,
    _Reading after,
  ) => switch (decision.kind) {
    ReviewDecisionKind.fileAlerts || ReviewDecisionKind.routeAlerts =>
      (after.entries - before.entries).clamp(0, before.waiting),
    _ => (before.waiting - after.waiting).clamp(0, before.waiting),
  };

  /// Holds long enough to be read and to be taken back. Shorter when there is
  /// nothing to take back and nothing new to learn from it.
  void _show(_Receipt next) {
    HapticFeedback.lightImpact();
    _receiptTimer?.cancel();
    _receiptTimer = Timer(
      next.undo == null && next.lesson == null
          ? const Duration(milliseconds: 1400)
          : const Duration(seconds: 4),
      _clearReceipt,
    );
    setState(() => receipt = next);
  }

  void _clearReceipt() {
    _receiptTimer?.cancel();
    if (mounted) setState(() => receipt = null);
  }

  Future<void> _undo() async {
    final statuses = receipt?.undo;
    if (statuses == null) return;
    _clearReceipt();
    try {
      await widget.viewModel.uiRestoreAlerts(statuses);
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(failureText('Could not undo that', error))),
      );
    }
  }

  /// The escape hatch. A rule about raw alerts opens the alerts themselves;
  /// a rule about parsed transactions opens them one at a time.
  void _alternative(ReviewRule rule) {
    if (rule.primary.needsCost) {
      final id = rule.primary.decision.transactionIds.single;
      setState(() => _exit = _Exit.later);
      widget.viewModel.leaveUncounted(id);
      // Nothing else about it is in doubt.
      if (widget.viewModel.transactions.any(
        (item) => item.id == id && !item.isReviewed,
      )) {
        _confirmOne(id);
      }
      return;
    }
    if (rule.opensAlertReader) {
      _showAlerts(rule);
      return;
    }
    final ids = rule.primary.decision.transactionIds.toSet();
    final items = widget.viewModel.transactions
        .where((item) => ids.contains(item.id))
        .toList();
    if (items.isEmpty) return;
    final marks = EntryMarks(widget.viewModel);
    final tones = widget.viewModel.tonesFor(items.map((item) => item.category));
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      useSafeArea: true,
      builder: (sheetContext) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: .7,
        maxChildSize: .92,
        builder: (context, controller) => ListView.builder(
          controller: controller,
          padding: const EdgeInsets.fromLTRB(
            SpendWiseTheme.gutter,
            0,
            SpendWiseTheme.gutter,
            24,
          ),
          itemCount: items.length + 1,
          itemBuilder: (context, index) {
            if (index == 0) {
              return Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      items.length == 1
                          ? 'One alert, up close'
                          : '${items.length} alerts, one at a time',
                      style: SpendWiseType.title,
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Swipe right to confirm, left to delete. Tap to open '
                      'the alert it came from.',
                      style: SpendWiseType.body,
                    ),
                  ],
                ),
              );
            }
            final item = items[index - 1];
            return _Swipeable(
              id: item.id,
              onConfirm: () => _confirmOne(item.id),
              onDelete: () => _deleteOne(item, sheetContext),
              child: EntryRow(
                viewModel: widget.viewModel,
                entry: item,
                marks: marks,
                tone: tones.of(item.category),
                meta: [
                  item.category,
                  if (item.accountName.isNotEmpty) item.accountName,
                ].join(' · '),
                onOpen: () => Navigator.pop(sheetContext),
              ),
            );
          },
        ),
      ),
    );
  }

  Future<void> _confirmOne(String id) async {
    try {
      await widget.viewModel.uiApplyReviewDecision(
        ReviewDecision(kind: ReviewDecisionKind.confirm, transactionIds: [id]),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(failureText('Could not confirm', error))),
      );
    }
  }

  /// Closes the sheet before deleting. A snackbar raised from inside a modal
  /// sheet renders behind it, so the Undo would be visible but untappable --
  /// an undo you cannot reach is worse than no undo at all.
  Future<void> _deleteOne(
    TransactionViewData item,
    BuildContext sheetContext,
  ) async {
    if (Navigator.canPop(sheetContext)) Navigator.pop(sheetContext);
    final messenger = ScaffoldMessenger.of(context);
    try {
      await widget.viewModel.deleteTransaction(item.id);
      messenger.showSnackBar(
        SnackBar(
          content: const Text('Transaction deleted'),
          action: SnackBarAction(
            label: 'Undo',
            onPressed: () => widget.viewModel.restoreTransaction(item.id),
          ),
        ),
      );
    } catch (error) {
      messenger.showSnackBar(
        SnackBar(content: Text(failureText('Could not delete', error))),
      );
    }
  }

  /// The raw alerts, verbatim. Every rule above is a claim about these; this
  /// is where the user checks the claim rather than taking it on trust.
  void _showAlerts(ReviewRule rule) {
    final alerts = widget.viewModel.uiAlerts(
      packageName: rule.alertPackage,
      onlyUnresolved: true,
    );
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      useSafeArea: true,
      builder: (sheetContext) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: .78,
        maxChildSize: .94,
        builder: (context, controller) => Column(
          children: [
            Expanded(
              child: ListView.builder(
                controller: controller,
                padding: const EdgeInsets.fromLTRB(
                  SpendWiseTheme.gutter,
                  0,
                  SpendWiseTheme.gutter,
                  12,
                ),
                itemCount: alerts.length + 1,
                itemBuilder: (context, index) {
                  if (index == 0) {
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            alerts.length == 1
                                ? 'The alert, verbatim'
                                : '${alerts.length} alerts, verbatim',
                            style: SpendWiseType.title,
                          ),
                          const SizedBox(height: 6),
                          Text(
                            'Exactly what arrived, and what SpendWise made of it.',
                            style: SpendWiseType.body,
                          ),
                        ],
                      ),
                    );
                  }
                  final alert = alerts[index - 1];
                  return Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: AlertCard(
                      sample: AlertSample.ofAlert(alert),
                      viewModel: widget.viewModel,
                      note: [
                        _status(alert),
                        if (alert.reason case final why? when why.isNotEmpty)
                          why,
                      ].join('. '),
                    ),
                  );
                },
              ),
            ),
            // Pinned: on a pile of twenty alerts this was previously the last
            // row of the list, which is to say invisible.
            SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(
                  SpendWiseTheme.gutter,
                  8,
                  SpendWiseTheme.gutter,
                  12,
                ),
                child: SizedBox(
                  width: double.infinity,
                  child: OutlinedButton(
                    onPressed: () {
                      Navigator.pop(sheetContext);
                      Navigator.push(
                        context,
                        MaterialPageRoute<void>(
                          builder: (_) => SourceSelectionScreen(
                            viewModel: widget.viewModel,
                          ),
                        ),
                      );
                    },
                    child: const Text('Manage notification sources'),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// The one thing the parser could not read. Everything else about these
  /// alerts -- the amount, who it was with, the reference -- it already has.
  Future<bool?> _askDirection(ReviewRule rule) => showModalBottomSheet<bool>(
    context: context,
    showDragHandle: true,
    useSafeArea: true,
    builder: (sheetContext) => SafeArea(
      top: false,
      minimum: const EdgeInsets.fromLTRB(
        SpendWiseTheme.gutter,
        0,
        SpendWiseTheme.gutter,
        20,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            rule.count == 1
                ? 'Which way did the money go?'
                : 'Which way did the money go, for all ${rule.count}?',
            style: SpendWiseType.title,
          ),
          const SizedBox(height: 6),
          Text(
            'SpendWise read the amount but not the direction.',
            style: SpendWiseType.body,
          ),
          const SizedBox(height: 22),
          PrimaryAction(
            label: 'Money out',
            onPressed: () => Navigator.pop(sheetContext, true),
          ),
          const SizedBox(height: 10),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton(
              onPressed: () => Navigator.pop(sheetContext, false),
              child: const Text('Money in'),
            ),
          ),
        ],
      ),
    ),
  );

  Future<String?> _pickAccount() {
    // Never the cash pocket. These are bank alerts looking for somewhere to
    // land, and cash is the one account no alert can belong to -- offering it
    // to somebody who has added nothing else files their bank's money into
    // their pocket, silently and wrongly.
    final accounts = widget.viewModel.accounts
        .where((item) => !item.isCash)
        .toList(growable: false);
    if (accounts.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Add an account first. There is nowhere to file these.',
          ),
        ),
      );
      return Future.value();
    }
    return showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      useSafeArea: true,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                SpendWiseTheme.gutter,
                0,
                SpendWiseTheme.gutter,
                14,
              ),
              child: Text('Which account?', style: SpendWiseType.title),
            ),
            for (final account in accounts)
              ListTile(
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: SpendWiseTheme.gutter,
                ),
                leading: AccountMark(
                  viewModel: widget.viewModel,
                  account: account,
                ),
                title: Text(account.name),
                subtitle: Text(
                  [
                    if (account.institution.isNotEmpty) account.institution,
                    if (account.suffix.isNotEmpty) '••${account.suffix}',
                  ].join(' · '),
                ),
                onTap: () => Navigator.pop(sheetContext, account.id),
              ),
            const SizedBox(height: 10),
          ],
        ),
      ),
    );
  }

  Future<String?> _pickCategory() =>
      pickCategory(context, viewModel: widget.viewModel);
}

class _Swipeable extends StatelessWidget {
  const _Swipeable({
    required this.id,
    required this.child,
    required this.onConfirm,
    required this.onDelete,
  });

  final String id;
  final Widget child;
  final Future<void> Function() onConfirm;
  final Future<void> Function() onDelete;

  @override
  Widget build(BuildContext context) => Dismissible(
    key: ValueKey('review-$id'),
    background: _SwipeHint(
      label: 'Confirm',
      tone: SpendWiseColors.keep,
      alignment: Alignment.centerLeft,
    ),
    secondaryBackground: _SwipeHint(
      label: 'Delete',
      tone: SpendWiseColors.spend,
      alignment: Alignment.centerRight,
    ),
    onDismissed: (direction) {
      if (direction == DismissDirection.startToEnd) {
        onConfirm();
      } else {
        onDelete();
      }
    },
    child: child,
  );
}

class _SwipeHint extends StatelessWidget {
  const _SwipeHint({
    required this.label,
    required this.tone,
    required this.alignment,
  });

  final String label;
  final Color tone;
  final Alignment alignment;

  @override
  Widget build(BuildContext context) => Container(
    decoration: BoxDecoration(
      color: tone,
      borderRadius: SpendWiseRadius.control,
    ),
    alignment: alignment,
    padding: const EdgeInsets.symmetric(horizontal: 18),
    child: Text(
      label,
      style: SpendWiseType.rowStrong.copyWith(color: SpendWiseColors.bg),
    ),
  );
}

String _status(AlertViewData alert) {
  if (alert.reachedLedger) return 'In ${alert.accountName ?? 'your ledger'}';
  if (alert.ignored) return 'Ignored';
  return alert.accountName == null ? 'No account' : 'Not read';
}

/// A word at the end of a line, ending where the line does.
final _flush = TextButton.styleFrom(
  padding: const EdgeInsets.only(left: 16),
  minimumSize: const Size(48, 48),
);

/// How many questions are left, and the way past this one.
class _Remaining extends StatelessWidget {
  const _Remaining({required this.count, required this.onLater});

  final int count;
  final VoidCallback? onLater;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(
        child: Text(
          count == 1 ? '1 question' : '$count questions',
          style: SpendWiseType.eyebrow,
        ),
      ),
      if (onLater != null)
        TextButton(
          onPressed: onLater,
          style: _flush.copyWith(
            foregroundColor: WidgetStatePropertyAll(SpendWiseColors.dim),
          ),
          child: const Text('Later'),
        ),
    ],
  );
}

/// How a question leaves the screen.
enum _Exit {
  /// Taken up into the line that says it is settled.
  settled,

  /// Let go of.
  dropped,

  /// Put to the back of the pile.
  later,
}

/// What the alert on the table is doing: arriving, or leaving in one of three
/// ways. The words under it only ever fade.
class _Moving extends InheritedWidget {
  const _Moving({
    required this.animation,
    required this.exit,
    required super.child,
  });

  /// 1 on the table, 0 off it.
  final Animation<double> animation;

  /// Null while it is the one being asked about.
  final _Exit? exit;

  static _Moving? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_Moving>();

  @override
  bool updateShouldNotify(_Moving old) =>
      old.animation != animation || old.exit != exit;
}

/// Shows one question at a time, and moves the alert rather than the page.
class _Table extends StatelessWidget {
  const _Table({required this.exit, required this.child});

  final _Exit exit;
  final Widget child;

  @override
  Widget build(BuildContext context) => AnimatedSwitcher(
    duration: Motion.of(context, const Duration(milliseconds: 620)),
    layoutBuilder: (current, previous) => Stack(
      fit: StackFit.expand,
      // An alert is taken up past the top of the table.
      clipBehavior: Clip.none,
      children: [?current, ...previous],
    ),
    transitionBuilder: (card, animation) {
      final here = card.key == child.key;
      return IgnorePointer(
        ignoring: !here,
        child: _Moving(
          animation: animation,
          exit: here ? null : exit,
          child: card is _Question
              ? card
              : FadeTransition(
                  opacity: CurvedAnimation(
                    parent: animation,
                    curve: const Interval(.45, 1),
                  ),
                  child: card,
                ),
        ),
      );
    },
    child: child,
  );
}

/// One question: what it is about, what it was read from, and the answers.
class _Question extends StatelessWidget {
  const _Question({
    super.key,
    required this.rule,
    required this.sample,
    required this.viewModel,
    required this.busyAction,
    required this.onApply,
    required this.onAlternative,
  });

  final ReviewRule rule;
  final AlertSample sample;
  final SpendWiseViewModel viewModel;

  /// The answer that was tapped, while it runs, so the spinner is on the
  /// button that was touched and the others only wait.
  final ReviewAction? busyAction;
  final void Function(ReviewAction action) onApply;
  final VoidCallback onAlternative;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) => SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(
        SpendWiseTheme.gutter,
        10,
        SpendWiseTheme.gutter,
        12,
      ),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          minHeight: math.max(0, constraints.maxHeight - 22),
        ),
        // The alert lies in whatever the answers leave, so the answers are
        // always under the thumb.
        child: IntrinsicHeight(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: _Pile(
                  count: rule.count,
                  // There is only the one alert, and all of it is here.
                  onTap:
                      busyAction == null &&
                          rule.alternative != null &&
                          !rule.primary.needsCost
                      ? onAlternative
                      : null,
                  child: AlertCard(
                    sample: sample,
                    viewModel: viewModel,
                    highlights: rule.highlights,
                    maxLines: 7,
                  ),
                ),
              ),
              const SizedBox(height: 22),
              _words(
                context,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _asked(context),
                    const SizedBox(height: 22),
                    ..._answers(context),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );

  /// Words leave before anything else does and arrive after it: two questions
  /// laid over one another is a smear.
  Widget _words(BuildContext context, {required Widget child}) {
    final moving = _Moving.of(context);
    return moving == null
        ? child
        : FadeTransition(
            opacity: CurvedAnimation(
              parent: moving.animation,
              curve: Interval(moving.exit == null ? .5 : .7, 1),
            ),
            child: child,
          );
  }

  Widget _asked(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text('${rule.count} ${rule.unit}', style: SpendWiseType.eyebrow),
      const SizedBox(height: 8),
      Text(
        rule.ask,
        style: SpendWiseType.statement,
        // Already the largest thing here. Doubled, it pushes the answers it
        // is asking for off the screen.
        textScaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.4),
      ),
      const SizedBox(height: 8),
      Text(rule.claim, style: SpendWiseType.body),
    ],
  );

  List<Widget> _answers(BuildContext context) {
    final busy = busyAction;
    final others = [
      for (final action in rule.actions.skip(1))
        _SecondaryAction(
          action: action,
          busy: busy == action,
          enabled: busy == null,
          onPressed: onApply,
        ),
    ];
    // Two follow-ups share a row at equal width: stacked, the longer label
    // reads as the more important one. Past a large text size a half is too
    // narrow for either, and they stack after all.
    final paired =
        others.length == 2 && MediaQuery.textScalerOf(context).scale(10) < 14;
    return [
      PrimaryAction(
        label: rule.primary.label,
        busy: busy == rule.primary,
        onPressed: busy == null ? () => onApply(rule.primary) : null,
      ),
      if (paired) ...[
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(child: others.first),
            const SizedBox(width: 10),
            Expanded(child: others.last),
          ],
        ),
      ] else
        for (final other in others) ...[const SizedBox(height: 10), other],
      if (rule.alternative case final alternative?) ...[
        const SizedBox(height: 4),
        TextButton(
          onPressed: busy == null ? onAlternative : null,
          style: TextButton.styleFrom(
            foregroundColor: SpendWiseColors.dim,
            minimumSize: const Size(48, 48),
          ),
          child: Text(alternative, textAlign: TextAlign.center),
        ),
      ],
    ];
  }
}

/// The alerts a question covers: the one being read, and the edges of up to
/// two more under it. Tapping it opens the pile.
class _Pile extends StatelessWidget {
  const _Pile({required this.count, required this.onTap, required this.child});

  final int count;
  final VoidCallback? onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final under = math.min(count - 1, 2);
    final pile = Stack(
      clipBehavior: Clip.none,
      children: [
        for (var i = under; i > 0; i--)
          Positioned(
            left: 12.0 * i,
            right: 12.0 * i,
            top: 24,
            bottom: -9.0 * i,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: Color.lerp(
                  SpendWiseColors.surfaceRaised,
                  SpendWiseColors.bg,
                  .32 * i,
                ),
                borderRadius: SpendWiseRadius.panel,
                border: Border.all(color: SpendWiseColors.line),
              ),
            ),
          ),
        Pressable(
          onTap: onTap,
          borderRadius: SpendWiseRadius.panel,
          child: child,
        ),
      ],
    );
    final moving = _Moving.of(context);
    if (moving == null) return Align(alignment: _rest, child: pile);
    return AnimatedBuilder(
      animation: moving.animation,
      child: pile,
      builder: (context, pile) => _moved(moving, pile!),
    );
  }

  /// A little above the middle, where a thing being read is held.
  static const _rest = Alignment(0, -.25);

  Widget _moved(_Moving moving, Widget pile) {
    final here = moving.animation.value;
    final gone = 1 - here;
    switch (moving.exit) {
      case null:
        // After the one before it has cleared the table.
        final t = Motion.curve.transform(const Interval(.3, 1).transform(here));
        return Align(
          alignment: _rest,
          child: Transform.translate(
            offset: Offset(0, 34 * (1 - t)),
            child: Transform.scale(
              scale: .93 + .07 * t,
              child: Opacity(
                opacity: const Interval(.3, .6).transform(here),
                child: pile,
              ),
            ),
          ),
        );
      case _Exit.settled:
        // Up and into the mark at the head of the line above.
        final t = Curves.easeInOutCubic.transform(math.min(1, gone / .75));
        return Align(
          alignment: Alignment.lerp(_rest, Alignment.topCenter, t)!,
          child: Transform.translate(
            offset: Offset(0, -44 * t),
            child: Transform.scale(
              scale: 1 - .93 * t,
              alignment: Alignment.topLeft,
              child: Opacity(
                opacity: 1 - const Interval(.6, 1).transform(t),
                child: pile,
              ),
            ),
          ),
        );
      case _Exit.dropped:
        final t = Curves.easeInCubic.transform(math.min(1, gone / .6));
        return Align(
          alignment: _rest,
          child: Transform.translate(
            offset: Offset(0, 220 * t),
            child: Transform.rotate(
              angle: .07 * t,
              child: Opacity(opacity: 1 - t, child: pile),
            ),
          ),
        );
      case _Exit.later:
        final t = Curves.easeOutCubic.transform(math.min(1, gone / .7));
        return Align(
          alignment: _rest,
          child: Transform.translate(
            offset: Offset(0, -30 * t),
            child: Transform.scale(
              scale: 1 - .1 * t,
              child: Opacity(opacity: 1 - t, child: pile),
            ),
          ),
        );
    }
  }
}

/// What an answer did, counted from the ledger rather than assumed.
class _Receipt {
  const _Receipt({
    required this.count,
    required this.of,
    required this.mark,
    this.lesson,
    this.undo,
  });

  final int count;

  /// What the question covered. Usually [count]; when it is not, the
  /// shortfall is stated instead of rounded up.
  final int of;

  /// Where they went: the account, the category, or that it is done.
  final Widget Function(double size) mark;

  /// What the answer taught, when it taught anything. A correction that
  /// changes what the app will do next should not do it silently.
  final CategoryLesson? lesson;

  /// What "drop" hid, so it can be put back. Null for answers that are not
  /// destructive: filing and attaching are undone by editing the entry they
  /// created, which the ledger already offers.
  final Map<String, String>? undo;

  String get text {
    if (count == 0) return 'Nothing settled.';
    if (count < of) return '$count of $of alerts settled.';
    final settled = count == 1 ? '1 alert settled.' : '$count alerts settled.';
    final lesson = this.lesson;
    return lesson == null || lesson.merchant == null
        ? settled
        : '$settled ${categoryLessonSentence(lesson)}';
  }
}

/// The receipt while another question is already up: it borrows the line
/// that counts the questions, so it never stands in front of the next one.
class _ReceiptLine extends StatelessWidget {
  const _ReceiptLine({required this.receipt, required this.onUndo});

  final _Receipt receipt;
  final VoidCallback onUndo;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      if (receipt.count > 0) ...[receipt.mark(24), const SizedBox(width: 10)],
      Expanded(
        child: Semantics(
          liveRegion: true,
          child: Text(
            receipt.text,
            style: SpendWiseType.eyebrow.copyWith(color: SpendWiseColors.fg),
          ),
        ),
      ),
      if (receipt.undo != null)
        TextButton(onPressed: onUndo, style: _flush, child: const Text('Undo')),
    ],
  );
}

/// The receipt for the last question, with the whole screen to say it in.
class _LastReceipt extends StatelessWidget {
  const _LastReceipt({super.key, required this.receipt, required this.onUndo});

  final _Receipt receipt;
  final VoidCallback onUndo;

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    padding: const EdgeInsets.symmetric(
      horizontal: SpendWiseTheme.gutter,
      vertical: 44,
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (receipt.count > 0) ...[
          receipt.mark(56),
          const SizedBox(height: 26),
        ],
        Semantics(
          liveRegion: true,
          child: Text(receipt.text, style: SpendWiseType.statement),
        ),
        if (receipt.undo != null) ...[
          const SizedBox(height: 20),
          OutlinedButton(onPressed: onUndo, child: const Text('Undo')),
        ],
      ],
    ),
  );
}

class _SecondaryAction extends StatelessWidget {
  const _SecondaryAction({
    required this.action,
    required this.busy,
    required this.enabled,
    required this.onPressed,
  });

  final ReviewAction action;
  final bool busy;
  final bool enabled;
  final void Function(ReviewAction action) onPressed;

  @override
  Widget build(BuildContext context) {
    final tone = action.destructive
        ? SpendWiseColors.spend
        : SpendWiseColors.fg;
    return OutlinedButton(
      onPressed: enabled ? () => onPressed(action) : null,
      style: OutlinedButton.styleFrom(
        minimumSize: const Size.fromHeight(52),
        foregroundColor: tone,
      ),
      child: busy
          ? SizedBox.square(
              dimension: 16,
              child: CircularProgressIndicator(strokeWidth: 2, color: tone),
            )
          : Text(action.label, textAlign: TextAlign.center),
    );
  }
}
