import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../../app/currencies.dart';
import '../../app/failure_text.dart';
import '../../app/motion.dart';
import '../../app/theme.dart';
import '../../core/money.dart';
import '../../widgets/category_picker.dart';
import '../../widgets/chooser_kit.dart';
import '../../widgets/glaze_kit.dart';
import '../../widgets/shape_kit.dart';
import '../accounts/account_mark.dart';
import '../debts/debt_sheets.dart';
import '../shell/spendwise_view_model.dart';
import 'cost_sheet.dart';
import 'entry_parts.dart';
import 'entry_sheets.dart' show typedAmount;

class ManualTransactionSheet extends StatefulWidget {
  const ManualTransactionSheet({
    super.key,
    required this.viewModel,
    this.startAmount,
    this.startKind = TransactionKind.expense,
    this.startAccountId,
    this.startAt,
  });
  final SpendWiseViewModel viewModel;

  /// What is already known when the sheet opens. All of it can be changed, and
  /// nothing is saved until the owner says so.
  final MoneyViewData? startAmount;
  final TransactionKind startKind;
  final String? startAccountId;
  final DateTime? startAt;
  @override
  State<ManualTransactionSheet> createState() => _ManualTransactionSheetState();
}

class _ManualTransactionSheetState extends State<ManualTransactionSheet> {
  final formKey = GlobalKey<FormState>();
  final title = TextEditingController();
  late final amount = TextEditingController(
    text: switch (widget.startAmount) {
      final money? => typedAmount(
        Money(minorUnits: money.minorUnits, currency: money.currency),
      ),
      null => '',
    },
  );
  final arrived = TextEditingController();
  final note = TextEditingController();
  late TransactionKind kind = widget.startKind;
  late String? accountId = widget.startAccountId;

  /// The currency of the account this entry is being filed against, so
  /// the field is labelled and parsed as the same thing. It used to be
  /// labelled with the account's currency and parsed as rupees.
  String get _currency => _keeps(accountId) ?? widget.viewModel.homeCurrency;

  String? _keeps(String? id) => widget.viewModel.accounts
      .where((account) => account.id == id)
      .firstOrNull
      ?.currency;

  /// The currency this arrives in, where that is not the one it left in. No
  /// rate here could turn one into the other, so what arrived is asked too.
  String? get _arrivesIn => switch (_keeps(toAccountId)) {
    final to?
        when kind == TransactionKind.transfer &&
            toAccountId != accountId &&
            to != _currency =>
      to,
    _ => null,
  };
  String? toAccountId;
  String category = 'Other';
  bool saving = false;

  /// Whether this movement is somebody else's business, asked here rather
  /// than only afterwards.
  ///
  /// A debt is a property of an entry, which is right -- money lent really
  /// did leave an account -- but the only way to say so was to save the
  /// entry, find it in the register, open it, scroll past the balance trail
  /// and answer "Whose money was it". Ten steps, and the second half is
  /// discoverable only by somebody who already knows. Cash lending is the
  /// one money story in this app with no bank alert behind it, so it is
  /// exactly the story the rest of the pipeline cannot help with.
  bool lending = false;
  late DateTime occurredAt = widget.startAt ?? DateTime.now();
  @override
  void dispose() {
    title.dispose();
    amount.dispose();
    arrived.dispose();
    note.dispose();
    super.dispose();
  }

  /// Whether the note and the lending question are showing.
  bool more = false;

