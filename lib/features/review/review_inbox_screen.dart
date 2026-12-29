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
import '../accounts/account_sheets.dart' show addAccount;
import '../capture/capture_state.dart';
import '../settings/source_selection_screen.dart';
import '../shell/spendwise_view_model.dart';
import '../transactions/cost_sheet.dart';
import '../transactions/entry_row.dart';
import '../transactions/transaction_details_screen.dart'
    show categoryLessonSentence;
import 'alert_card.dart';
import 'review_rules.dart';

/// What the ledger held at one moment: the entries in it, and what the
/// question being answered had still open. An alert is kept with the status it
/// had, which is what putting it back takes.
typedef _Reading = ({
  Set<String> entries,
  int waiting,
  Map<String, String> alerts,
});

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
                      onOpen: () => _open(rule),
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

    if (action.needsAccount) {
      final accountId = await _pickAccount();
      if (accountId == null || !mounted) return;
      decision = _answered(decision, accountId: accountId);
    }
    if (action.needsCategory) {
      final category = await _pickCategory();
      if (category == null || !mounted) return;
      decision = _answered(decision, category: category);
    }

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
      final model = widget.viewModel;
      await model.uiApplyReviewDecision(decision);
      var after = _read(decision);
      if (action.files &&
          after.entries.length - before.entries.length < before.waiting) {
        // The ledger sets aside what it still could not read. That was not
        // the answer given, so the question about it stands.
        await model.uiRestoreAlerts(before.alerts);
        after = _read(decision);
      }
      if (!mounted) return;
      _show(_receiptFor(decision, before, after, model.uiTakeCategoryLesson()));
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
          // Still being asked about what is left, so with one of those.
          if (_queue.any((it) => it.id == rule.id)) _sample = null;
        });
      }
    }
  }

  /// "No, it went to someone else", about one move: money that was spent.
  Future<void> _spend(TransactionViewData was) async {
    final model = widget.viewModel;
    Future<void> correct(TransactionKind kind, String category) =>
        model.uiCorrectTransaction(
          was.id,
          TransactionCorrectionDraft(
            kind: kind,
            category: category,
            accountId: was.accountId,
            toAccountId: was.toAccountId,
            // Says nothing about where this name is filed.
            rememberPayeeCategory: null,
          ),
        );
    setState(() => _exit = _Exit.settled);
    final spent = model.uiGuessCategory(was.title, TransactionKind.expense);
    try {
      await correct(TransactionKind.expense, spent ?? 'Other');
      if (!mounted) return;
      _show(
        _Receipt(
          text: 'Now an expense.',
          mark: _markFor(
            const ReviewDecision(kind: ReviewDecisionKind.redirect),
          ),
          undo: () => correct(TransactionKind.transfer, was.category),
        ),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(failureText('Could not apply that', error))),
      );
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
      dropped ? Icons.visibility_off_outlined : Icons.check_circle_rounded,
      size: size,
      color: dropped ? SpendWiseColors.dim : SpendWiseColors.keep,
    );
  }

  /// One question answered, folded back into the decision. Every other field
  /// is carried through: an alert answer that loses its package name stops
  /// naming the alerts it is about.
  ReviewDecision _answered(
    ReviewDecision decision, {
    String? accountId,
    String? category,
  }) => ReviewDecision(
    kind: decision.kind,
    transactionIds: decision.transactionIds,
    alertIds: decision.alertIds,
    packageName: decision.packageName,
    accountId: accountId ?? decision.accountId,
    expense: decision.expense,
    category: category ?? decision.category,
  );

  /// One reading of the ledger. Taken either side of an answer, the difference
  /// between two of them is what the answer did, which is not always what it
  /// was asked to do.
  _Reading _read(ReviewDecision decision) {
    final model = widget.viewModel;
    final raw = switch (decision.kind) {
      ReviewDecisionKind.fileAlerts ||
      ReviewDecisionKind.routeAlerts ||
      ReviewDecisionKind.dismissSource => {
        for (final MapEntry(:key, :value)
            in model.uiUnresolvedAlertStatuses(decision.packageName).entries)
          if (decision.alertIds.isEmpty || decision.alertIds.contains(key))
            key: value,
      },
      _ => null,
    };
    return (
      entries: {for (final item in model.transactions) item.id},
      alerts: raw ?? const {},
      waiting:
          raw?.length ??
          model.transactions
              .where(
                (item) =>
                    decision.transactionIds.contains(item.id) &&
                    !item.isReviewed,
              )
              .length,
    );
  }

  /// What an answer did, in the terms it was given in.
  ///
  /// Filing is judged by what it wrote, not by how much of the inbox it
  /// emptied. Everything else settles by leaving the queue, which is exactly
  /// what it promised to do.
  _Receipt _receiptFor(
    ReviewDecision decision,
    _Reading before,
    _Reading after,
    CategoryLesson? lesson,
  ) {
    final gone = (before.waiting - after.waiting).clamp(0, before.waiting);
    final mark = _markFor(decision);
    switch (decision.kind) {
      case ReviewDecisionKind.dismissSource:
        return _Receipt(
          text: gone == 0 ? 'Nothing to ignore.' : '$gone ignored.',
          mark: gone == 0 ? null : mark,
          undo: gone == 0
              ? null
              : () => widget.viewModel.uiRestoreAlerts(before.alerts),
        );
      case ReviewDecisionKind.fileAlerts || ReviewDecisionKind.routeAlerts:
        final added = widget.viewModel.transactions
            .where((item) => !before.entries.contains(item.id))
            .toList();
        final names = {for (final item in added) item.accountName};
        final where = names.length == 1 && names.single.isNotEmpty
            ? ' to ${names.single}'
            : '';
        final there = gone - added.length;
        final left = after.waiting;
        return _Receipt(
          text: [
            if (added.isNotEmpty)
              '${added.length} added$where.'
            else if (left > 0)
              'Nothing added.',
            // Two alerts about one payment are one entry.
            if (there > 0)
              there == 1
                  ? '1 was in your ledger already.'
                  : '$there were in your ledger already.',
            if (left > 0)
              left == 1
                  ? '1 could not be read, so it is still here.'
                  : '$left could not be read, so they are still here.',
          ].join(' '),
          mark: gone == 0 ? null : mark,
          slow: left > 0 || there > 0,
        );
      default:
        final settled = gone == 0
            ? 'Nothing settled.'
            : gone < before.waiting
            ? '$gone of ${before.waiting} alerts settled.'
            : gone == 1
            ? '1 alert settled.'
            : '$gone alerts settled.';
        final taught = gone > 0 && gone == before.waiting
            ? lesson?.merchant
            : null;
        return _Receipt(
          text: taught == null
              ? settled
              : '$settled ${categoryLessonSentence(lesson!)}',
          mark: gone == 0 ? null : mark,
          slow: lesson != null,
        );
    }
  }

  /// Holds long enough to be read and to be taken back. Shorter when there is
  /// nothing to take back and nothing new to learn from it.
  void _show(_Receipt next) {
    HapticFeedback.lightImpact();
    _receiptTimer?.cancel();
    _receiptTimer = Timer(
      next.undo == null && !next.slow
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
    final undo = receipt?.undo;
    if (undo == null) return;
    _clearReceipt();
    try {
      await undo();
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
    final moved = rule.primary.decision.transactionIds;
    if (rule.id == 'transfer' && moved.length == 1) {
      final item = widget.viewModel.transactions
          .where((item) => item.id == moved.single)
          .firstOrNull;
      if (item != null) unawaited(_spend(item));
      return;
    }
    _open(rule);
  }

  /// Everything the question is about, to be looked at. Changes nothing.
  void _open(ReviewRule rule) {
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
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        AlertCard(
                          sample: AlertSample.ofAlert(alert),
                          viewModel: widget.viewModel,
                          note: [
                            _status(alert),
                            if (alert.reason case final why?
                                when why.isNotEmpty)
                              why,
                          ].join('. '),
                        ),
                        // Where they went different ways, one answer cannot
                        // be given for all of them.
                        if (alerts.length > 1)
                          Wrap(
                            alignment: WrapAlignment.end,
                            children: [
                              for (final action in rule.actions)
                                if (action.files)
                                  TextButton(
                                    onPressed: () {
                                      Navigator.pop(sheetContext);
                                      _apply(rule, _about(action, alert));
                                    },
                                    child: Text(
                                      action.decision.expense
                                          ? 'Money out'
                                          : 'Money in',
                                    ),
                                  ),
                            ],
                          ),
                      ],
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

  /// [action], for one alert of the pile.
  ReviewAction _about(ReviewAction action, AlertViewData alert) => ReviewAction(
    label: action.label,
    needsAccount: alert.accountName == null,
    decision: ReviewDecision(
      kind: action.decision.kind,
      packageName: action.decision.packageName,
      expense: action.decision.expense,
      alertIds: [alert.id],
    ),
  );

  Future<String?> _pickAccount() async {
    // Never the cash pocket. These are bank alerts looking for somewhere to
    // land, and cash is the one account no alert can belong to -- offering it
    // to somebody who has added nothing else files their bank's money into
    // their pocket, silently and wrongly.
    List<AccountViewData> own() => widget.viewModel.accounts
        .where((item) => !item.isCash)
        .toList(growable: false);
    final accounts = own();
    if (accounts.isEmpty) {
      final add = await _offerAccount();
      if (add != true || !mounted) return null;
      await addAccount(context, widget.viewModel);
      // Added for this, so it is the answer. None if they thought better.
      return own().firstOrNull?.id;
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

  Future<bool?> _offerAccount() => showModalBottomSheet<bool>(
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
          Text('Which account?', style: SpendWiseType.title),
          const SizedBox(height: 6),
          Text(
            'There is none yet. Add the one this money moved in, and it goes '
            'there.',
            style: SpendWiseType.body,
          ),
          const SizedBox(height: 22),
          PrimaryAction(
            label: 'Add an account',
            onPressed: () => Navigator.pop(sheetContext, true),
          ),
        ],
      ),
    ),
  );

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
    required this.onOpen,
  });

  final ReviewRule rule;
  final AlertSample sample;
  final SpendWiseViewModel viewModel;

  /// The answer that was tapped, while it runs, so the spinner is on the
  /// button that was touched and the others only wait.
  final ReviewAction? busyAction;
  final void Function(ReviewAction action) onApply;
  final VoidCallback onAlternative;
  final VoidCallback onOpen;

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
                      ? onOpen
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
    final twoWays = rule.twoWays;
    Widget yes(ReviewAction action) => PrimaryAction(
      label: action.label,
      busy: busy == action,
      onPressed: busy == null ? () => onApply(action) : null,
    );
    // Two ways of saying yes are one size, so neither looks likelier. Past a
    // large text size a half is too narrow for either, and they stack.
    final beside = MediaQuery.textScalerOf(context).scale(10) < 13;
    return [
      if (twoWays && beside)
        FilledButtonTheme(
          data: FilledButtonThemeData(
            style: FilledButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 8),
            ).merge(FilledButtonTheme.of(context).style),
          ),
          child: Row(
            children: [
              Expanded(child: yes(rule.actions[0])),
              const SizedBox(width: 10),
              Expanded(child: yes(rule.actions[1])),
            ],
          ),
        )
      else ...[
        yes(rule.primary),
        if (twoWays) ...[const SizedBox(height: 10), yes(rule.actions[1])],
      ],
      for (final action in rule.actions.skip(twoWays ? 2 : 1)) ...[
        const SizedBox(height: 10),
        _SecondaryAction(
          action: action,
          busy: busy == action,
          enabled: busy == null,
          onPressed: onApply,
        ),
      ],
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
  const _Receipt({required this.text, this.mark, this.slow = false, this.undo});

  final String text;

  /// Where they went: the account, the category, or that it is done. Null
  /// when nothing went anywhere.
  final Widget Function(double size)? mark;

  /// Says more than that it is done, so it stays long enough to be read.
  final bool slow;

  /// The way back, for the answers that leave no entry to correct instead.
  final Future<void> Function()? undo;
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
      if (receipt.mark case final mark?) ...[
        mark(24),
        const SizedBox(width: 10),
      ],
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
        if (receipt.mark case final mark?) ...[
          mark(56),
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
    final tone = SpendWiseColors.fg;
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
