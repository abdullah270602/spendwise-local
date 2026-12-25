// Pool, closer than tool/shots.dart draws it: the pour frame by frame, and
// the accounts that are awkward to draw.
//
//   flutter test --no-pub tool/look_pool.dart --plain-name basin
// ignore_for_file: invalid_use_of_visible_for_testing_member
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:spendwise/app/palette.dart';
import 'package:spendwise/app/theme.dart';
import 'package:spendwise/data/local_ledger.dart';
import 'package:spendwise/domain/domain.dart' show AccountType;
import 'package:spendwise/domain/domain.dart' as domain;
import 'package:spendwise/features/looks/pool/accounts_pool.dart';
import 'package:spendwise/features/looks/pool/pool_basin.dart';
import 'package:spendwise/features/shell/spendwise_shell.dart';
import 'package:spendwise/features/shell/spendwise_view_model.dart';

import 'shots.dart' as shots;
import 'shots.dart' show shot;

Future<void> ready(WidgetTester tester) => tester.runAsync(() async {
  PoolShader.load();
  while (PoolShader.ready.value == null) {
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
});

void seedAccounts(LocalLedger ledger, int count) {
  const names = [
    ('Meezan Current', 21450000),
    ('SadaPay', 1860000),
    ('Cash', 214000),
    ('Everyday account with a long name', 9800000),
    ('Credit card', -4120000),
    ('NayaPay', 0),
    ('UBL', 6400000),
    ('JazzCash', 32000),
    ('Easypaisa', 415000),
    ('Emergency Fund', 30000000),
    ('Hajj', 8050000),
    ('Car', 1200000),
  ];
  for (final (i, (name, minor)) in names.take(count).indexed) {
    ledger.addAccount(
      name: name,
      type: i >= 9 ? AccountType.savings : AccountType.bank,
      accountSuffix: '${4100 + i}',
      openingBalanceMinor: minor,
    );
  }
}

void main() {
  // For its fonts; what it draws is left out by name.
  shots.main();

  // Run alone, this one is drawn before the shader has loaded.
  shot('basin plain', (tester, shot) async {
    final model = tester
        .widget<SpendWiseShell>(find.byType(SpendWiseShell))
        .viewModel;
    model.uiSetViewPreference('look_home', 'pool');
    await tester.pump();
    await shot.save();
  });

  shot('basin pour', (tester, shot) async {
    await ready(tester);
    final model = tester
        .widget<SpendWiseShell>(find.byType(SpendWiseShell))
        .viewModel;
    model.uiSetViewPreference('look_home', 'pool');
    await tester.pump();
    for (var i = 1; i <= 100; i++) {
      await tester.pump(const Duration(milliseconds: 20));
      if (i % 10 == 0) await shot.save('-${i * 20}');
    }
    await tester.pumpAndSettle();
    final finger = await tester.startGesture(const Offset(300, 380));
    await tester.pump(const Duration(milliseconds: 16));
    for (var i = 0; i < 24; i++) {
      await finger.moveBy(
        const Offset(-10, 0),
        timeStamp: Duration(milliseconds: 16 * i),
      );
      await tester.pump(const Duration(milliseconds: 16));
      if (i % 6 == 5) await shot.save('-drag$i');
    }
    await finger.up();
    for (var i = 1; i <= 12; i++) {
      await tester.pump(const Duration(milliseconds: 20));
      if (i % 4 == 0) await shot.save('-free$i');
    }
    await tester.pumpAndSettle();
  });

  for (final count in [1, 2, 12]) {
    shot(
      'basin accounts $count',
      (tester, shot) async {
        await ready(tester);
        await tester.pumpAndSettle();
        await shot.save();
      },
      size: Size(393, count == 12 ? 1500 : 700),
      fresh: (ledger) => seedAccounts(ledger, count),
      home: (model) => Scaffold(body: AccountsPool(viewModel: model)),
    );
  }

  for (final palette in SpendWisePalette.all) {
    shot(
      'basin palette ${palette.id}',
      (tester, shot) async {
        addTearDown(() => SpendWiseColors.apply(SpendWisePalette.sage));
        await ready(tester);
        await tester.pumpAndSettle();
        await shot.save();
      },
      size: const Size(393, 760),
      home: (model) {
        SpendWiseColors.apply(palette);
        return Scaffold(body: AccountsPool(viewModel: model));
      },
    );
  }

  for (final (style, seed) in [
    ('divided', (LocalLedger l) => l.seedDemoData()),
    ('short', (LocalLedger l) => _month(l, 5000000, 6900000)),
    ('nothing in', (LocalLedger l) => _month(l, 0, 2300000)),
  ]) {
    shot('basin $style', (tester, shot) async {
      await ready(tester);
      final model = tester
          .widget<SpendWiseShell>(find.byType(SpendWiseShell))
          .viewModel;
      model.uiSetViewPreference('look_home', 'pool');
      if (style == 'divided') {
        model.uiSetViewPreference('home_savings', style);
      }
      await tester.pumpAndSettle();
      await shot.save();
    }, fresh: seed);
  }
}

void _month(LocalLedger ledger, int received, int spent) {
  final account = ledger.addAccount(
    name: 'Meezan Current',
    type: AccountType.bank,
    accountSuffix: '4100',
    openingBalanceMinor: 20000000,
  );
  final now = DateTime.now();
  void add(int day, int minor, domain.TransactionKind kind) =>
      ledger.addManualTransaction(
        kind: kind,
        amountMinor: minor,
        occurredAt: DateTime(now.year, now.month, day, 0, 1),
        accountId: account,
        description: 'Entry',
        categoryId: kind == domain.TransactionKind.income
            ? 'income'
            : 'groceries',
      );
  if (received > 0) add(1, received, domain.TransactionKind.income);
  for (var i = 0; i < 4; i++) {
    add(
      math.max(1, now.day * (i + 1) ~/ 4),
      spent ~/ 4,
      domain.TransactionKind.expense,
    );
  }
}