  @override
  Widget build(BuildContext context) {
    final accounts = widget.viewModel.accounts;
    accountId ??= accounts.firstOrNull?.id;
    final transfer = kind == TransactionKind.transfer;
    final motion = Motion.of(context, Motion.base);

    return SafeArea(
      top: false,
      minimum: const EdgeInsets.only(bottom: 16),
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          SpendWiseTheme.gutter,
          0,
          SpendWiseTheme.gutter,
          MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: Form(
          key: formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Flexible(
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _AmountField(
                        controller: amount,
                        currency: _currency,
                        named: widget.viewModel.keepsManyCurrencies,
                        validator: (value) {
                          final parsed = Money.tryParseTyped(
                            value ?? '',
                            currency: _currency,
                          );
                          return parsed == null ||
                                  parsed.isZero ||
                                  parsed.isNegative
                              ? 'Enter a positive amount (up to 2 decimals)'
                              : null;
                        },
                      ),
                      const SizedBox(height: 12),
                      ViewToggle(
                        options: const ['Expense', 'Income', 'Transfer'],
                        selected: kind.index,
                        onSelected: (index) =>
                            _setKind(TransactionKind.values[index]),
                      ),
                      const SizedBox(height: 14),
                      _Line(
                        label: transfer ? 'From' : 'Account',
                        value: _accountName(accountId),
                        onTap: () => _pickAccount(destination: false),
                        validator: () =>
                            accountId == null ? 'Add an account first' : null,
                      ),
                      AnimatedSize(
                        duration: motion,
                        curve: Motion.curve,
                        alignment: Alignment.topCenter,
                        child: transfer
                            ? _Line(
                                label: 'To',
                                value: _accountName(toAccountId),
                                onTap: () => _pickAccount(destination: true),
                                validator: () =>
                                    toAccountId == null ||
                                        toAccountId == accountId
                                    ? 'Choose a different destination account'
                                    : null,
                              )
                            : const SizedBox(width: double.infinity),
                      ),
                      Reveal(
                        child: _arrivesIn == null
                            ? null
                            : _Line.typed(
                                label: 'Arrived',
                                controller: arrived,
                                hint: 'If known',
                                currency: _arrivesIn,
                                validator: () =>
                                    arrived.text.trim().isNotEmpty &&
                                        _arrived == null
                                    ? 'Enter a positive amount'
                                    : null,
                              ),
                      ),
                      _Line(
                        label: 'Category',
                        value: category,
                        onTap: _pickCategory,
                      ),
                      _Line.typed(
                        label: 'Name',
                        controller: title,
                        hint: 'Who or what for',
                        validator: () =>
                            title.text.trim().isEmpty ? 'Give it a name' : null,
                      ),
                      _Line(
                        label: 'When',
                        value: _when(occurredAt),
                        onTap: _pickDateTime,
                      ),
                      AnimatedSize(
                        duration: motion,
                        curve: Motion.curve,
                        alignment: Alignment.topCenter,
                        child: more
                            ? Column(
                                children: [
                                  _Line.typed(
                                    label: 'Note',
                                    controller: note,
                                    hint: 'Optional',
                                  ),
                                  if (!transfer)
                                    SwitchListTile(
                                      value: lending,
                                      onChanged: saving
                                          ? null
                                          : (value) =>
                                                setState(() => lending = value),
                                      contentPadding: EdgeInsets.zero,
                                      title: Text(
                                        'This is money lent, borrowed or held',
                                        style: SpendWiseType.row.copyWith(
                                          color: SpendWiseColors.fg,
                                        ),
                                      ),
                                    ),
                                ],
                              )
                            : Align(
                                alignment: Alignment.centerLeft,
                                child: TextButton(
                                  style: TextButton.styleFrom(
                                    foregroundColor: SpendWiseColors.dim,
                                    padding: EdgeInsets.zero,
                                    minimumSize: const Size.square(
                                      kMinInteractiveDimension,
                                    ),
                                  ),
                                  onPressed: () => setState(() => more = true),
                                  child: Text(
                                    transfer
                                        ? 'Add a note'
                                        : 'Add a note, or say it was lent or '
                                              'borrowed',
                                  ),
                                ),
                              ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 10),
              PrimaryAction(
                label: switch (kind) {
                  TransactionKind.expense => 'Add expense',
                  TransactionKind.income => 'Add income',
                  TransactionKind.transfer => 'Add transfer',
                },
                busy: saving,
                onPressed: _save,
              ),
            ],
          ),
        ),
      ),
    );
  }

  MoneyViewData? get _arrived {
    final currency = _arrivesIn;
    if (currency == null) return null;
    final typed = Money.tryParseTyped(arrived.text, currency: currency);
    return typed == null || typed.isZero || typed.isNegative
        ? null
        : MoneyViewData(typed.minorUnits, currency: currency);
  }

  String? _accountName(String? id) => widget.viewModel.accounts
      .where((account) => account.id == id)
      .firstOrNull
      ?.name;

  void _setKind(TransactionKind next) => setState(() {
    kind = next;
    // A category belongs to a direction; one that no longer fits is not kept
    // quietly.
    final now = widget.viewModel.uiCategories
        .where((item) => item.name == category)
        .firstOrNull;
    if (now != null && !now.suits(next)) category = 'Other';
  });

  Future<void> _pickCategory() async {
    final picked = await pickCategory(
      context,
      viewModel: widget.viewModel,
      kind: kind,
      current: category,
    );
    if (picked != null && mounted) setState(() => category = picked);
  }

  Future<void> _pickAccount({required bool destination}) async {
    final current = destination ? toAccountId : accountId;
    final picked = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      useSafeArea: true,
      builder: (context) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final account in widget.viewModel.accounts)
                if (!destination || account.id != accountId)
                  ChoiceRow(
                    title: account.name,
                    // Which one is chosen decides what is being typed.
                    detail: widget.viewModel.keepsManyCurrencies
                        ? account.currency
                        : null,
                    leading: AccountMark(
                      viewModel: widget.viewModel,
                      account: account,
                      size: 32,
                    ),
                    selected: account.id == current,
                    onTap: () => Navigator.pop(context, account.id),
                  ),
            ],
          ),
        ),
      ),
    );
    if (picked == null || !mounted) return;
    setState(() => destination ? toAccountId = picked : accountId = picked);
  }

  Future<void> _save() async {
    if (!formKey.currentState!.validate()) return;
    setState(() => saving = true);
    final units = Money.tryParseTyped(
      amount.text,
      currency: _currency,
    )!.minorUnits;
    final before = {for (final item in widget.viewModel.transactions) item.id};
    try {
      await widget.viewModel.saveManualTransaction(
        ManualTransactionDraft(
          title: title.text.trim(),
          amount: MoneyViewData(units, currency: _currency),
          kind: kind,
          accountId: accountId!,
          toAccountId: toAccountId,
          category: category,
          occurredAt: occurredAt,
          note: note.text.trim(),
        ),
      );
      if (!mounted) return;
      final landed = _arrived;
      if (landed != null || lending && kind != TransactionKind.transfer) {
        // The one that was not there before. Saving does not hand it back, and
        // widening that signature would reach every fake that implements the
        // plain view model.
        final saved = widget.viewModel.transactions
            .where((item) => !before.contains(item.id))
            .firstOrNull;
        if (saved != null) {
          // It is written. Nothing turns behind the question that follows.
          setState(() => saving = false);
          if (landed != null) {
            await _land(saved, landed);
          } else {
            await markAsLoan(
              context,
              viewModel: widget.viewModel,
              transaction: saved,
            );
          }
          if (!mounted) return;
        }
      }
      Navigator.pop(context);
    } catch (error) {
      if (!mounted) return;
      setState(() => saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(failureText('Could not save transaction', error)),
        ),
      );
    }
  }

  /// Says what arrived. Asked about first where the money may already be
  /// counted: in a balance put right since, or in an entry of its own.
  Future<void> _land(TransactionViewData saved, MoneyViewData landed) async {
    final model = widget.viewModel;
    final preview = model.uiPreviewCost(saved.id, landed);
    if (preview.correctedOn == null && preview.matches.isEmpty) {
      await model.uiPriceTransaction(saved.id, landed);
    } else {
      await askCost(context, model, saved, given: landed);
    }
  }

  Future<void> _pickDateTime() async {
    final date = await showDatePicker(
      context: context,
      initialDate: occurredAt,
      firstDate: DateTime(2000),
      lastDate: DateTime.now().add(const Duration(days: 1)),
    );
    if (date == null || !mounted) return;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(occurredAt),
    );
    if (time == null || !mounted) return;
    setState(
      () => occurredAt = DateTime(
        date.year,
        date.month,
        date.day,
        time.hour,
        time.minute,
      ),
    );
  }

  String _when(DateTime value) {
    final now = DateTime.now();
    final time = DateFormat('HH:mm').format(value);
    return DateUtils.isSameDay(value, now)
        ? 'Today, $time'
        : '${DateFormat('EEE d MMM yyyy').format(value)}, $time';
  }
}

