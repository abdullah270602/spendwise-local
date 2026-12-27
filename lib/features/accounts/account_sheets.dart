import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app/currencies.dart';
import '../../app/failure_text.dart';
import '../../app/money_words.dart';
import '../../app/motion.dart';
import '../../app/theme.dart';
import '../../core/currency.dart';
import '../../core/money.dart';
import '../../widgets/currency_kit.dart';
import '../../widgets/glaze_kit.dart';
import '../../widgets/shape_kit.dart';
import '../shell/spendwise_view_model.dart';
import '../transactions/entry_parts.dart' show Reveal;

const _accountTypes = ['Bank', 'Wallet', 'Cash', 'Credit card', 'Savings'];

String accountTypeLabel(String type) => switch (type.toLowerCase()) {
  String value when value.contains('saving') => 'Savings',
  String value when value.contains('wallet') => 'Wallet',
  String value when value.contains('cash') => 'Cash',
  String value when value.contains('card') => 'Credit card',
  _ => 'Bank',
};

/// Whether alerts for this account have nothing to be matched by.
///
/// Cash is exempt. It has no digits because notes have no account number, and
/// it is kept out of alert routing anyway, so warning its owner would be about
/// something that never happens and cannot be fixed.
bool lacksDigits(AccountViewData account) =>
    !account.isCash && account.suffix.trim().isEmpty;

/// A balance with its sign, which `formatMinor` leaves to the caller.
String formatBalance(int minor) =>
    minor < 0 ? formatMinor(minor, signed: true) : formatMinor(minor);

/// Opens in [currency], where one is being looked at, or in the home one.
Future<void> addAccount(
  BuildContext context,
  SpendWiseViewModel viewModel, {
  String? currency,
}) => _open(context, _AddSheet(viewModel: viewModel, currency: currency));

Future<void> editAccount(
  BuildContext context,
  SpendWiseViewModel viewModel,
  AccountViewData account,
) => _open(context, _EditSheet(viewModel: viewModel, account: account));

Future<void> adjustBalance(
  BuildContext context,
  SpendWiseViewModel viewModel,
  AccountViewData account,
) => _open(context, _AdjustSheet(viewModel: viewModel, account: account));

Future<void> chooseSources(
  BuildContext context,
  SpendWiseViewModel viewModel,
  AccountViewData account,
) => _open(context, _SourcesSheet(viewModel: viewModel, account: account));

Future<void> _open(BuildContext context, Widget sheet) =>
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      useSafeArea: true,
      builder: (_) => sheet,
    );

/// Asks, removes, and leaves an undo behind. True when the account has gone.
Future<bool> removeAccount(
  BuildContext context,
  SpendWiseViewModel viewModel,
  AccountViewData account,
) async {
  final messenger = ScaffoldMessenger.of(context);
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text('Remove ${account.name}?'),
      content: const Text(
        'It leaves your accounts and stops receiving alerts. Its entries '
        'stay in your ledger, and you can restore it.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          style: TextButton.styleFrom(foregroundColor: SpendWiseColors.fg),
          child: const Text('Cancel'),
        ),
        TextButton(
          onPressed: () => Navigator.pop(context, true),
          style: TextButton.styleFrom(foregroundColor: SpendWiseColors.spend),
          child: const Text('Remove account'),
        ),
      ],
    ),
  );
  if (confirmed != true) return false;
  try {
    await viewModel.uiArchiveAccount(account.id);
  } catch (error) {
    messenger.showSnackBar(
      SnackBar(content: Text(failureText('Could not remove account', error))),
    );
    return false;
  }
  messenger.showSnackBar(
    SnackBar(
      content: Text('${account.name} was removed. Its entries were kept.'),
      action: SnackBarAction(
        label: 'Undo',
        onPressed: () => restoreAccount(
          messenger,
          viewModel,
          DeletedAccountViewData(id: account.id, name: account.name),
        ),
      ),
    ),
  );
  return true;
}

Future<void> restoreAccount(
  ScaffoldMessengerState messenger,
  SpendWiseViewModel viewModel,
  DeletedAccountViewData account,
) async {
  String said;
  try {
    await viewModel.uiRestoreAccount(account.id);
    said = '${account.name} was restored.';
  } catch (error) {
    said = failureText('Could not restore account', error);
  }
  messenger.showSnackBar(SnackBar(content: Text(said)));
}

