import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../core/now.dart';
import '../../app/currencies.dart';
import '../../app/failure_text.dart';
import '../../app/motion.dart';
import '../../app/theme.dart';
import '../../core/money.dart';
import '../../app/category_tones.dart';
import '../../app/money_words.dart';
import '../../widgets/entry_mark.dart';
import '../../widgets/shape_kit.dart';
import '../shell/spendwise_view_model.dart';
import 'entry_facts.dart';
import 'entry_sheets.dart';

/// What the sheet was answered with. [join] is the entry this one turned out
/// to be, in which case there is no cost to record.
typedef _Answer = ({MoneyViewData cost, bool alreadyInBalance, String? join});

/// Asks what [entry] came to in the currency its account keeps, saves the
/// answer, and leaves the way back.
///
/// The one place that figure is given, wherever the entry is seen: a payment
/// still waiting, a cost to put right, or either side of an exchange, which is
/// the only entry that has to say which [currency] is meant.
///
/// [given] is a figure already typed somewhere else, where saving it at once
/// could count the same money twice.
///
/// Returns the entry that now holds the money, which after joining two may be
/// the other one, or null when nothing was saved.
Future<String?> askCost(
  BuildContext context,
  SpendWiseViewModel viewModel,
  TransactionViewData entry, {
  String? currency,
  MoneyViewData? given,
}) async {
  final messenger = ScaffoldMessenger.of(context);
  final answer = await showEntrySheet<_Answer>(
    context,
    (_) => CostSheet(
      viewModel: viewModel,
      entry: entry,
      currency:
          currency ?? viewModel.moneyOf(entry).asks ?? entry.amount.currency,
      given: given,
    ),
  );
  return switch (answer) {
    null => null,
    (:final join?, cost: _, alreadyInBalance: _) => _keep(
      messenger,
      () => viewModel.uiJoinTransactions(entry.id, join),
      'Joined into one entry',
      viewModel,
      [entry.id, join],
    ),
    (:final cost, :final alreadyInBalance, join: _) => _keep(
      messenger,
      () => viewModel.uiPriceTransaction(
        entry.id,
        cost,
        alreadyInBalance: alreadyInBalance,
      ),
      entry.uncounted
          ? '${formatMoney(cost)} counted'
          : entry.between == null
          ? 'Cost changed'
          : 'Amount changed',
      viewModel,
      [entry.id],
    ),
  };
}

/// Makes one entry of two that are the same money, and leaves the way back.
/// Returns the one that stays.
Future<String?> joinEntries(
  BuildContext context,
  SpendWiseViewModel viewModel,
  TransactionViewData entry,
  TransactionViewData other,
) => _keep(
  ScaffoldMessenger.of(context),
  () => viewModel.uiJoinTransactions(entry.id, other.id),
  'Joined into one entry',
  viewModel,
  [entry.id, other.id],
);

/// Saves, says so, and offers the way back. Returns whichever of [ids] is
/// still an entry, or null when it could not be saved.
Future<String?> _keep(
  ScaffoldMessengerState messenger,
  Future<Undo> Function() save,
  String said,
  SpendWiseViewModel viewModel,
  List<String> ids,
) async {
  void failed(String what, Object error) =>
      messenger.showSnackBar(SnackBar(content: Text(failureText(what, error))));
  try {
    final undo = await save();
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        changeReceipt(
          said,
          onUndo: () => undo().catchError(
            (Object error) => failed('Could not undo that', error),
          ),
        ),
      );
    return ids
        .where((id) => viewModel.transactions.any((item) => item.id == id))
        .firstOrNull;
  } catch (error) {
    failed('Could not save that', error);
    return null;
  }
}

/// One figure, and what it would do to the balance before anything is saved.
///
/// There are two ways to count the same money twice, and both are put as a
/// question here: a balance corrected since may already hold it, and the bank
/// may have sent an alert of its own that is already an entry.
class CostSheet extends StatefulWidget {
  const CostSheet({
    super.key,
    required this.viewModel,
    required this.entry,
    required this.currency,
    this.given,
  });

  final SpendWiseViewModel viewModel;
  final TransactionViewData entry;

