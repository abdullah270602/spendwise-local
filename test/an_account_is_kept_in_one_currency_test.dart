import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:spendwise/app/currencies.dart';
import 'package:spendwise/app/spendwise_controller.dart';
import 'package:spendwise/app/theme.dart';
import 'package:spendwise/data/local_ledger.dart';
import 'package:spendwise/domain/domain.dart' show AccountType, TransactionKind;
import 'package:spendwise/features/accounts/account_sheets.dart';
import 'package:spendwise/features/settings/appearance_screen.dart';
import 'package:spendwise/features/settings/settings_screen.dart';
import 'package:spendwise/features/shell/spendwise_view_model.dart'
    hide TransactionKind;
import 'package:spendwise/widgets/currency_kit.dart';

import 'support/fonts.dart';

/// Where a currency is chosen away from the first run: for an account, and for
/// the app.
void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('dev.fluttercommunity.plus/package_info'),
          (_) async => {
            'appName': 'SpendWise',
            'packageName': 'app',
            'version': '1',
            'buildNumber': '1',
          },
        );
    await loadGlaze();
  });

  /// Rupees at home, a wallet whose alerts all came in dollars, and a second
  /// with one entry that has no dollar figure.
  SpendWiseController book() {
    final ledger = LocalLedger.openInMemoryForTests()
      ..setViewPreference('home_currency', 'PKR');
    addTearDown(ledger.close);
    for (final (name, currencies) in [
      ('Wallet', ['USD', 'USD', 'USD']),
      ('Card', ['USD', 'PKR']),
      ('Empty', <String>[]),
    ]) {
      final id = ledger.addAccount(
        name: name,
        type: AccountType.wallet,
        currency: 'PKR',
        accountSuffix: '4821',
      );
      for (final currency in currencies) {
        ledger.addManualTransaction(
          kind: TransactionKind.expense,
          amountMinor: 2000,
          currency: currency,
          occurredAt: DateTime(2026, 1, 2),
          accountId: id,
        );
      }
    }
    return SpendWiseController.forTests(ledger);
  }

  Future<BuildContext> open(
    WidgetTester tester,
    SpendWiseController model, {
    Widget? home,
    double text = 1,
    bool still = false,
  }) async {
    tester.view.physicalSize = const Size(360, 740);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = text;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    await tester.pumpWidget(
      MaterialApp(
        theme: SpendWiseTheme.dark,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(disableAnimations: still),
          child: child!,
        ),
        home: home ?? const Scaffold(),
      ),
    );
    return tester.element(find.byType(home?.runtimeType ?? Scaffold).first);
  }

  Future<void> tapOn(WidgetTester tester, Finder what) async {
    await tester.ensureVisible(what);
    await tester.pumpAndSettle();
    await tester.tap(what);
    await tester.pumpAndSettle();
  }

  Finder code(String code) => find.descendant(
    of: find.byType(CurrencyField),
    matching: find.text(code),
  );
  Finder field(String label) => find.widgetWithText(TextFormField, label);
  FilledButton action(WidgetTester tester) =>
      tester.widget(find.byType(FilledButton).last);

  AccountViewData account(SpendWiseController model, String name) =>
      model.accounts.singleWhere((it) => it.name == name);

  testWidgets('a new account is in the home currency unless another is chosen, '
      'and says what another means', (tester) async {
    final model = book();
    final at = await open(tester, model);
    addAccount(at, model);
    await tester.pumpAndSettle();
    const told =
        'It gets its own total. Dollars are never mixed into your rupees.';
    expect(find.text(told, findRichText: true), findsNothing);
    await tapOn(tester, code('USD'));
    expect(find.text(told, findRichText: true), findsOneWidget);
    await tester.enterText(field('Account name'), 'Savings abroad');
    await tester.enterText(field('Opening balance'), '1234567.89');
    await tester.enterText(field('Last digits'), '7782');
    await tapOn(tester, find.byType(FilledButton));
    final made = account(model, 'Savings abroad');
    expect((made.currency, made.balance.minorUnits), ('USD', 123456789));
    expect(made.balance.currency, 'USD');
  });

  testWidgets('and in the one being looked at, from there', (tester) async {
    final model = book();
    final at = await open(tester, model);
    addAccount(at, model, currency: 'SAR');
    await tester.pumpAndSettle();
    expect(
      tester.widget<CurrencyField>(find.byType(CurrencyField)).currency,
      'SAR',
    );
  });

  for (final (text, still) in [(1.0, false), (2.0, false), (2.0, true)]) {
    final how =
        '${text == 1 ? '' : ', at twice the text'}${still ? ', still' : ''}';

    testWidgets('one put in the wrong currency is put right, once its balance '
        'is given$how', (tester) async {
      final model = book();
      final at = await open(tester, model, text: text, still: still);
      editAccount(at, model, account(model, 'Wallet'));
      await tester.pumpAndSettle();
      expect(find.text('Balance now'), findsNothing);
      await tapOn(tester, code('USD'));
      expect(
        find.text(
          'All 3 entries here have a dollar amount, so they stay as they are.',
        ),
        findsOneWidget,
      );
      expect(find.text('Change to USD'), findsOneWidget);
      expect(action(tester).onPressed, isNull);
      final asked = tester.widget<EditableText>(
        find.descendant(
          of: field('Balance now'),
          matching: find.byType(EditableText),
        ),
      );
      expect(asked.focusNode.hasFocus, isTrue);
      await tester.enterText(field('Balance now'), '2400');
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tapOn(tester, find.byType(FilledButton));
      final now = account(model, 'Wallet');
      expect((now.currency, now.balance.minorUnits), ('USD', 240000));
    });

    testWidgets('one with an entry that has no such figure stays, and says '
        'why$how', (tester) async {
      final model = book();
      final at = await open(tester, model, text: text, still: still);
      editAccount(at, model, account(model, 'Card'));
      await tester.pumpAndSettle();
      const why =
          'This one stays in PKR. 1 of its entries has no dollar amount. '
          'For dollars, add a new account.';
      await tapOn(tester, code('USD'));
      expect(find.text(why, findRichText: true), findsOneWidget);
      expect(find.text('Balance now'), findsNothing);
      expect(find.text('Save changes'), findsOneWidget);
      expect(
        tester.widget<CurrencyField>(find.byType(CurrencyField)).currency,
        'PKR',
      );
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('with nothing entered there is nothing to say about entries, '
      'and changing one\'s mind leaves no trace', (tester) async {
    final model = book();
    final at = await open(tester, model);
    editAccount(at, model, account(model, 'Empty'));
    await tester.pumpAndSettle();
    // Faster than anything it starts can finish.
    for (final to in ['USD', 'SAR', 'PKR', 'USD', 'PKR']) {
      await tester.tap(code(to));
      await tester.pump(const Duration(milliseconds: 40));
    }
    await tester.pumpAndSettle();
    expect(find.text('Balance now'), findsNothing);
    expect(find.textContaining('entries here'), findsNothing);
    await tapOn(tester, find.byType(FilledButton));
    expect(account(model, 'Empty').currency, 'PKR');
  });

  testWidgets('Settings changes which one leads, and converts nothing', (
    tester,
  ) async {
    final model = book();
    final before = [for (final it in model.accounts) it.balance.minorUnits];
    await open(tester, model, home: SettingsScreen(viewModel: model));
    await tester.scrollUntilVisible(find.text('Home currency'), 100);
    expect(find.text('PKR, leads every total'), findsOneWidget);
    await tapOn(tester, find.text('Home currency'));
    await tapOn(tester, find.text('US dollar'));
    expect(find.text('Which currency leads?'), findsNothing);
    expect(find.text('USD, leads every total'), findsOneWidget);
    expect(model.homeCurrency, 'USD');
    expect([for (final it in model.accounts) it.balance.minorUnits], before);
  });

  testWidgets('Appearance asks about the others only when there are some', (
    tester,
  ) async {
    final model = book();
    await open(tester, model, home: AppearanceScreen(viewModel: model));
    expect(find.text('All currencies'), findsNothing);
    await model.uiAddDetailedAccount(
      const AccountCreationDraft(
        name: 'Abroad',
        type: 'Bank',
        currency: 'USD',
        openingBalance: MoneyViewData(100, currency: 'USD'),
      ),
    );
    await tester.pumpWidget(const SizedBox());
    await open(tester, model, home: AppearanceScreen(viewModel: model));
    expect(find.text('Off shows PKR alone'), findsOneWidget);
    await tapOn(tester, find.text('All currencies'));
    expect(model.homeShowsAllCurrencies, isFalse);
  });
}