/// The figure being recorded, typed at the size it matters.
class _AmountField extends StatelessWidget {
  const _AmountField({
    required this.controller,
    required this.currency,
    required this.named,
    required this.validator,
  });

  final TextEditingController controller;
  final String currency;

  /// Whether the currency leads, as it does wherever there are several.
  final bool named;
  final FormFieldValidator<String> validator;

  @override
  Widget build(BuildContext context) => MediaQuery.withClampedTextScaling(
    // Already the largest thing on the sheet; doubled again it would not fit
    // the number it is for.
    maxScaleFactor: 1.2,
    child: ValueListenableBuilder(
      valueListenable: controller,
      builder: (context, value, _) {
        // Shrinks as it grows, so the whole number is always on screen.
        final room = MediaQuery.sizeOf(context).width * .82 - (named ? 88 : 48);
        final size = (room / math.max(1, value.text.length) / .66).clamp(
          26.0,
          SpendWiseType.hero.fontSize!,
        );
        return TextFormField(
          controller: controller,
          autofocus: true,
          validator: validator,
          inputFormatters: [GroupedAmountFormatter()],
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          style: SpendWiseType.hero.copyWith(
            fontSize: size,
            color: SpendWiseColors.fg,
          ),
          decoration: InputDecoration(
            filled: false,
            contentPadding: EdgeInsets.zero,
            border: InputBorder.none,
            enabledBorder: InputBorder.none,
            focusedBorder: InputBorder.none,
            errorBorder: InputBorder.none,
            focusedErrorBorder: InputBorder.none,
            constraints: const BoxConstraints(minHeight: 76),
            hintText: '0',
            hintStyle: SpendWiseType.hero.copyWith(color: SpendWiseColors.edge),
            prefixText: named ? '$currency  ' : null,
            prefixStyle: SpendWiseType.lead.copyWith(
              color: SpendWiseColors.dim,
            ),
            suffixText: named ? null : currency,
            suffixStyle: SpendWiseType.lead.copyWith(
              color: SpendWiseColors.dim,
            ),
          ),
        );
      },
    ),
  );
}