/// What the four sheets share: fields that scroll, one action that does not,
/// and a failure said where it happened rather than behind the sheet.
abstract class _SheetState<T extends StatefulWidget> extends State<T> {
  final _form = GlobalKey<FormState>();
  bool _busy = false;
  String? _failure;

  String get title;
  String get action;
  String get failure;
  List<Widget> fields(BuildContext context);
  Future<void> save();

  /// Whether what is on the sheet can be sent.
  bool get ready => true;

  /// Said once the sheet has closed, when the change is not visible itself.
  String? get done => null;

  Future<void> _submit() async {
    if (!_form.currentState!.validate()) return;
    final messenger = ScaffoldMessenger.of(context);
    setState(() {
      _busy = true;
      _failure = null;
    });
    try {
      await save();
      if (!mounted) return;
      Navigator.pop(context);
      if (done case final said?) {
        messenger.showSnackBar(SnackBar(content: Text(said)));
      }
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _failure = failureText(failure, error);
      });
    }
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.fromLTRB(
      SpendWiseTheme.gutter,
      0,
      SpendWiseTheme.gutter,
      // The keyboard when it is up, and the gesture bar always.
      MediaQuery.viewInsetsOf(context).bottom +
          MediaQuery.viewPaddingOf(context).bottom +
          16,
    ),
    child: Form(
      key: _form,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Flexible(
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: SpendWiseType.title),
                  const SizedBox(height: 20),
                  ...fields(context),
                  if (_failure case final said?)
                    Padding(
                      padding: const EdgeInsets.only(top: 16),
                      child: Semantics(
                        liveRegion: true,
                        child: Text(
                          said,
                          style: SpendWiseType.body.copyWith(
                            color: SpendWiseColors.spend,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 20),
          PrimaryAction(
            label: action,
            busy: _busy,
            onPressed: ready ? _submit : null,
          ),
        ],
      ),
    ),
  );
}

class _AddSheet extends StatefulWidget {
  const _AddSheet({required this.viewModel, this.currency});

  final SpendWiseViewModel viewModel;
  final String? currency;

  @override
  State<_AddSheet> createState() => _AddSheetState();
}

class _AddSheetState extends _SheetState<_AddSheet> {
  late String _currency = widget.currency ?? _home;
  String get _home => widget.viewModel.homeCurrency;

  final _name = TextEditingController();
  final _balance = TextEditingController();
  final _digits = TextEditingController();
  final _institution = TextEditingController();
  final _sender = TextEditingController();
  final _sources = <String>{};
  String _type = _accountTypes.first;
  bool _more = false;

  @override
  void dispose() {
    for (final field in [_name, _balance, _digits, _institution, _sender]) {
      field.dispose();
    }
    super.dispose();
  }

  @override
  String get title => 'Add account';
  @override
  String get action => 'Add account';
  @override
  String get failure => 'Could not add account';

  /// Left alone, a new account opens at nothing.
  String get _typed => _balance.text.trim().isEmpty ? '0' : _balance.text;

  @override
  Future<void> save() => widget.viewModel.uiAddDetailedAccount(
    AccountCreationDraft(
      name: _name.text.trim(),
      type: _type,
      openingBalance: MoneyViewData(
        Money.tryParseTyped(_typed, currency: _currency)!.minorUnits,
        currency: _currency,
      ),
      currency: _currency,
      institution: _institution.text.trim(),
      suffix: _digits.text.trim(),
      sourcePackages: _sources,
      smsSenderPattern: _sender.text.trim(),
    ),
  );

