import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../app/currencies.dart';
import '../../app/category_tones.dart';
import '../../app/failure_text.dart';
import '../../app/motion.dart';
import '../../app/theme.dart';
import '../../core/money.dart';
import '../../widgets/category_picker.dart';
import '../../widgets/entry_mark.dart';
import '../../widgets/glaze_kit.dart';
import '../../widgets/shape_kit.dart';
import '../../widgets/spendwise_components.dart';
import '../debts/debt_matching.dart';
import '../debts/loan_share.dart';
import '../shell/spendwise_view_model.dart';
import '../subscriptions/subscription_answers.dart';
import '../subscriptions/ways_in.dart';
import 'entry_evidence.dart';
import 'entry_facts.dart';
import 'entry_loan.dart';
import 'entry_parts.dart';
import 'entry_sheets.dart';

/// One entry: the ledger row it was opened from, enlarged, with every fact on
/// it the control that corrects it.
///
/// There is no form. Touching a value asks for that one value, keeps it at
/// once, and offers the way back.
class TransactionDetailsScreen extends StatefulWidget {
  const TransactionDetailsScreen({
    super.key,
    required this.viewModel,
    required this.transaction,
  });

  final SpendWiseViewModel viewModel;
  final TransactionViewData transaction;

  @override
  State<TransactionDetailsScreen> createState() =>
      _TransactionDetailsScreenState();
}

class _TransactionDetailsScreenState extends State<TransactionDetailsScreen> {
  /// Whether a category has been chosen here, which is when it becomes worth
  /// asking if the next payment should go the same way.
  bool _filed = false;
  bool _working = false;

  SpendWiseViewModel get _model => widget.viewModel;

  /// The entry as it stands. The one handed over is a snapshot from when the
  /// screen was opened, and nearly everything here rewrites it.
  TransactionViewData get _entry =>
      _model.transactions
          .where((item) => item.id == widget.transaction.id)
          .firstOrNull ??
      widget.transaction;

