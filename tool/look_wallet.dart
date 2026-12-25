// Wallet, closer than tool/shots.dart draws it.
//
//   flutter test --no-pub tool/look_wallet.dart --plain-name leather
// ignore_for_file: invalid_use_of_visible_for_testing_member
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:spendwise/app/palette.dart';
import 'package:spendwise/app/spendwise_controller.dart';
import 'package:spendwise/app/theme.dart';
import 'package:spendwise/data/local_ledger.dart';
import 'package:spendwise/domain/domain.dart' show AccountType;
import 'package:spendwise/domain/domain.dart' as domain;
import 'package:spendwise/features/looks/wallet/accounts_wallet.dart';
import 'package:spendwise/features/looks/wallet/wallet_kit.dart';
import 'package:spendwise/features/shell/spendwise_shell.dart';
import 'package:spendwise/features/shell/spendwise_view_model.dart';

import 'shots.dart' as shots;
import 'shots.dart' show shot;

/// The controller with invented banks' icons on its phone.
class Phone implements SpendWiseViewModel {
  Phone(this.model, this.sources);

  final SpendWiseController model;
  @override
  final List<SourceViewData> sources;

  @override
  dynamic noSuchMethod(Invocation call) => switch (call.memberName) {
    #accounts => model.accounts,
    #uiDebts => model.uiDebts,
    #uiLastDeletedAccount => model.uiLastDeletedAccount,
    #transactions => model.transactions,
    #uiViewPreference => model.uiViewPreference(
      call.positionalArguments.first as String,
    ),
    #uiIsSharedSource => false,
    _ => throw UnimplementedError('${call.memberName}'),
  };
}

Future<Uint8List> _icon(Color ground, Color mark) async {
  final recorder = ui.PictureRecorder();
  Canvas(recorder)
    ..drawRect(const Rect.fromLTWH(0, 0, 96, 96), Paint()..color = ground)
    ..drawCircle(const Offset(48, 48), 24, Paint()..color = mark);
  final image = await recorder.endRecording().toImage(96, 96);
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  return data!.buffer.asUint8List();
}

Future<List<SourceViewData>> icons() async => [
  for (final (label, ground, mark) in const [
    ('Meezan', Color(0xFF6A1B7A), Color(0xFFFFFFFF)),
    ('UBL', Color(0xFF0066B3), Color(0xFFFFFFFF)),
    ('SadaPay', Color(0xFFFF6F61), Color(0xFFFFFFFF)),
    ('NayaPay', Color(0xFFFFFFFF), Color(0xFFF26722)),
    ('Easypaisa', Color(0xFFFFFFFF), Color(0xFF1FA84A)),
    ('JazzCash', Color(0xFFFFD200), Color(0xFFD9232E)),
    ('Goldbank', Color(0xFFFFD200), Color(0xFF111111)),
  ])
    SourceViewData(
      packageName: label,
      label: label,
      enabled: true,
      iconPng: await _icon(ground, mark),
    ),
];

void seedAccounts(LocalLedger ledger, int count) {
  const names = [
    ('Meezan Current', 21450000),
    ('SadaPay', 1860000),
    ('Hajj', 8050000),
    ('UBL', 6400000),
    ('JazzCash', 32000),
    ('Everyday account with a long name', 9800000),
    ('NayaPay', 0),
    ('Credit card', -4120000),
    ('Easypaisa', 415000),
    ('Goldbank', 214000),
    ('UBL', 2030000),
    ('Meezan Savings', 30000000),
  ];
  for (final (i, (name, minor)) in names.take(count).indexed) {
    ledger.addAccount(
      name: name,
      type: name == 'Hajj' || i == 11 ? AccountType.savings : AccountType.bank,
      accountSuffix: '${4100 + i}',
      openingBalanceMinor: minor,
    );
  }
}

