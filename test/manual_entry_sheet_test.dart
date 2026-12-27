import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:spendwise/app/theme.dart';
import 'package:spendwise/features/shell/spendwise_view_model.dart';
import 'package:spendwise/features/transactions/manual_transaction_sheet.dart';

import 'light_mode_fixture.dart';

/// Recording something by hand: the amount first, everything else a line.
void main() {
  group('the amount as it is typed', () {
    TextEditingValue at(String text, [int? caret]) => TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: caret ?? text.length),
    );
    TextEditingValue edit(TextEditingValue from, TextEditingValue to) =>
        GroupedAmountFormatter().formatEditUpdate(from, to);

    test('groups thousands', () {
      expect(edit(at('125,00'), at('125,000')).text, '125,000');
      expect(edit(at('999'), at('9999')).text, '9,999');
      expect(edit(at('1,234'), at('1,23')).text, '123', reason: 'deleting');
      expect(edit(at(''), at('1234567.5')).text, '1,234,567.5');
    });

    test('a comma somebody typed is a decimal point', () {
      expect(edit(at('1,234'), at('1,234,')).text, '1,234.');
      expect(edit(at(''), at('1,50')).text, '1.50', reason: 'pasted');
      expect(edit(at(''), at('1,500')).text, '1,500', reason: 'pasted');
    });

    test('the caret stays by the digit it was by', () {
      final value = edit(at('1,234', 1), at('19,234', 2));
      expect(value.text, '19,234');
      expect(value.selection.end, 2);
      final longer = edit(at('123,456', 3), at('1239,456', 4));
      expect(longer.text, '1,239,456');
      expect(longer.selection.end, 5);
    });

    test('anything else is left for the form to refuse', () {
      expect(edit(at('1.5'), at('1.5.')).text, '1.5.');
      expect(edit(at('1'), at('1a')).text, '1a');
    });
  });

  Future<_Model> open(
    WidgetTester tester, {
    double textScale = 1,
    double keyboard = 0,
    _Model? model,
  }) async {
    tester.view.physicalSize = const Size(360 * 3, 800 * 3);
    tester.view.devicePixelRatio = 3;
    tester.view.viewInsets = FakeViewPadding(bottom: keyboard * 3);
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    model ??= _Model();
    addTearDown(model.ledger.close);
    await tester.pumpWidget(
      MaterialApp(
        theme: SpendWiseTheme.dark,
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showModalBottomSheet<void>(
                context: context,
                isScrollControlled: true,
                showDragHandle: true,
                useSafeArea: true,
                builder: (_) => ManualTransactionSheet(viewModel: model!),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    return model;
  }

  testWidgets('says what is missing beside what is missing it', (tester) async {
    final model = await open(tester);
    await tester.tap(find.text('Transfer'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add transfer'));
    await tester.pumpAndSettle();

    expect(find.textContaining('Enter a positive amount'), findsOneWidget);
    expect(find.text('Choose a different destination account'), findsOneWidget);
    expect(find.text('Give it a name'), findsOneWidget);
    expect(model.saved, isNull);
  });

  testWidgets('saves exactly what was typed', (tester) async {
    final model = await open(tester);
    expect(find.text('Note'), findsNothing, reason: 'folded until asked for');

    await tester.enterText(find.byType(TextField).first, '12500.75');
    await tester.pump();
    expect(find.text('12,500.75'), findsOneWidget);
    await tester.tap(find.text('Transfer'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('To'));
    await tester.pumpAndSettle();
    expect(find.text('Daily Current'), findsOneWidget, reason: 'only as From');
    await tester.tap(find.text('Emergency Fund'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'Rainy day');
    await tester.tap(find.text('Add transfer'));
    await tester.pumpAndSettle();

    final saved = model.saved!;
    expect(saved.amount.minorUnits, 1250075);
    expect(saved.kind, TransactionKind.transfer);
    expect(saved.accountId, 'bank');
    expect(saved.toAccountId, 'fund');
    expect(saved.title, 'Rainy day');
    expect(find.byType(ManualTransactionSheet), findsNothing);
  });

  testWidgets('an entry is in the currency of the account it is on', (
    tester,
  ) async {
    final model = await open(tester, model: _Dollars());
    await tester.enterText(find.byType(TextField).first, '20');
    await tester.enterText(find.byType(TextField).last, 'A SHOP');
    await tester.tap(find.text('Add expense'));
    await tester.pumpAndSettle();
    expect(model.saved!.amount.currency, 'USD');
    expect(model.saved!.amount.minorUnits, 2000);
  });

  testWidgets('a category does not follow into a kind it cannot be', (
    tester,
  ) async {
    await open(tester);
    await tester.tap(find.text('Category'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Groceries'));
    await tester.pumpAndSettle();
    expect(find.text('Groceries'), findsOneWidget);

    await tester.tap(find.text('Income'));
    await tester.pumpAndSettle();
    expect(find.text('Groceries'), findsNothing);
    expect(find.text('Other'), findsOneWidget);
  });

  testWidgets('fits at twice the text size with the keyboard up', (
    tester,
  ) async {
    await open(tester, textScale: 2, keyboard: 300);
    await tester.enterText(find.byType(TextField).first, '123456789.50');
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(
      tester.getRect(find.text('Add expense')).bottom,
      lessThanOrEqualTo(500),
      reason: 'the way to finish stays above the keyboard',
    );

    final more = find.textContaining('Add a note');
    await tester.ensureVisible(more);
    await tester.pumpAndSettle();
    await tester.tap(more);
    await tester.pumpAndSettle();
    expect(find.text('This is money lent, borrowed or held'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}

class _Model extends LightModeFixture {
  ManualTransactionDraft? saved;

  @override
  Future<void> saveManualTransaction(ManualTransactionDraft draft) async =>
      saved = draft;
}

class _Dollars extends _Model {
  @override
  List<AccountViewData> get accounts => const [
    AccountViewData(
      id: 'wallet',
      name: 'Travel wallet',
      type: 'Wallet',
      currency: 'USD',
      balance: MoneyViewData(50000, currency: 'USD'),
    ),
  ];
}