  @override
  List<Widget> fields(BuildContext context) => [
    _NameField(controller: _name, autofocus: true),
    const SizedBox(height: 18),
    _TypeChoice(
      type: _type,
      onChanged: (value) => setState(() => _type = value),
    ),
    CurrencyField(
      currency: _currency,
      onChanged: (value) => setState(() => _currency = value),
    ),
    _AmountField(
      controller: _balance,
      label: 'Opening balance',
      currency: _currency,
      emptyIsZero: true,
    ),
    _Told(
      _currency == _home
          ? null
          : 'It gets its own total. ${_capital(currencyWord(_currency))} are '
                'never mixed into your ${currencyWord(_home)}.',
    ),
    if (_type != 'Cash') ...[
      const SizedBox(height: 12),
      _DigitsField(controller: _digits),
    ],
    const SizedBox(height: 4),
    if (!_more)
      TextButton(
        onPressed: () => setState(() => _more = true),
        style: TextButton.styleFrom(
          foregroundColor: SpendWiseColors.dim,
          padding: EdgeInsets.zero,
          minimumSize: const Size(48, 48),
        ),
        child: Text(
          widget.viewModel.sources.any((source) => source.enabled)
              ? 'Add institution and notification sources'
              : 'Add institution',
        ),
      )
    else ...[
      const SizedBox(height: 8),
      _InstitutionField(controller: _institution),
      if (widget.viewModel.sources.any((source) => source.enabled)) ...[
        const SizedBox(height: 22),
        _SourceList(
          viewModel: widget.viewModel,
          chosen: _sources,
          onChanged: () => setState(() {}),
        ),
        if (_sources.any(
          (package) =>
              package.contains('messaging') || package.contains('messages'),
        )) ...[
          const SizedBox(height: 8),
          TextField(
            controller: _sender,
            decoration: InputDecoration(
              labelText: 'Bank SMS sender (optional)',
              hintText: 'HBL or MEEZAN',
              helperText: 'Only messages from this sender are used.',
              helperStyle: SpendWiseType.meta,
              helperMaxLines: 3,
            ),
          ),
        ],
      ],
    ],
  ];
}

class _EditSheet extends StatefulWidget {
  const _EditSheet({required this.viewModel, required this.account});

  final SpendWiseViewModel viewModel;
  final AccountViewData account;

  @override
  State<_EditSheet> createState() => _EditSheetState();
}

class _EditSheetState extends _SheetState<_EditSheet> {
  late final _name = TextEditingController(text: widget.account.name);
  late final _digits = TextEditingController(text: widget.account.suffix);
  late final _institution = TextEditingController(
    text: widget.account.institution,
  );
  late String _type = accountTypeLabel(widget.account.type);

  /// The currency it is to be said it was in all along, and the balance that
  /// has to be given again with it, because the old one was in neither.
  late String _currency = _kept;
  final _balance = TextEditingController();
  final _balanceFocus = FocusNode();

  /// Why it stays as it is, once another has been asked for in vain.
  String? _refused;

  String get _kept => widget.account.currency;
  bool get _changing => _currency != _kept;

  int? get _typed =>
      Money.tryParseTyped(_balance.text, currency: _currency)?.minorUnits;

  void _ask(String currency) {
    final refused = currency == _kept
        ? null
        : widget.viewModel.uiCurrencyChangeRefusal(widget.account.id, currency);
    setState(() {
      _refused = refused;
      _currency = refused == null ? currency : _kept;
    });
    if (_changing) {
      // There is nothing to focus until the field has been built.
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => _balanceFocus.requestFocus(),
      );
    }
  }

  /// What becomes of the entries already there. Nothing, when there are none.
  String? get _entriesStay {
    final id = widget.account.id;
    final entries = widget.viewModel.transactions
        .where((it) => it.accountId == id || it.toAccountId == id)
        .length;
    final amount = 'a ${currencyWord(_currency, one: true)} amount';
    return switch (entries) {
      0 => null,
      1 => 'The one entry here has $amount, so it stays as it is.',
      _ => 'All $entries entries here have $amount, so they stay as they are.',
    };
  }

  @override
  void initState() {
    super.initState();
    _balance.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _balance.dispose();
    _balanceFocus.dispose();
    _name.dispose();
    _digits.dispose();
    _institution.dispose();
    super.dispose();
  }

  @override
  String get title => 'Edit account';
  @override
  String get action => _changing ? 'Change to $_currency' : 'Save changes';
  @override
  bool get ready => !_changing || _typed != null;
  @override
  String get failure => 'Could not update account';

  @override
  Future<void> save() async {
    if (_changing) {
      await widget.viewModel.uiChangeAccountCurrency(
        widget.account.id,
        MoneyViewData(_typed!, currency: _currency),
      );
    }
    await widget.viewModel.uiUpdateDetailedAccount(
      widget.account.id,
      AccountUpdateDraft(
        name: _name.text.trim(),
        type: _type,
        institution: _institution.text.trim(),
        suffix: _digits.text.trim(),
        sourcePackages: _attached(widget.account),
      ),
    );
  }

  @override
  List<Widget> fields(BuildContext context) => [
    _NameField(controller: _name),
    const SizedBox(height: 18),
    _TypeChoice(
      type: _type,
      onChanged: (value) => setState(() => _type = value),
    ),
    CurrencyField(currency: _currency, onChanged: _ask),
    _Told(_refused, lead: 'This one stays in $_kept.'),
    Reveal(
      child: _changing
          ? Padding(
              // A field's label rides over its edge, which the opening clips.
              padding: const EdgeInsets.only(bottom: 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _AmountField(
                    controller: _balance,
                    focusNode: _balanceFocus,
                    label: 'Balance now',
                    currency: _currency,
                  ),
                  if (_entriesStay case final said?) ...[
                    const SizedBox(height: 10),
                    Text(said, style: SpendWiseType.body),
                  ],
                ],
              ),
            )
          : null,
    ),
    // Hidden for cash, but whatever was saved there is not thrown away.
    if (_type != 'Cash') ...[
      _DigitsField(controller: _digits),
      const SizedBox(height: 12),
    ],
    _InstitutionField(controller: _institution),
  ];
}