void main() {
  // For its fonts; what it draws is left out by name.
  shots.main();

  for (final (count, text) in [(1, 1.0), (6, 1.0), (12, 1.0), (6, 2.0)]) {
    shot(
      'leather accounts $count ${text == 1 ? '' : 'large'}',
      (tester, shot) async {
        late List<SourceViewData> sources;
        await tester.runAsync(() async {
          LeatherShader.load();
          sources = await icons();
        });
        final shell = tester.widget<SpendWiseShell>(
          find.byType(SpendWiseShell),
        );
        final phone = Phone(shell.viewModel as SpendWiseController, sources);
        final theme = tester
            .widget<MaterialApp>(find.byType(MaterialApp))
            .theme;
        await tester.pumpWidget(
          RepaintBoundary(
            key: const ValueKey('shot'),
            child: MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: theme,
              home: Scaffold(body: AccountsWallet(viewModel: phone)),
            ),
          ),
        );
        for (var i = 1; i <= 24; i++) {
          await tester.pump(const Duration(milliseconds: 16));
          if (i == 4) await shot.save('-in$i');
          if (i % 8 == 0) await shot.save('-in$i');
        }
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 60)),
        );
        await tester.pumpAndSettle();
        await shot.save();
        if (count != 6 || text != 1) return;
        final press = await tester.startGesture(const Offset(150, 360));
        await tester.pump(const Duration(milliseconds: 200));
        await tester.pump(const Duration(milliseconds: 200));
        await shot.save('-press');
        await press.cancel();
        await tester.pumpAndSettle();
        await tester.tap(find.text('Take cards out').first);
        for (var i = 1; i <= 48; i++) {
          await tester.pump(const Duration(milliseconds: 16));
          if (i % 6 == 0) await shot.save('-out$i');
        }
        await tester.pumpAndSettle();
        await shot.save('-outall');
        await tester.drag(
          find.byType(SingleChildScrollView),
          const Offset(0, -2000),
        );
        await tester.pumpAndSettle();
        await shot.save('-outend');
        await tester.ensureVisible(find.text('Put cards back'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Put cards back'));
        await tester.pumpAndSettle();
        await shot.save('-back');
        await tester.drag(
          find.byType(SingleChildScrollView),
          const Offset(0, -2000),
        );
        await tester.pumpAndSettle();
        await shot.save('-end');
      },
      textScale: text,
      size: Size(text == 1 ? 393 : 360, count == 12 ? 1180 : 852),
      fresh: (ledger) => seedAccounts(ledger, count),
    );
  }

  shot('leather month', (tester, shot) async {
    final model = tester
        .widget<SpendWiseShell>(find.byType(SpendWiseShell))
        .viewModel;
    await tester.runAsync(() async => LeatherShader.load());
    model.uiSetViewPreference('look_home', 'wallet');
    await tester.pump();
    for (var i = 1; i <= 100; i++) {
      await tester.pump(const Duration(milliseconds: 16));
      if (i % 8 == 0) await shot.save('-${i.toString().padLeft(3, '0')}');
    }
    await tester.pumpAndSettle();
    final finger = await tester.startGesture(const Offset(250, 380));
    await tester.pump(const Duration(milliseconds: 16));
    for (var i = 0; i < 42; i++) {
      await finger.moveBy(const Offset(-5, 0));
      await tester.pump(const Duration(milliseconds: 16));
      if (i % 6 == 5) await shot.save('-drag${i.toString().padLeft(2, '0')}');
    }
    await finger.up();
    for (var i = 1; i <= 24; i++) {
      await tester.pump(const Duration(milliseconds: 16));
      if (i % 6 == 0) await shot.save('-free${i.toString().padLeft(2, '0')}');
    }
    await tester.pumpAndSettle();
  });

  for (final palette in SpendWisePalette.all) {
    for (final screen in ['home', 'accounts']) {
      shot('leather palette ${palette.id} $screen', (tester, shot) async {
        addTearDown(() => SpendWiseColors.apply(SpendWisePalette.sage));
        await tester.runAsync(() async => LeatherShader.load());
        SpendWiseColors.apply(palette);
        final model = tester
            .widget<SpendWiseShell>(find.byType(SpendWiseShell))
            .viewModel;
        model.uiSetViewPreference('look_$screen', 'wallet');
        await tester.pump();
        if (screen == 'accounts') {
          await shots.tap(tester, find.text('Accounts'));
        }
        await tester.pumpAndSettle();
        await shot.save();
      });
    }
  }

  for (final (style, seed) in [
    ('divided', (LocalLedger l) => l.seedDemoData()),
    ('siblings', (LocalLedger l) => l.seedDemoData()),
    ('short', (LocalLedger l) => _month(l, 5000000, 6900000)),
    ('nothing in', (LocalLedger l) => _month(l, 0, 2300000)),
    ('nearly out', (LocalLedger l) => _month(l, 5000000, 4840000)),
    ('untouched', (LocalLedger l) => _month(l, 5000000, 0)),
  ]) {
    shot('leather $style', (tester, shot) async {
      await tester.runAsync(() async => LeatherShader.load());
      final model = tester
          .widget<SpendWiseShell>(find.byType(SpendWiseShell))
          .viewModel;
      model.uiSetViewPreference('look_home', 'wallet');
      if (style == 'divided' || style == 'siblings') {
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
  if (spent == 0) return;
  for (var i = 0; i < 4; i++) {
    add(
      math.max(1, now.day * (i + 1) ~/ 4),
      spent ~/ 4,
      domain.TransactionKind.expense,
    );
  }
}
