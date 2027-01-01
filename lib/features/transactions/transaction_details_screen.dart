import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../core/now.dart';
import '../../app/currencies.dart';
import '../../app/category_tones.dart';
import '../../app/failure_text.dart';
import '../../app/money_words.dart';
import '../../app/motion.dart';
import '../../app/theme.dart';
import '../../core/money.dart';
import '../../widgets/category_picker.dart';
import '../../widgets/entry_mark.dart';
import '../../widgets/entry_seat.dart';
import '../../widgets/glaze_kit.dart';
import '../../widgets/money_figure.dart';
import '../../widgets/shape_kit.dart';
import '../../widgets/waiting_line.dart';
import '../../widgets/spendwise_components.dart';
import '../accounts/wallet/card_flight.dart' show PullBack;
import '../debts/debt_matching.dart';
import '../debts/loan_share.dart';
import '../shell/spendwise_view_model.dart';
import '../subscriptions/subscription_answers.dart';
import '../subscriptions/ways_in.dart';
import 'cost_sheet.dart';
import 'entry_evidence.dart';
import 'entry_facts.dart';
import 'entry_flight.dart';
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
    this.flight,
  });

  final SpendWiseViewModel viewModel;
  final TransactionViewData transaction;

  /// What brought it out of its row, when a row is what opened it.
  final EntryFlight? flight;

  @override
  State<TransactionDetailsScreen> createState() =>
      _TransactionDetailsScreenState();
}

class _TransactionDetailsScreenState extends State<TransactionDetailsScreen> {
  /// Whether a category has been chosen here, which is when it becomes worth
  /// asking if the next payment should go the same way.
  bool _filed = false;
  bool _working = false;
  final _scroll = ScrollController();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  /// Which entry this is. Joined with another it may be the other that stays.
  late String _id = widget.transaction.id;

  SpendWiseViewModel get _model => widget.viewModel;

  /// The entry as it stands. The one handed over is a snapshot from when the
  /// screen was opened, and nearly everything here rewrites it.
  TransactionViewData get _entry =>
      [_id, widget.transaction.id]
          .map((id) => _model.transactions.where((it) => it.id == id))
          .expand((it) => it)
          .firstOrNull ??
      widget.transaction;

  AccountViewData? _account(String? id) =>
      _model.accounts.where((item) => item.id == id).firstOrNull;