class _AdjustSheet extends StatefulWidget {
  const _AdjustSheet({required this.viewModel, required this.account});

  final SpendWiseViewModel viewModel;
  final AccountViewData account;

  @override
  State<_AdjustSheet> createState() => _AdjustSheetState();
}

class _AdjustSheetState extends _SheetState<_AdjustSheet> {
  late final _balance = TextEditingController(
    text: _editableAmount(widget.account.balance.minorUnits),
  );

  String get _currency => widget.account.currency;
  int? get _typed =>
      Money.tryParseTyped(_balance.text, currency: _currency)?.minorUnits;

  @override
  void initState() {
    super.initState();
    // The old figure is there to be replaced, not edited digit by digit.
    _balance
      ..selection = TextSelection(
        baseOffset: 0,
        extentOffset: _balance.text.length,
      )
      ..addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _balance.dispose();
    super.dispose();
  }

  @override
  String get title => 'Adjust balance';
  @override
  String get action => 'Update balance';
  @override
  String get failure => 'Could not update balance';
  @override
  String get done => 'Account balance updated.';

  @override
  Future<void> save() => widget.viewModel.uiSetAccountCurrentBalance(
    widget.account.id,
    MoneyViewData(_typed!, currency: _currency),
  );

  @override
  List<Widget> fields(BuildContext context) {
    final change =
        (_typed ?? widget.account.balance.minorUnits) -
        widget.account.balance.minorUnits;
    return [
      _AmountField(
        controller: _balance,
        label: 'Current balance',
        currency: _currency,
        autofocus: true,
      ),
      const SizedBox(height: 14),
      Text(
        change == 0
            ? 'Enter what your bank shows. The difference is written to your '
                  'ledger as a balance adjustment.'
            : 'Your ledger gets a balance adjustment of '
                  '${widget.viewModel.wordsFor(MoneyViewData(change, currency: _currency), signed: true)}.',
        style: SpendWiseType.body,
      ),
    ];
  }
}

class _SourcesSheet extends StatefulWidget {
  const _SourcesSheet({required this.viewModel, required this.account});

  final SpendWiseViewModel viewModel;
  final AccountViewData account;

  @override
  State<_SourcesSheet> createState() => _SourcesSheetState();
}

class _SourcesSheetState extends _SheetState<_SourcesSheet> {
  late final Set<String> _chosen = _attached(widget.account);

  @override
  String get title => 'Notification sources';
  @override
  String get action => 'Save sources';
  @override
  String get failure => 'Could not update account';

  @override
  Future<void> save() => widget.viewModel.uiUpdateDetailedAccount(
    widget.account.id,
    AccountUpdateDraft(
      name: widget.account.name,
      type: accountTypeLabel(widget.account.type),
      institution: widget.account.institution,
      suffix: widget.account.suffix,
      sourcePackages: _chosen,
    ),
  );

  @override
  List<Widget> fields(BuildContext context) => [
    _SourceList(
      viewModel: widget.viewModel,
      chosen: _chosen,
      onChanged: () => setState(() {}),
    ),
  ];
}

Set<String> _attached(AccountViewData account) => {
  for (final source in account.sources)
    if (source.packageName.isNotEmpty) source.packageName,
};

class _NameField extends StatelessWidget {
  const _NameField({required this.controller, this.autofocus = false});

  final TextEditingController controller;
  final bool autofocus;