  /// The currency being asked for.
  final String currency;
  final MoneyViewData? given;

  @override
  State<CostSheet> createState() => _CostSheetState();
}

class _CostSheetState extends State<CostSheet> {
  /// What it came to until now, when this is putting an answer right.
  late final _was = widget.entry.uncounted
      ? null
      : widget.entry.figureIn(widget.currency);
  late final _amount = () {
    final text = switch (_was ?? widget.given) {
      final it? => typedAmount(
        Money(minorUnits: it.minorUnits, currency: it.currency),
      ),
      null => '',
    };
    return TextEditingController(text: text)
      ..selection = TextSelection(baseOffset: 0, extentOffset: text.length);
  }();

  /// Whether the balance somebody set by hand since already had this in it.
  bool? _already;

  /// Entries that may be this same money, once the button has found some.
  List<TransactionViewData> _matches = const [];
  String? _picked;

  SpendWiseViewModel get _model => widget.viewModel;
  TransactionViewData get _entry => widget.entry;

  /// The side of an exchange being asked about; null for anything else.
  bool? get _arriving => switch (_entry.between) {
    final sides? => sides.to == widget.currency,
    null => null,
  };
  bool get _incoming => _arriving ?? _entry.kind == TransactionKind.income;

  late final AccountViewData? _account = () {
    final id = _arriving == true
        ? _entry.toAccountId
        : _entry.accountId ?? _entry.toAccountId;
    return _model.accounts.where((item) => item.id == id).firstOrNull;
  }();

  /// When the balance was last corrected by hand after this, asked with the
  /// smallest figure there is so that the sheet is one shape from the start.
  late final DateTime? _corrected = _model
      .uiPreviewCost(_entry.id, MoneyViewData(1, currency: widget.currency))
      .correctedOn;

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  MoneyViewData? get _cost {
    final typed = Money.tryParseTyped(_amount.text, currency: widget.currency);
    if (typed == null || typed.isZero || typed.isNegative) return null;
    return MoneyViewData(typed.minorUnits, currency: typed.currency);
  }

  bool get _ready {
    final cost = _cost;
    return cost != null &&
        cost.minorUnits != _was?.minorUnits &&
        (_corrected == null || _already != null);
  }

  void _press() {
    if (!_ready) return;
    final found = _model.uiPreviewCost(_entry.id, _cost!).matches;
    if (found.isEmpty) return _finish();
    FocusScope.of(context).unfocus();
    setState(() {
      _matches = found;
      _picked = found.length == 1 ? found.single.id : null;
    });
  }