/// Groups thousands as a number is typed: 125000 reads 125,000.
///
/// A comma that is typed is a decimal point, which is what it is on the
/// keyboards that offer one. Anything else unexpected is left for the
/// validator to refuse rather than silently repaired.
class GroupedAmountFormatter extends TextInputFormatter {
  /// Commas between the thousands of a plain figure, decimals left alone.
  static String group(String plain) {
    final parts = plain.split('.');
    parts[0] = parts[0].replaceAllMapped(
      RegExp(r'\B(?=(\d{3})+$)'),
      (_) => ',',
    );
    return parts.join('.');
  }

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue old,
    TextEditingValue next,
  ) {
    var text = next.text;
    final caret = next.selection.end < 0 ? text.length : next.selection.end;
    final typedOne = text.length == old.text.length + 1;
    if (typedOne && caret > 0 && text[caret - 1] == ',') {
      text = text.replaceRange(caret - 1, caret, '.');
    } else if (!typedOne && text.length > old.text.length) {
      // Pasted "1,50" is one and a half, not a hundred and fifty.
      text = text.replaceFirstMapped(
        RegExp(r'^(\d+),(\d{1,2})$'),
        (match) => '${match[1]}.${match[2]}',
      );
    }
    final after = text.substring(caret).replaceAll(',', '').length;
    final parts = text.replaceAll(',', '').split('.');
    if (parts.length > 2 || parts.any((p) => p.contains(RegExp(r'\D')))) {
      return next;
    }
    final grouped = group(parts.join('.'));
    // Keep the caret in front of the same digits it was in front of.
    var at = grouped.length;
    for (var left = after; left > 0; at--) {
      if (grouped[at - 1] != ',') left--;
    }
    // Never just after a comma, where a backspace would delete nothing.
    if (at > 0 && at < grouped.length && grouped[at - 1] == ',') at--;
    return TextEditingValue(
      text: grouped,
      selection: TextSelection.collapsed(offset: at),
    );
  }
}