  @override
  Widget build(BuildContext context) {
    final page = ListenableBuilder(
      listenable: _model,
      builder: (context, _) => _page(context, _entry),
    );
    final flight = widget.flight;
    if (flight == null) return page;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (popped, _) {
        if (!popped) flight.close();
      },
      child: page,
    );
  }

  /// The page as something that can be pulled down from anywhere on it.
  Widget _pulled(Widget page) {
    final flight = widget.flight;
    if (flight == null) return page;
    return PullBack(
      flight: flight,
      page: _scroll,
      onBack: () {},
      child: ColoredBox(
        color: Colors.transparent,
        child: ValueListenableBuilder(
          valueListenable: flight.ready,
          builder: (_, ready, page) =>
              IgnorePointer(ignoring: !ready, child: page),
          child: page,
        ),
      ),
    );
  }

  Widget _page(BuildContext context, TransactionViewData entry) {
    final debt = entry.debtId == null
        ? null
        : _model.uiDebts.where((item) => item.id == entry.debtId).firstOrNull;
    final transfer = entry.kind == TransactionKind.transfer;
    final cash = transfer && (_account(entry.toAccountId)?.isCash ?? false);
    final files = _model.uiFilesItself(entry.title);
    final money = _model.moneyOf(entry);
    final waiting = money.state == CostState.waiting;
    final matches = debtMatchesFor(transaction: entry, debts: _model.uiDebts);
    // Saying what it cost settles whether it was read right.
    final asks = !entry.isReviewed && !waiting;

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
            onSelected: (value) => switch (value) {
              'delete' => _delete(),
              'join' => _join(),
              _ => saySubscription(context, _model, _entry),
            },
            itemBuilder: (_) => [
              if (subscriptionKeyToSay(_model, _entry) != null)
                const PopupMenuItem(
                  value: 'subscription',
                  child: Text('This is a subscription'),
                ),
              if (_model.joinableWith(_entry).isNotEmpty)
                const PopupMenuItem(
                  value: 'join',
                  child: Text('Join with another entry'),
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
      body: LayoutBuilder(
        builder: (context, space) => SingleChildScrollView(
          controller: _scroll,
          child: _pulled(
            Container(
              constraints: BoxConstraints(minHeight: space.maxHeight),
              padding: EdgeInsets.fromLTRB(
                SpendWiseTheme.gutter,
                6,
                SpendWiseTheme.gutter,
                32 + MediaQuery.viewPaddingOf(context).bottom,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  EntrySeat(
                    key: widget.flight?.head,
                    id: entry.id,
                    child: _Headline(
                      viewModel: _model,
                      entry: entry,
                      tone: debt != null
                          ? toneForDebtKind(debt.kind)
                          : transfer
                          ? SpendWiseColors.mine
                          : _model
                                .tonesFor([entry.category])
                                .of(entry.category),
                      held: debt?.kind == DebtKind.holding,
                      onName: _changeName,
                      onAmount: _changeAmount,
                      onWhen: entry.evidenceCount == 0 ? _changeWhen : null,
                      under: entry.note.isEmpty ? 22 : 10,
                      marks: widget.flight?.marks ?? kAlwaysCompleteAnimation,
                    ),
                  ),
                  if (entry.note.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 22),
                      child: Text(entry.note, style: SpendWiseType.body),
                    ),
                  Reveal(
                    child: waiting
                        ? _NotCounted(
                            viewModel: _model,
                            entry: entry,
                            onAdd: _say,
                          )
                        : null,
                  ),
                  const SizedBox(height: 2),
                  Reveal(
                    child: asks
                        ? Padding(
                            padding: const EdgeInsets.only(bottom: 12),
                            child: _Unconfirmed(
                              entry: entry,
                              busy: _working,
                              onConfirm: _confirm,
                            ),
                          )
                        : null,
                  ),
                  EntryFacts(
                    viewModel: _model,
                    entry: entry,
                    kind: debt != null
                        ? debt.isTotal
                              ? 'Running total'
                              : debt.kind.categoryName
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
                    onCharge: _restate,
                    onSide: _say,
                  ),
                  PartOfSubscription(viewModel: _model, entryId: entry.id),
                  if (cash && entry.between == null)
                    const _Aside(
                      'Still yours, in a pocket. It becomes spending when you record '
                      'what the cash went on.',
                    ),
                  if (_worksOut(entry, money.rate) case final said?)
                    _Aside(said),
                  if (debt != null) ...[
                    const SizedBox(height: 12),
                    AttachedLoan(viewModel: _model, entry: entry, debt: debt),
                  ] else if (transfer) ...[
                    if (transferRefusal(_model.uiDebts) case final said?)
                      _Aside(said),
                  ] else if (matches.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    LoanSuggestion(
                      viewModel: _model,
                      entry: entry,
                      matches: matches,
                    ),
                  ],
                  const SizedBox(height: 18),
                  if (!transfer && debt == null)
                    WhoseMoney(viewModel: _model, entry: entry),
                  // The question quotes it already, while there is one.
                  Reveal(
                    child: asks && entry.quoted.isNotEmpty
                        ? null
                        : EntryEvidence(entry: entry),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// What the two figures came to, and for an exchange, that nothing was spent
  /// by it.
  String? _worksOut(TransactionViewData entry, String? rate) {
    final said = rate == null
        ? null
        : rate[0].toUpperCase() + rate.substring(1);
    return switch (entry.between) {
      final sides? =>
        'Not spent and not earned. It is still yours, in '
            '${currencyWord(sides.to)}.${said == null ? '' : ' $said.'}',
      null => said == null ? null : '$said, with any fee and tax in it.',
    };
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

  /// Touching the large figure. What an account in one currency was charged in
  /// another is asked for by a sheet of its own; anything else is one figure,
  /// restated.
  Future<void> _changeAmount() =>
      _model.moneyOf(_entry).state == CostState.answered ? _say() : _restate();

  /// Says what it came to in the account's own currency, or one side of an
  /// exchange.
  Future<void> _say([String? currency]) async {
    final kept = await askCost(context, _model, _entry, currency: currency);
    if (kept != null && mounted) setState(() => _id = kept);
  }

  /// Puts right a figure that was misread: the whole amount, or what was
  /// charged for one whose cost is known.
  Future<void> _restate() async {
    final entry = _entry;
    final now = entry.between == null
        ? entry.other ?? entry.amount.absolute
        : entry.amount.absolute;
    final current = Money(minorUnits: now.minorUnits, currency: now.currency);
    final amount = await askAmount(
      context,
      title: entry.other == null ? 'How much was it?' : 'What was charged?',
      action: 'Change the amount',
      current: current,
    );
    if (amount == null || amount.minorUnits == current.minorUnits) return;
    await _change(entry, 'Amount changed.', amount: amount);
  }

  Future<void> _changeWhen() async {
    final entry = _entry;
    final at = await askWhen(context, entry.occurredAt.toLocal());
    if (at == null) return;
    await _change(entry, 'Now on ${whenWords(at)}.', occurredAt: at);
  }

  /// Makes one entry of this and the other half of the same money.
  Future<void> _join() async {
    final other = await askEntry(
      context,
      title: 'Which is the other half?',
      detail:
          'Money that left one of your accounts and reached another is one '
          'exchange, and neither spent nor earned.',
      viewModel: _model,
      entries: _model.joinableWith(_entry).take(8),
    );
    if (other == null || !mounted) return;
    final kept = await joinEntries(context, _model, _entry, other);
    if (kept != null && mounted) setState(() => _id = kept);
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
    DateTime? occurredAt,
    bool? remember,
  }) async {
    if (_working || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    final model = _model;
    // Only a change of category says anything about where a payee files. A new
    // name inherits the rule its old one had, unless it already has its own.
    final filed = model.uiFilesItself(was.title);
    final nameFiled = payee != null && model.uiFilesItself(payee);
    final before = was.figureIn(amount?.currency ?? '') ?? was.amount.absolute;
    final figure = Money(
      minorUnits: before.minorUnits,
      currency: before.currency,
    );
    TransactionCorrectionDraft draft({
      TransactionKind? kind,
      String? category,
      String? accountId,
      String? toAccountId,
      String? payee,
      Money? amount,
      DateTime? occurredAt,
      required bool? remember,
    }) => TransactionCorrectionDraft(
      kind: kind ?? was.kind,
      category: category ?? was.category,
      accountId: accountId ?? was.accountId,
      toAccountId: toAccountId ?? was.toAccountId,
      payee: payee ?? was.title,
      // Of an entry with two figures, the one being restated is the one to
      // put back: the other is kept beside it.
      amountMinor: (amount ?? figure).minorUnits,
      currency: (amount ?? figure).currency,
      occurredAt: occurredAt,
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
          occurredAt: occurredAt,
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
                draft(
                  occurredAt: occurredAt == null ? null : was.occurredAt,
                  remember: remember == null ? null : filed,
                ),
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
    final closed = ModalRoute.of(context)!.completed;
    final id = _entry.id;
    final VoidCallback tell;
    try {
      // Gone from the ledger now, whatever becomes of this page or the app. The
      // list is told once the page has closed, so that it is seen to go.
      tell = await model.uiDeleteQuietly(id);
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
    await closed;
    tell();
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

/// When an entry happened, with its year once that is not this one.
String whenWords(DateTime at) => DateFormat(
  at.year == clockNow().year ? 'EEE d MMM, HH:mm' : 'EEE d MMM yyyy, HH:mm',
).format(at);

/// The ledger row, enlarged: its face, its name, its figure, and when.
class _Headline extends StatelessWidget {
  const _Headline({
    required this.viewModel,
    required this.entry,
    required this.tone,
    required this.held,
    required this.onName,
    required this.onAmount,
    required this.onWhen,
    required this.under,
    required this.marks,
  });

  final SpendWiseViewModel viewModel;
  final TransactionViewData entry;
  final Color tone;

  /// What left and what it became, when both are known. Each is changed in the
  /// facts below, so this is not a button.
  Widget? _exchanged(EntryMoney money, Color ink) {
    final arrived = money.beside;
    if (entry.between == null || arrived == null) return null;
    final style = SpendWiseType.figure.copyWith(color: ink);
    return Semantics(
      label: spoken(
        '${formatMoney(money.lead)} became ${formatMoney(arrived)}',
      ),
      excludeSemantics: true,
      child: ConstrainedBox(
        // As tall as it is with the mark beside it, so that a figure stands in
        // one place on every entry.
        constraints: const BoxConstraints(minHeight: kMinInteractiveDimension),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Row(
            children: [
              EntryPart(
                EntryPiece.amount,
                child: Text.rich(moneySpan(money.lead, style: style)),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 9),
                child: Icon(
                  Icons.arrow_forward_rounded,
                  size: 20,
                  color: SpendWiseColors.dim,
                ),
              ),
              Text.rich(moneySpan(arrived, style: style)),
            ],
          ),
        ),
      ),
    );
  }

  /// The bank's own time is proof and stays as it is. One typed by hand can
  /// be put right, and the space [under] it answers the finger too.
  Widget _when(DateTime at) {
    final words = Padding(
      padding: EdgeInsets.only(bottom: under),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(
            child: TurningText(whenWords(at), style: SpendWiseType.body),
          ),
          if (onWhen != null) ...[const SizedBox(width: 3), const ChangeMark()],
        ],
      ),
    );
    return onWhen == null
        ? words
        : Semantics(
            button: true,
            hint: 'Change the date',
            child: Pressable(onTap: onWhen, child: words),
          );
  }

  /// Somebody else's money, which is drawn in neither of the colours that
  /// mean the owner's.
  final bool held;
  final VoidCallback onName, onAmount;

  /// Null where the date came from a bank.
  final VoidCallback? onWhen;

  /// How plainly the marks beside the name and the figure are there: they
  /// stand where those are going to be.
  final Animation<double> marks;

  /// The space between the date and what follows it.
  final double under;

  @override
  Widget build(BuildContext context) {
    final at = entry.occurredAt.toLocal();
    final money = viewModel.moneyOf(entry);
    final waiting = money.state == CostState.waiting;
    final ink = held || waiting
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
            EntryPart(
              EntryPiece.mark,
              child: AnimatedSwitcher(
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
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Changeable(
                label: 'Change the name',
                marks: marks,
                onTap: onName,
                child: EntryPart(
                  EntryPiece.name,
                  child: TurningText(entry.title, style: SpendWiseType.lead),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        if (_exchanged(money, ink) case final both?)
          both
        else
          Changeable(
            label: money.state == CostState.answered
                ? 'Change what it cost'
                : 'Change the amount',
            onTap: onAmount,
            marks: marks,
            child: EntryPart(
              EntryPiece.amount,
              child: AnimatedSwitcher(
                duration: Motion.of(context, Motion.base),
                switchInCurve: Motion.curve,
                switchOutCurve: Motion.curve,
                layoutBuilder: (current, previous) => Stack(
                  alignment: Alignment.centerLeft,
                  children: [...previous, ?current],
                ),
                child: MoneyFigure(
                  // The size of a figure travels. One that turns round, or into
                  // another currency, only becomes the other.
                  key: ValueKey((
                    money.lead.currency,
                    money.lead.minorUnits < 0,
                  )),
                  money.lead,
                  signed: entry.kind != TransactionKind.transfer,
                  travel: Motion.slow,
                  style: SpendWiseType.figure.copyWith(color: ink),
                ),
              ),
            ),
          ),
        _when(at),
      ],
    );
  }
}

/// Why a charge is in no balance yet, and the way to put it in one.
class _NotCounted extends StatelessWidget {
  const _NotCounted({
    required this.viewModel,
    required this.entry,
    required this.onAdd,
  });

  final SpendWiseViewModel viewModel;
  final TransactionViewData entry;
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    final money = viewModel.moneyOf(entry);
    final name = viewModel.accounts
        .where((item) => item.id == money.accountId)
        .firstOrNull
        ?.name;
    final missing = name == null
        ? 'what it was in ${money.asks}'
        : switch (entry.between) {
            final sides? when sides.to == money.asks => 'what arrived in $name',
            _? => 'what left $name',
            null when entry.kind == TransactionKind.income =>
              'what reached $name',
            null => 'what it took from $name',
          };
    return Padding(
      padding: const EdgeInsets.only(bottom: 22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            entry.evidenceCount > 0
                ? 'Not counted yet. The alert says '
                      '${formatMoney(money.lead.absolute)}, but not $missing.'
                : 'Not counted yet. Add $missing.',
            style: SpendWiseType.body.copyWith(color: SpendWiseColors.fg),
          ),
          const SizedBox(height: 16),
          PrimaryAction(label: addWords(entry), onPressed: onAdd),
        ],
      ),
    );
  }
}

/// An entry the app was not sure of, answered where it is being looked at,
/// against the words it was read from. What is wrong with it is changed in the
/// facts below; this is for when nothing is.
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
    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final alert in entry.quoted) ...[
            AlertWords(entry: entry, alert: alert),
            const SizedBox(height: 16),
          ],
          Text('Is this right?', style: SpendWiseType.lead),
          const SizedBox(height: 4),
          Text(
            'Already counted. Touch anything below that is wrong.',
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
  const _Aside(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 14),
    child: Text(text, style: SpendWiseType.body),
  );
}