  void _finish({String? join}) => Navigator.pop<_Answer>(context, (
    cost: _cost!,
    alreadyInBalance: _already ?? false,
    join: join,
  ));

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: _matches.isEmpty,
    onPopInvokedWithResult: (popped, _) {
      if (!popped) setState(() => _matches = const []);
    },
    child: AnimatedSize(
      duration: Motion.of(context, Motion.base),
      curve: Motion.curve,
      alignment: Alignment.topCenter,
      child: AnimatedSwitcher(
        duration: Motion.of(context, Motion.base),
        switchInCurve: Motion.curve,
        switchOutCurve: Motion.curve,
        // The one leaving takes no room, so the sheet is only ever on its way
        // to the height of the one arriving.
        layoutBuilder: (current, previous) => Stack(
          children: [
            for (final it in previous)
              Positioned(top: 0, left: 0, right: 0, child: it),
            ?current,
          ],
        ),
        child: _matches.isEmpty
            ? KeyedSubtree(
                key: const ValueKey('figure'),
                child: ListenableBuilder(
                  listenable: _amount,
                  builder: (context, _) => _figure(context),
                ),
              )
            : KeyedSubtree(
                key: const ValueKey('match'),
                child: _match(context),
              ),
      ),
    ),
  );

  // ---- the figure --------------------------------------------------------

  Widget _figure(BuildContext context) {
    final cost = _cost;
    final preview = cost == null
        ? const CostPreviewData()
        : _model.uiPreviewCost(_entry.id, cost);
    final scale = MediaQuery.textScalerOf(context).scale(1);
    final warning = switch (preview.unlike) {
      final far? =>
        'That is ${formatMoney(far.now)} per ${far.unit}. Last time it was '
            '${formatMoney(far.last)}. '
            '${far.low ? 'Is a zero missing?' : 'Is there a zero too many?'}',
      null => null,
    };
    return EntrySheet(
      title: _title,
      detail: _detail,
      children: [
        MediaQuery.withClampedTextScaling(
          // Doubled, a figure of five digits no longer fits its field.
          maxScaleFactor: 1.3,
          child: AmountEntry(
            controller: _amount,
            // A second space: before a figure this large one looks like none.
            currency: '${widget.currency} ',
            hint: '0',
            onSubmitted: _press,
            // The balance and the button come up with it.
            below: (_corrected == null ? 150 : 290) * scale,
          ),
        ),
        const SizedBox(height: 14),
        if (_corrected case final on?) ...[
          Text(
            'You corrected this balance ${_when(on)}. Was this '
            '${_entry.kind == TransactionKind.expense ? 'payment' : 'money'} '
            'already ${_incoming ? 'in' : 'gone from'} it?',
            style: SpendWiseType.row,
          ),
          const SizedBox(height: 4),
          ..._choices(preview),
          if (warning != null) ...[
            const SizedBox(height: 4),
            _note(warning, warns: true),
          ],
        ] else ...[
          ..._balances(preview),
          const SizedBox(height: 4),
          ConstrainedBox(
            // Two lines whatever it says, so that nothing under it moves.
            constraints: BoxConstraints(
              minHeight:
                  2 *
                  scale *
                  SpendWiseType.meta.fontSize! *
                  SpendWiseType.meta.height!,
            ),
            child: warning != null
                ? _note(warning, warns: true)
                : _note(switch (preview.rate) {
                    final said? => '${_capital(said)}.',
                    null when cost == null =>
                      'Your bank’s app or statement shows it.',
                    null => '',
                  }),
          ),
        ],
        const SizedBox(height: 18),
        PrimaryAction(
          label: cost == null
              ? 'Count it'
              : _was == null
              ? 'Count ${formatMoney(cost)}'
              : 'Change it to ${formatMoney(cost)}',
          onPressed: _ready ? _press : null,
        ),
      ],
    );
  }

  /// What was charged, or what the other side of an exchange came to.
  String get _charge {
    final figures = [_entry.amount.absolute, ?_entry.other];
    return formatMoney(
      figures.where((it) => it.currency != widget.currency).firstOrNull ??
          figures.first,
    );
  }

  /// Broken after "this", so that the figure is never left on a line alone.
  String get _title => switch (_arriving) {
    true => 'What arrived in\n${_account?.name ?? 'the account'}?',
    false => 'What left\n${_account?.name ?? 'the account'}?',
    null =>
      'What did this\n$_charge '
          '${_entry.kind == TransactionKind.income ? 'add' : 'cost'}?',
  };

  String get _detail {
    final on = _day(_entry.occurredAt);
    String named(String? id) =>
        _model.accounts.where((item) => item.id == id).firstOrNull?.name ??
        'the account';
    return switch (_arriving) {
      true => '$_charge left ${named(_entry.accountId)} on $on.',
      false => '$_charge arrived in ${named(_entry.toAccountId)} on $on.',
      null when _entry.kind == TransactionKind.income =>
        '${_entry.title}, $on. Give the full amount your bank added.',
      null =>
        '${_entry.title}, $on. Give the full amount your bank took, fees and '
            'tax too.',
    };
  }

  List<Widget> _balances(CostPreviewData preview) {
    if (preview.balances.isEmpty) {
      return [
        if (_account case final account?)
          BalanceLine(
            viewModel: _model,
            account: account.name,
            before: account.balance,
          ),
      ];
    }
    return [
      for (final (:account, :before, :after) in preview.balances)
        BalanceLine(
          viewModel: _model,
          account: account,
          before: before,
          after: after,
        ),
    ];
  }

  List<Widget> _choices(CostPreviewData preview) {
    final move = preview.balances.firstOrNull;
    final name = _account?.name ?? 'It';
    final holds = move?.before ?? _account?.balance;
    return [
      for (final (already, title, detail) in [
        (
          true,
          _incoming ? 'Yes, it was already in' : 'Yes, it was already gone',
          holds == null ? null : '$name stays at ${_balance(holds)}',
        ),
        (
          false,
          _incoming ? 'No, add it now' : 'No, take it off now',
          move == null
              ? '$name goes ${_incoming ? 'up' : 'down'} by it'
              : '$name becomes ${_balance(move.after)}',
        ),
      ])
        ChoiceRow(
          title: title,
          detail: detail,
          selected: _already == already,
          onTap: () => setState(() => _already = already),
        ),
    ];
  }

  String _balance(MoneyViewData money) =>
      _model.wordsFor(money, signed: money.minorUnits < 0);

  Widget _note(String said, {bool warns = false}) => Semantics(
    liveRegion: true,
    label: spoken(said),
    excludeSemantics: true,
    child: Text(
      said,
      style: SpendWiseType.meta.copyWith(
        color: warns ? SpendWiseColors.warning : null,
      ),
    ),
  );

  static String _capital(String said) =>
      said[0].toUpperCase() + said.substring(1);

  static String _day(DateTime at) {
    final local = at.toLocal();
    return DateFormat(local.year == clockNow().year ? 'd MMM' : 'd MMM yyyy')
        .format(local);
  }

  static String _when(DateTime at) {
    final local = at.toLocal();
    return DateUtils.isSameDay(local, clockNow())
        ? 'today at ${DateFormat('HH:mm').format(local)}'
        : 'on ${_day(local)}';
  }

  // ---- the same money, already here --------------------------------------

  Widget _match(BuildContext context) {
    final several = _matches.length > 1;
    final marks = EntryMarks(_model);
    final move = _entry.kind == TransactionKind.transfer;
    Widget face(TransactionViewData item) => marks.of(
      item,
      item.kind == TransactionKind.transfer
          ? SpendWiseColors.mine
          : _model.tonesFor([item.category]).of(item.category),
    );
    String told(TransactionViewData item) =>
        '${_day(item.occurredAt)}, '
        '${item.evidenceCount > 0 ? 'from an alert' : 'added by hand'}';
    return EntrySheet(
      title: several ? 'Is it one of these?' : 'Are these the same?',
      detail:
          '${_account?.name ?? 'The account'} already has '
          '${several ? '${_matches.length} entries' : 'an entry'} for exactly '
          '${formatMoney(_cost!)}.',
      children: [
        RegisterRow(
          name: _entry.title,
          meta: '${_day(_entry.occurredAt)}, the one you are adding',
          amount: _charge,
          amountColor: SpendWiseColors.fg,
          mark: face(_entry),
        ),
        for (final item in _matches)
          if (several)
            ChoiceRow(
              title: item.title,
              detail: told(item),
              trailing: _model.wordsFor(item.amount, signed: true),
              mark: face(item),
              selected: _picked == item.id,
              onTap: () => setState(() => _picked = item.id),
            )
          else
            RegisterRow(
              name: item.title,
              meta: told(item),
              amount: _model.wordsFor(item.amount.absolute),
              amountColor: item.kind == TransactionKind.income
                  ? SpendWiseColors.keep
                  : SpendWiseColors.spend,
              mark: face(item),
            ),
        const SizedBox(height: 10),
        Text(
          'Joined, they become one entry and count once.',
          style: SpendWiseType.body,
        ),
        const SizedBox(height: 18),
        PrimaryAction(
          label: move ? 'Same money, join them' : 'Same payment, join them',
          onPressed: _picked == null ? null : () => _finish(join: _picked),
        ),
        const SizedBox(height: 4),
        SizedBox(
          width: double.infinity,
          child: TextButton(
            onPressed: _finish,
            style: TextButton.styleFrom(
              foregroundColor: SpendWiseColors.dim,
              minimumSize: const Size.fromHeight(kMinInteractiveDimension),
            ),
            child: Text(
              move ? 'Separate money, count both' : 'Two payments, count both',
              textAlign: TextAlign.center,
            ),
          ),
        ),
      ],
    );
  }
}