/// One fact about the entry: what it is on the left, its answer on the right.
class _Line extends StatelessWidget {
  const _Line({
    required this.label,
    required this.value,
    required this.onTap,
    this.validator,
  }) : controller = null,
       currency = null,
       hint = '';

  const _Line.typed({
    required this.label,
    required TextEditingController this.controller,
    required this.hint,
    this.currency,
    this.validator,
  }) : value = null,
       onTap = null;

  final String label;
  final String? value;
  final VoidCallback? onTap;
  final TextEditingController? controller;
  final String hint;

  /// Set when it is a figure being typed, and says which currency it is in.
  final String? currency;
  final String? Function()? validator;

  @override
  Widget build(BuildContext context) => FormField<void>(
    validator: (_) => validator?.call(),
    builder: (field) {
      final line = ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 50),
        child: Row(
          children: [
            ConstrainedBox(
              // Large text folds the label sooner than it hides the figure.
              constraints: BoxConstraints(
                maxWidth: currency == null ? double.infinity : 150,
              ),
              child: Text(
                [label, ?currency].join(' in '),
                style: SpendWiseType.row.copyWith(color: SpendWiseColors.dim),
              ),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: controller == null
                  ? Text(
                      value ?? 'Choose',
                      textAlign: TextAlign.end,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: SpendWiseType.row.copyWith(
                        color: value == null
                            ? SpendWiseColors.dim
                            : SpendWiseColors.fg,
                      ),
                    )
                  : TextField(
                      controller: controller,
                      textAlign: TextAlign.end,
                      textCapitalization: TextCapitalization.sentences,
                      inputFormatters: [
                        if (currency != null) GroupedAmountFormatter(),
                      ],
                      keyboardType: currency == null
                          ? null
                          : const TextInputType.numberWithOptions(
                              decimal: true,
                            ),
                      style: SpendWiseType.row.copyWith(
                        color: SpendWiseColors.fg,
                      ),
                      decoration: InputDecoration(
                        filled: false,
                        isDense: true,
                        contentPadding: const EdgeInsets.symmetric(
                          vertical: 14,
                        ),
                        border: InputBorder.none,
                        enabledBorder: InputBorder.none,
                        focusedBorder: InputBorder.none,
                        hintText: hint,
                      ),
                    ),
            ),
          ],
        ),
      );
      return Column(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          if (controller == null)
            Semantics(
              button: true,
              label: '$label: ${value ?? 'not chosen'}',
              excludeSemantics: true,
              onTap: onTap,
              child: Pressable(onTap: onTap, child: line),
            )
          else
            Semantics(label: label, child: line),
          if (field.errorText case final error?)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(
                error,
                textAlign: TextAlign.end,
                style: SpendWiseType.meta.copyWith(
                  color: SpendWiseColors.spend,
                ),
              ),
            ),
        ],
      );
    },
  );
}