  @override
  Widget build(BuildContext context) => TextFormField(
    controller: controller,
    autofocus: autofocus,
    textInputAction: TextInputAction.next,
    textCapitalization: TextCapitalization.sentences,
    decoration: const InputDecoration(labelText: 'Account name'),
    validator: (value) {
      final name = value?.trim() ?? '';
      if (name.isEmpty) return 'Enter an account name';
      return name.length > 80 ? 'Use 80 characters or fewer' : null;
    },
  );
}

class _DigitsField extends StatelessWidget {
  const _DigitsField({required this.controller});

  final TextEditingController controller;

  @override
  Widget build(BuildContext context) => TextFormField(
    controller: controller,
    keyboardType: TextInputType.number,
    decoration: InputDecoration(
      labelText: 'Last digits',
      hintText: '4821',
      helperText: 'How a bank alert finds this account',
      helperStyle: SpendWiseType.meta,
      helperMaxLines: 3,
    ),
    validator: (value) {
      final digits = value?.trim() ?? '';
      return digits.isEmpty || RegExp(r'^\d{2,8}$').hasMatch(digits)
          ? null
          : 'Use 2–8 digits';
    },
  );
}

class _InstitutionField extends StatelessWidget {
  const _InstitutionField({required this.controller});

  final TextEditingController controller;

  @override
  Widget build(BuildContext context) => TextField(
    controller: controller,
    textCapitalization: TextCapitalization.words,
    decoration: const InputDecoration(labelText: 'Institution (optional)'),
  );
}

String _capital(String word) => word[0].toUpperCase() + word.substring(1);

/// A sentence under a field, opening and closing with what it is about. With a
/// [lead] it is an answer to what was just tapped, and is read out as one.
class _Told extends StatelessWidget {
  const _Told(this.said, {this.lead});

  final String? said;
  final String? lead;

  @override
  Widget build(BuildContext context) => Reveal(
    child: said == null
        ? null
        : Padding(
            padding: EdgeInsets.only(
              top: lead == null ? 10 : 0,
              bottom: lead == null ? 6 : 14,
            ),
            child: Semantics(
              liveRegion: lead != null,
              child: Text.rich(
                TextSpan(
                  children: [
                    if (lead case final words?)
                      TextSpan(
                        text: '$words ',
                        style: TextStyle(
                          color: SpendWiseColors.warning,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    TextSpan(text: said),
                  ],
                ),
                style: lead == null
                    ? SpendWiseType.body
                    : SpendWiseType.body.copyWith(color: SpendWiseColors.fg),
              ),
            ),
          ),
  );
}

class _AmountField extends StatelessWidget {
  const _AmountField({
    this.focusNode,
    required this.controller,
    required this.label,
    required this.currency,
    this.autofocus = false,
    this.emptyIsZero = false,
  });

  final TextEditingController controller;
  final FocusNode? focusNode;
  final String label;
  final String currency;
  final bool autofocus;
  final bool emptyIsZero;

  @override
  Widget build(BuildContext context) => TextFormField(
    controller: controller,
    focusNode: focusNode,
    autofocus: autofocus,
    style: SpendWiseType.amount.copyWith(color: SpendWiseColors.fg),
    keyboardType: const TextInputType.numberWithOptions(
      decimal: true,
      signed: true,
    ),
    inputFormatters: const [_ThousandsSeparatedAmountFormatter()],
    decoration: InputDecoration(
      labelText: label,
      prefixText: '$currency  ',
      prefixStyle: SpendWiseType.lead.copyWith(color: SpendWiseColors.dim),
      hintText: emptyIsZero ? '0' : null,
    ),
    validator: (value) {
      if (emptyIsZero && (value ?? '').trim().isEmpty) return null;
      if (Money.tryParseTyped(value ?? '', currency: currency) != null) {
        return null;
      }
      // Not always two decimals: a yen takes none and a dinar takes three.
      final digits = minorDigitsFor(currency);
      return digits == 0
          ? 'Enter a whole number of $currency'
          : 'Enter a valid amount with up to $digits decimals';
    },
  );
}

/// All five kinds at once, because five words are quicker than a menu.
class _TypeChoice extends StatelessWidget {
  const _TypeChoice({required this.type, required this.onChanged});

  final String type;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      const Eyebrow('Type'),
      const SizedBox(height: 4),
      Wrap(
        spacing: 8,
        children: [
          for (final value in _accountTypes)
            ChoiceChip(
              label: Text(value),
              selected: value == type,
              showCheckmark: false,
              backgroundColor: SpendWiseColors.fg.withValues(alpha: .06),
              labelPadding: const EdgeInsets.symmetric(horizontal: 6),
              labelStyle: SpendWiseType.eyebrow.copyWith(
                color: value == type ? SpendWiseColors.bg : SpendWiseColors.fg,
              ),
              onSelected: (_) => onChanged(value),
            ),
        ],
      ),
      AnimatedSize(
        duration: Motion.of(context, Motion.base),
        curve: Motion.curve,
        alignment: Alignment.topLeft,
        child: type == 'Savings'
            ? Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  'Savings stay visible here, but are excluded from Available '
                  'to spend.',
                  style: SpendWiseType.meta,
                ),
              )
            : const SizedBox(width: double.infinity),
      ),
    ],
  );
}

