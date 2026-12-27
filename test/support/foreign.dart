import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:spendwise/app/spendwise_controller.dart';
import 'package:spendwise/app/theme.dart';
import 'package:spendwise/data/local_ledger.dart';
import 'package:spendwise/domain/domain.dart';
import 'package:spendwise/features/shell/spendwise_view_model.dart'
    show TransactionViewData;

/// The app's own letters. Without them every one is as wide as it is tall, and
/// nothing said about what fits means anything.
Future<void> loadLetters() async {
  for (final (family, files) in [
    ('GlazeSans', ['GlazeSans-400', 'GlazeSans-500', 'GlazeSans-600']),
    ('GlazeSansWide', ['GlazeSansWide-500', 'GlazeSansWide-600']),
  ]) {
    final loader = FontLoader(family);
    for (final file in files) {
      final bytes = File('assets/fonts/$file.ttf').readAsBytes();
      loader.addFont(bytes.then(ByteData.sublistView));
    }
    await loader.load();
  }
}

/// A rupee bank with 98,500 in it, and a wallet in dollars with 2,400 when
/// [wallet] is asked for.
({LocalLedger ledger, String bank, String? wallet}) purse({
  bool wallet = false,
}) {
  final ledger = LocalLedger.openInMemoryForTests()
    ..setViewPreference('home_currency', 'PKR');
  final bank = ledger.addAccount(
    name: 'Everyday Bank',
    type: AccountType.bank,
    openingBalanceMinor: 9850000,
  );
  final dollars = wallet
      ? ledger.addAccount(
          name: 'Sample Wallet',
          type: AccountType.wallet,
          currency: 'USD',
          openingBalanceMinor: 240000,
        )
      : null;
  return (ledger: ledger, bank: bank, wallet: dollars);
}

/// Somebody putting the balance right by hand, now.
void correct(LocalLedger ledger, String account, int minor) =>
    ledger.setAccountCurrentBalance(
      id: account,
      currentBalanceMinor: ledger.snapshot().accountBalanceMinor(account),
      targetBalanceMinor: minor,
    );

/// An entry written by hand, dollars unless it says otherwise.
String charge(
  LocalLedger ledger,
  String account,
  int minor, {
  String currency = 'USD',
  String name = 'Sample Cloud',
  TransactionKind kind = TransactionKind.expense,
  String? to,
  DateTime? at,
}) => ledger.addManualTransaction(
  kind: to == null ? kind : TransactionKind.transfer,
  amountMinor: minor,
  currency: currency,
  occurredAt: at ?? DateTime.now().subtract(const Duration(minutes: 5)),
  accountId: to == null ? account : null,
  fromAccountId: to == null ? null : account,
  toAccountId: to,
  categoryId: to == null
      ? kind == TransactionKind.income
            ? 'income'
            : 'subscriptions'
      : 'transfer',
  description: to == null ? name : null,
);

/// [screen] on a phone 360 wide.
Future<SpendWiseController> pumpScreen(
  WidgetTester tester,
  LocalLedger ledger,
  Widget Function(SpendWiseController model) screen, {
  double text = 1,
  bool still = false,
  double height = 800,
}) async {
  tester.view.physicalSize = Size(360, height);
  tester.view.devicePixelRatio = 1;
  tester.platformDispatcher.textScaleFactorTestValue = text;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearAllTestValues);
  final model = SpendWiseController.forTests(ledger);
  addTearDown(model.dispose);
  await tester.pumpWidget(
    MaterialApp(
      theme: SpendWiseTheme.dark,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(disableAnimations: still),
        child: child!,
      ),
      home: Scaffold(body: screen(model)),
    ),
  );
  await tester.pumpAndSettle();
  return model;
}

TransactionViewData entryOf(SpendWiseController model, String id) =>
    model.transactions.firstWhere((item) => item.id == id);

extension TapsOn on WidgetTester {
  /// Brings [what] into view and touches it.
  Future<void> touch(Finder what) async {
    await ensureVisible(what);
    await pumpAndSettle();
    await tap(what);
    await pumpAndSettle();
  }
}