  AccountViewData? _account(String? id) =>
      _model.accounts.where((item) => item.id == id).firstOrNull;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _model,
    builder: (context, _) => _page(context, _entry),
  );

  Widget _page(BuildContext context, TransactionViewData entry) {
    final debt = entry.debtId == null
        ? null
        : _model.uiDebts.where((item) => item.id == entry.debtId).firstOrNull;
    final transfer = entry.kind == TransactionKind.transfer;
    final cash = transfer && (_account(entry.toAccountId)?.isCash ?? false);
    final files = _model.uiFilesItself(entry.title);
    final asks = _model.moneyOf(entry).asks;
    final matches = debtMatchesFor(transaction: entry, debts: _model.uiDebts);

    return Scaffold(
      appBar: AppBar(
        actions: [
          PopupMenuButton<String>(
            tooltip: 'More',
            icon: Icon(Icons.more_horiz_rounded, color: SpendWiseColors.dim),
            color: SpendWiseColors.surfaceRaised,
            elevation: 0,
            shape: const RoundedRectangleBorder(
              borderRadius: SpendWiseRadius.control,
            ),
            onSelected: (value) => value == 'delete'
                ? _delete()
                : saySubscription(context, _model, _entry),
            itemBuilder: (_) => [
              if (subscriptionKeyToSay(_model, _entry) != null)
                const PopupMenuItem(
                  value: 'subscription',
                  child: Text('This is a subscription'),
                ),
              const PopupMenuItem(
                value: 'delete',
                child: Text('Delete transaction'),
              ),
            ],
          ),
          const SizedBox(width: SpendWiseTheme.gutter - 12),
        ],
      ),
      body: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          SpendWiseTheme.gutter,
          6,
          SpendWiseTheme.gutter,
          32 + MediaQuery.viewPaddingOf(context).bottom,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _Headline(
              viewModel: _model,
              entry: entry,
              tone: debt != null
                  ? toneForDebtKind(debt.kind)
                  : transfer
                  ? SpendWiseColors.mine
                  : _model.tonesFor([entry.category]).of(entry.category),
              held: debt?.kind == DebtKind.holding,
              onName: _changeName,
              onAmount: _changeAmount,
            ),
            if (entry.note.isNotEmpty) ...[
              const SizedBox(height: 10),
              Text(entry.note, style: SpendWiseType.body),
            ],
            const SizedBox(height: 24),
            Reveal(
              child: entry.isReviewed
                  ? null
                  : Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: _Unconfirmed(
                        entry: entry,
                        busy: _working,
                        onConfirm: _confirm,
                      ),
                    ),
            ),
            EntryFacts(
              entry: entry,
              accounts: _model.accounts,
              kind: debt != null
                  ? debt.kind.categoryName
                  : cash
                  ? 'Cash withdrawal'
                  : titleCase(entry.kind.name),
              showsCategory: !transfer && debt == null,
              filesItself: files || _filed ? files : null,
              // What makes an entry a loan is the loan, so that is changed
              // where the loan is.
              onKind: debt == null ? _changeKind : null,
              onCategory: _changeCategory,
              onFilesItself: _changeRule,
              onAccount: _changeAccount,
            ),
            PartOfSubscription(viewModel: _model, entryId: entry.id),
            if (cash)
              const _Aside(
                'Still yours, in a pocket. It becomes spending when you record '
                'what the cash went on.',
              ),
            if (asks != null)
              _Aside(
                'Charged in ${entry.amount.currency}, and this account keeps '
                '$asks. SpendWise will not guess a rate, so your balance and '
                'totals leave this out until you say what it cost.',
                action: 'Enter what it cost in $asks',
                onAction: () => _changeAmount(atHome: true),
              ),
            if (debt != null) ...[
              const SizedBox(height: 12),
              AttachedLoan(viewModel: _model, entry: entry, debt: debt),
            ] else if (transfer) ...[
              if (transferRefusal(_model.uiDebts) case final said?)
                _Aside(said),
            ] else if (matches.isNotEmpty) ...[
              const SizedBox(height: 12),
              LoanSuggestion(viewModel: _model, entry: entry, matches: matches),
            ],
            const SizedBox(height: 18),
            if (!transfer && debt == null)
              WhoseMoney(viewModel: _model, entry: entry),
            EntryEvidence(entry: entry),
          ],
        ),
      ),
    );
  }

  // ---- changing one fact -----------------------------------------------

  Future<void> _changeName() async {
    final entry = _entry;
    final name = await askName(
      context,
      title: switch (entry.kind) {
        TransactionKind.expense => 'Who was it paid to?',
        TransactionKind.income => 'Who was it from?',
        TransactionKind.transfer => 'What is it called?',
      },
      current: entry.title,
      detail: entry.evidenceCount > 0
          ? 'The original alert keeps its own spelling.'
          : null,
    );
    if (name == null || name == entry.title) return;
    await _change(entry, 'Renamed.', payee: name);
  }

  Future<void> _changeAmount({bool atHome = false}) async {
    final entry = _entry;
    final current = Money(
      minorUnits: entry.amount.minorUnits.abs(),
      currency: entry.amount.currency,
    );
    final amount = await askAmount(
      context,
      title: 'How much was it?',
      action: 'Change the amount',
      current: current,
      homeCurrency: _model.moneyOf(entry).asks,
      startAtHome: atHome,
    );
    if (amount == null ||
        (amount.minorUnits == current.minorUnits &&
            amount.currency == current.currency)) {
      return;
    }
    if (amount.currency == _model.moneyOf(entry).asks) {
      return _price(entry, amount);
    }
    await _change(entry, 'Amount changed.', amount: amount);
  }

  /// Says what a charge in another currency cost. Its own way back, because
  /// the charge is kept beside the cost: stating the charge again would leave
  /// the cost standing.
  Future<void> _price(TransactionViewData entry, Money cost) async {
    if (_working || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    void failed(String what, Object error) => messenger.showSnackBar(
      SnackBar(content: Text(failureText(what, error))),
    );
    setState(() => _working = true);
    try {
      final undo = await _model.uiPriceTransaction(
        entry.id,
        MoneyViewData(cost.minorUnits, currency: cost.currency),
      );
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          changeReceipt(
            'Amount changed.',
            onUndo: () => undo().catchError(
              (Object error) => failed('Could not undo that', error),
            ),
          ),
        );
    } catch (error) {
      failed('Could not change that', error);
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  Future<void> _changeCategory() async {
    final entry = _entry;
    final picked = await pickCategory(
      context,
      viewModel: _model,
      kind: entry.kind,
      current: entry.category,
    );
    if (picked == null || !mounted) return;
    setState(() => _filed = true);
    if (picked == entry.category) return;
    await _change(
      entry,
      'Filed under $picked.',
      category: picked,
      remember: _model.uiFilesItself(entry.title),
    );
  }

  /// Turning the rule off leaves this entry where it was put: it means this
  /// payment, not this payee.
  Future<void> _changeRule(bool always) async {
    final entry = _entry;
    if (always) {
      await _change(entry, 'Kept.', category: entry.category, remember: true);
    } else {
      _model.uiForgetCategoryRule(entry.title);
    }
    if (mounted) setState(() => _filed = true);
  }

  Future<void> _changeAccount({required bool destination}) async {
    final entry = _entry;
    final transfer = entry.kind == TransactionKind.transfer;
    final now = destination ? entry.toAccountId : entry.accountId;
    final picked = await askAccount(
      context,
      viewModel: _model,
      title: !transfer
          ? 'Which account?'
          : destination
          ? 'Where did it go?'
          : 'Where did it leave from?',
      accounts: _model.accounts,
      current: now,
    );
    if (picked == null || picked == now) return;
    var from = destination ? entry.accountId : picked;
    var to = destination ? picked : entry.toAccountId;
    // Choosing the account at the other end means it went the other way.
    if (transfer && from == to) {
      destination ? from = now : to = now;
    }
    await _change(
      entry,
      'Moved to ${_account(picked)?.name ?? 'that account'}.',
      accountId: from,
      toAccountId: to,
    );
  }

  Future<void> _changeKind() async {
    final entry = _entry;
    final accounts = _model.accounts;
    final kind = await askKind(
      context,
      current: entry.kind,
      canTransfer: accounts.length > 1,
    );
    if (kind == null || kind == entry.kind || !mounted) return;
    var from = entry.accountId;
    var to = entry.toAccountId;
    if (kind == TransactionKind.transfer) {
      // The alert named one side. Which side it was is already known from the
      // way the money went, so only the other is asked for.
      final arrived = entry.kind == TransactionKind.income;
      final near =
          _account(entry.accountId)?.id ??
          await askAccount(
            context,
            viewModel: _model,
            title: arrived
                ? 'Where did it arrive?'
                : 'Where did it leave from?',
            accounts: accounts,
          );
      if (near == null || !mounted) return;
      final far = await askAccount(
        context,
        viewModel: _model,
        title: arrived ? 'Where did it come from?' : 'Where did it go?',
        accounts: accounts.where((item) => item.id != near),
      );
      if (far == null) return;
      (from, to) = arrived ? (far, near) : (near, far);
    } else if (entry.kind == TransactionKind.transfer &&
        kind == TransactionKind.income) {
      from = entry.toAccountId;
    }
    await _change(
      entry,
      switch (kind) {
        TransactionKind.expense => 'Now an expense.',
        TransactionKind.income => 'Now income.',
        TransactionKind.transfer => 'Now a transfer.',
      },
      kind: kind,
      category: _categoryAs(kind, entry.category),
      accountId: from,
      toAccountId: to,
    );
  }

  /// The category an entry keeps when its kind changes. One that cannot
  /// belong to the new kind is replaced: an entry left filed under income
  /// after being called a transfer would teach the classifier to repeat the
  /// mistake just corrected.
  String _categoryAs(TransactionKind kind, String current) {
    final all = _model.uiCategories;
    final now = all.where((item) => item.name == current).firstOrNull;
    if (kind != TransactionKind.transfer &&
        now != null &&
        now.id != 'transfer' &&
        now.suits(kind)) {
      return current;
    }
    final id = switch (kind) {
      TransactionKind.transfer => 'transfer',
      TransactionKind.income => 'income',
      TransactionKind.expense => 'other',
    };
    return all.where((item) => item.id == id).firstOrNull?.name ?? current;
  }

  /// Keeps one change and leaves a receipt with the way back.
  Future<void> _change(
    TransactionViewData was,
    String said, {
    TransactionKind? kind,
    String? category,
    String? accountId,
    String? toAccountId,
    String? payee,
    Money? amount,
    bool? remember,
  }) async {
    if (_working || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    final model = _model;
    // Only a change of category says anything about where a payee files. A new
    // name inherits the rule its old one had, unless it already has its own.
    final filed = model.uiFilesItself(was.title);
    final nameFiled = payee != null && model.uiFilesItself(payee);
    TransactionCorrectionDraft draft({
      TransactionKind? kind,
      String? category,
      String? accountId,
      String? toAccountId,
      String? payee,
      Money? amount,
      required bool? remember,
    }) => TransactionCorrectionDraft(
      kind: kind ?? was.kind,
      category: category ?? was.category,
      accountId: accountId ?? was.accountId,
      toAccountId: toAccountId ?? was.toAccountId,
      payee: payee ?? was.title,
      amountMinor: amount?.minorUnits ?? was.amount.minorUnits.abs(),
      currency: amount?.currency ?? was.amount.currency,
      rememberPayeeCategory: remember,
    );

    setState(() => _working = true);
    try {
      await model.uiCorrectTransaction(
        was.id,
        draft(
          kind: kind,
          category: category,
          accountId: accountId,
          toAccountId: toAccountId,
          payee: payee,
          amount: amount,
          remember:
              remember ?? (payee != null && filed && !nameFiled ? true : null),
        ),
      );
    } catch (error) {
      messenger.showSnackBar(
        SnackBar(content: Text(failureText('Could not change that', error))),
      );
      return;
    } finally {
      if (mounted) setState(() => _working = false);
    }
    // Always taken, so a lesson nobody was told about is not reported later
    // by another screen; only said when the category is what changed.
    final lesson = model.uiTakeCategoryLesson();
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        changeReceipt(
          category != null && lesson != null
              ? categoryLessonSentence(lesson)
              : said,
          onUndo: () async {
            try {
              if (payee != null && !nameFiled) {
                model.uiForgetCategoryRule(payee);
              }
              await model.uiCorrectTransaction(
                was.id,
                draft(remember: remember == null ? null : filed),
              );
              model.uiTakeCategoryLesson();
            } catch (error) {
              messenger.showSnackBar(
                SnackBar(
                  content: Text(failureText('Could not undo that', error)),
                ),
              );
            }
          },
        ),
      );
  }

  // ---- the entry as a whole --------------------------------------------

  Future<void> _confirm() async {
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _working = true);
    try {
      await _model.uiApplyReviewDecision(
        ReviewDecision(
          kind: ReviewDecisionKind.confirm,
          transactionIds: [_entry.id],
        ),
      );
    } catch (error) {
      messenger.showSnackBar(
        SnackBar(content: Text(failureText('Could not confirm that', error))),
      );
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  Future<void> _delete() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('Delete this transaction?'),
        content: const Text(
          'It leaves the ledger and every total. The alert it came from is '
          'kept.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: SpendWiseColors.spend,
            ),
            onPressed: () => Navigator.pop(dialog, true),
            child: const Text('Delete transaction'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    // Taken now: this screen is about to go, and these outlive it.
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    final model = _model;
    final id = widget.transaction.id;
    try {
      await model.deleteTransaction(id);
    } catch (error) {
      messenger.showSnackBar(
        SnackBar(content: Text(failureText('Could not delete', error))),
      );
      return;
    }
    navigator.pop();
    messenger.showSnackBar(
      SnackBar(
        content: const Text('Transaction deleted'),
        action: SnackBarAction(
          label: 'Undo',
          onPressed: () => model.restoreTransaction(id),
        ),
      ),
    );
  }
}

/// What to say after a category was kept, in one line.
///
/// Filing a payee can write a standing rule, and this is where the app says
/// whether it did.
String categoryLessonSentence(CategoryLesson lesson) {
  final merchant = lesson.merchant;
  if (merchant == null) {
    return 'Filed. Nothing to learn from: the alert names no payee.';
  }
  if (lesson.learned) {
    return '$merchant now files itself under ${lesson.categoryName}.';
  }
  final left = lesson.needed - lesson.seen;
  return '$merchant, ${lesson.seen} of ${lesson.needed}. '
      '${left == 1 ? 'Once more' : '$left more'} and it files itself.';
}

/// What a change leaves behind: what happened, and the way back.
SnackBar changeReceipt(String said, {required VoidCallback onUndo}) => SnackBar(
  content: Text(said),
  duration: const Duration(seconds: 6),
  // Flutter keeps a bar with an action until somebody answers it. Nothing is
  // being asked here: the change is already kept, and this leaves by itself.
  persist: false,
  action: SnackBarAction(label: 'Undo', onPressed: onUndo),
);

/// The ledger row, enlarged: its face, its name, its figure, and when.
class _Headline extends StatelessWidget {
  const _Headline({
    required this.viewModel,
    required this.entry,
    required this.tone,
    required this.held,
    required this.onName,
    required this.onAmount,
  });

  final SpendWiseViewModel viewModel;
  final TransactionViewData entry;
  final Color tone;

  /// Somebody else's money, which is drawn in neither of the colours that
  /// mean the owner's.
  final bool held;
  final VoidCallback onName, onAmount;

  @override
  Widget build(BuildContext context) {
    final at = entry.occurredAt.toLocal();
    final sign = switch (entry.kind) {
      TransactionKind.transfer => '',
      _ => entry.amount.minorUnits < 0 ? '−' : '+',
    };
    final ink = held
        ? SpendWiseColors.dim
        : switch (entry.kind) {
            TransactionKind.expense => SpendWiseColors.fg,
            TransactionKind.income => SpendWiseColors.keep,
            TransactionKind.transfer => SpendWiseColors.mine,
          };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            // The face it had in the list, turning over when it is refiled.
            AnimatedSwitcher(
              duration: Motion.of(context, Motion.base),
              switchInCurve: Motion.curve,
              switchOutCurve: Motion.curve,
              child: KeyedSubtree(
                key: ValueKey((
                  entry.category,
                  entry.kind,
                  entry.accountId,
                  entry.toAccountId,
                )),
                child: EntryMarks(viewModel).of(entry, tone),
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Changeable(
                label: 'Change the name',
                onTap: onName,
                child: TurningText(entry.title, style: SpendWiseType.lead),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Changeable(
          label: 'Change the amount',
          onTap: onAmount,
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            // The size of the figure travels; which way it went is said by
            // its sign and colour, which simply become the new ones.
            child: TweenAnimationBuilder<int>(
              tween: IntTween(end: entry.amount.minorUnits.abs()),
              duration: Motion.of(context, Motion.slow),
              curve: Motion.curve,
              builder: (context, minor, _) => Text.rich(
                TextSpan(
                  text:
                      '$sign'
                      '${formatAmount(MoneyViewData(minor, currency: entry.amount.currency))}',
                  children: [
                    TextSpan(
                      text: ' ${entry.amount.currency}',
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w500,
                        letterSpacing: 0,
                        color: SpendWiseColors.dim,
                      ),
                    ),
                  ],
                ),
                maxLines: 1,
                softWrap: false,
                style: SpendWiseType.figure.copyWith(color: ink),
              ),
            ),
          ),
        ),
        Text(
          DateFormat(
            at.year == DateTime.now().year
                ? 'EEE d MMM, HH:mm'
                : 'EEE d MMM yyyy, HH:mm',
          ).format(at),
          style: SpendWiseType.body,
        ),
      ],
    );
  }
}

/// An entry the app was not sure of, answered where it is being looked at.
/// What is wrong with it is changed in the facts below; this is for when
/// nothing is.
class _Unconfirmed extends StatelessWidget {
  const _Unconfirmed({
    required this.entry,
    required this.busy,
    required this.onConfirm,
  });

  final TransactionViewData entry;
  final bool busy;
  final VoidCallback onConfirm;

  @override
  Widget build(BuildContext context) {
    final read = entry.evidence.isEmpty
        ? null
        : entry.evidence
              .map((item) => item.confidence)
              .reduce((a, b) => a > b ? a : b);
    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            read != null && read < .8
                ? 'Read at only ${(read * 100).round()}%. Is it right?'
                : 'Is this right?',
            style: SpendWiseType.lead,
          ),
          const SizedBox(height: 4),
          Text(
            'Counted in the month already. Touch anything below that is wrong.',
            style: SpendWiseType.body,
          ),
          const SizedBox(height: 16),
          PrimaryAction(label: 'Confirm', busy: busy, onPressed: onConfirm),
        ],
      ),
    );
  }
}

/// A sentence that changes how the facts above it should be read.
class _Aside extends StatelessWidget {
  const _Aside(this.text, {this.action, this.onAction});

  final String text;
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 14),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(text, style: SpendWiseType.body),
        if (action case final label?)
          TextButton(
            onPressed: onAction,
            style: quietAction,
            child: Text(label),
          ),
      ],
    ),
  );
}