/// The apps being read, and which of them speak for this account.
///
/// A shared app carries several banks, so attaching one never means "file
/// everything from here into this account"; the alert's own text decides.
class _SourceList extends StatelessWidget {
  const _SourceList({
    required this.viewModel,
    required this.chosen,
    required this.onChanged,
  });

  final SpendWiseViewModel viewModel;
  final Set<String> chosen;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) {
    final enabled = viewModel.sources.where((source) => source.enabled);
    if (enabled.isEmpty) {
      return Text(
        'No apps are being read yet. Choose them in Settings.',
        style: SpendWiseType.body,
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Apps whose alerts belong here.', style: SpendWiseType.body),
        const SizedBox(height: 8),
        for (final source in enabled)
          _SourceRow(
            label: source.label,
            detail: viewModel.uiIsSharedSource(source.packageName)
                ? 'Carries several banks. Each alert is filed by what it says, '
                      'never all into this account.'
                : null,
            chosen: chosen.contains(source.packageName),
            onTap: () {
              if (!chosen.remove(source.packageName)) {
                chosen.add(source.packageName);
              }
              onChanged();
            },
          ),
      ],
    );
  }
}

class _SourceRow extends StatelessWidget {
  const _SourceRow({
    required this.label,
    required this.detail,
    required this.chosen,
    required this.onTap,
  });

  final String label;
  final String? detail;
  final bool chosen;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: Pressable(
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 52),
        child: Row(
          children: [
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(label, style: SpendWiseType.row),
                    if (detail case final said?)
                      Text(said, style: SpendWiseType.meta),
                  ],
                ),
              ),
            ),
            Checkbox(value: chosen, onChanged: (_) => onTap()),
          ],
        ),
      ),
    ),
  );
}

String _editableAmount(int minorUnits) {
  final sign = minorUnits < 0 ? '-' : '';
  final cents = (minorUnits.abs() % 100).toString().padLeft(2, '0');
  return '$sign${formatMinor(minorUnits.abs() ~/ 100 * 100)}.$cents';
}

final class _ThousandsSeparatedAmountFormatter extends TextInputFormatter {
  const _ThousandsSeparatedAmountFormatter();

  static final _validAmount = RegExp(r'^-?\d*(?:\.\d{0,2})?$');
  static final _thousands = RegExp(r'\B(?=(\d{3})+(?!\d))');

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final raw = newValue.text.replaceAll(',', '');
    if (!_validAmount.hasMatch(raw)) return oldValue;

    final rawCursor = newValue.selection.isValid
        ? newValue.text
              .substring(0, newValue.selection.extentOffset)
              .replaceAll(',', '')
              .length
        : raw.length;
    final negative = raw.startsWith('-');
    final unsigned = negative ? raw.substring(1) : raw;
    final dot = unsigned.indexOf('.');
    final whole = dot == -1 ? unsigned : unsigned.substring(0, dot);
    final decimal = dot == -1 ? '' : unsigned.substring(dot);
    final groupedWhole = whole.replaceAllMapped(_thousands, (match) => ',');
    final formatted = '${negative ? '-' : ''}$groupedWhole$decimal';

    var formattedCursor = 0;
    var consumedRawCharacters = 0;
    while (formattedCursor < formatted.length &&
        consumedRawCharacters < rawCursor) {
      if (formatted[formattedCursor] != ',') consumedRawCharacters++;
      formattedCursor++;
    }
    return TextEditingValue(
      text: formatted,
      selection: TextSelection.collapsed(offset: formattedCursor),
    );
  }
}
