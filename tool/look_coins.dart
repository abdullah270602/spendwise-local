// Coins, closer than tool/shots.dart draws it: the entrance and the exchange
// frame by frame, the accounts that are awkward to draw, and the banks' icons.
//
//   flutter test --no-pub tool/look_coins.dart --plain-name coins
// ignore_for_file: invalid_use_of_visible_for_testing_member
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:spendwise/app/palette.dart';
import 'package:spendwise/app/spendwise_controller.dart';
import 'package:spendwise/app/theme.dart';
import 'package:spendwise/data/local_ledger.dart';
import 'package:spendwise/domain/domain.dart' show AccountType;
import 'package:spendwise/domain/domain.dart' as domain;
import 'package:spendwise/features/looks/coins/accounts_coins.dart';
import 'package:spendwise/features/looks/coins/coin_kit.dart';
import 'package:spendwise/features/shell/spendwise_shell.dart';
import 'package:spendwise/features/shell/spendwise_view_model.dart';

import 'shots.dart' as shots;
import 'shots.dart' show Shot, shot;

Future<void> ready(WidgetTester tester) => tester.runAsync(() async {
  await CoinShaders.load();
  while (CoinShaders.ready.value == null && !CoinShaders.failed.value) {
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
});

/// Invented bank icons, handed over the way the phone would.
Future<void> icons(WidgetTester tester, SpendWiseController model) async {
  const banks = [
    ('Meezan', Color(0xFF6B1E5B), Color(0xFFE9C46A)),
    ('SadaPay', Color(0xFFFF7A66), Color(0xFFFFFFFF)),
    ('NayaPay', Color(0xFFF4F4F6), Color(0xFFF2542D)),
    ('UBL', Color(0xFF0A67B2), Color(0xFFFFFFFF)),
    ('JazzCash', Color(0xFF1B1B1B), Color(0xFFFFC20E)),
    ('Easypaisa', Color(0xFFFFFFFF), Color(0xFF13A24A)),
  ];
  await tester.runAsync(() async {
    final made = <Map<String, Object?>>[];
    for (final (i, (name, back, ink)) in banks.indexed) {
      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder);
      final fill = Paint()..color = back;
      // Pixel phones hand icons over already cut to a circle; older apps are
      // square.
      i.isEven
          ? canvas.drawOval(const Rect.fromLTWH(0, 0, 192, 192), fill)
          : canvas.drawRect(const Rect.fromLTWH(0, 0, 192, 192), fill);
      TextPainter(
          textDirection: TextDirection.ltr,
          textAlign: TextAlign.center,
          text: TextSpan(
            text: name[0],
            style: TextStyle(
              fontFamily: 'GlazeSansWide',
              fontWeight: FontWeight.w600,
              fontSize: 118,
              height: 1,
              color: ink,
            ),
          ),
        )
        ..layout(minWidth: 192)
        ..paint(canvas, const Offset(0, 36));
      final image = await recorder.endRecording().toImage(192, 192);
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      made.add({
        'packageName': 'app.$name',
        'label': name,
        'configured': true,
        'iconPng': Uint8List.sublistView(png!),
      });
    }
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('com.spendwise.app/notifications'),
      (call) async => switch (call.method) {
        'listNotificationSources' => made,
        'peekQueuedEvents' => <Object?>[],
        'setNotificationSourceEnabled' => <String>[],
        'getNotificationIngestionHealth' => <String, Object?>{},
        _ => false,
      },
    );
    await model.setSourceEnabled('app.UBL', true);
    if (model.sources.length != banks.length) throw StateError('no icons');
  });
}

void seedAccounts(LocalLedger ledger, int count) {
  const names = [
    ('Meezan Current', 21450000),
    ('SadaPay', 1860000),
    ('Pocket money', 214000),
    ('Everyday account with a long name', 9800000),
    ('UBL Credit card', -4120000),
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

void month(LocalLedger ledger, List<int> received, int spent) {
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
  for (final (i, minor) in received.indexed) {
    add(
      math.max(1, now.day * i ~/ received.length),
      minor,
      domain.TransactionKind.income,
    );
  }
  for (var i = 1; i <= 6; i++) {
    add(
      math.max(1, now.day * i ~/ 6),
      spent ~/ 6,
      domain.TransactionKind.expense,
    );
  }
}

SpendWiseViewModel model(WidgetTester tester) =>
    tester.widget<SpendWiseShell>(find.byType(SpendWiseShell)).viewModel;

/// Frame by frame, as a phone would draw it.
Future<void> roll(
  WidgetTester tester,
  Shot shot,
  String name,
  List<int> at,
) async {
  var now = 0;
  for (final ms in at) {
    while (now < ms) {
      now += 16;
      await tester.pump(const Duration(milliseconds: 16));
    }
    await shot.save('-$name${ms.toString().padLeft(4, '0')}');
  }
}

void main() {
  // For its fonts; what it draws is left out by name.
  shots.main();

  shot('coins home', (tester, shot) async {
    await ready(tester);
    model(tester).uiSetViewPreference('look_home', 'coins');
    await tester.pump();
    await roll(tester, shot, 'in', [
      160,
      400,
      700,
      1000,
      1200,
      1350,
      1500,
      1700,
    ]);
    await tester.pumpAndSettle();
    await shot.save();
    final finger = await tester.startGesture(const Offset(330, 420));
    await tester.pump(const Duration(milliseconds: 16));
    for (var i = 0; i < 27; i++) {
      await finger.moveBy(const Offset(-11, 0));
      await tester.pump(const Duration(milliseconds: 16));
      if (i > 14 && i % 3 == 0) await shot.save('-drag$i');
    }
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
    await shot.save('-held');
    await finger.up();
    await roll(tester, shot, 'free', [100, 220, 340, 460]);
    await tester.pumpAndSettle();
  });

  for (final (name, style, seed)
      in <(String, String, void Function(LocalLedger))>[
        ('divided', 'divided', (l) => l.seedDemoData()),
        ('siblings', 'siblings', (l) => l.seedDemoData()),
        ('mostly', 'off', (l) => month(l, [5000000, 900000], 4900000)),
        ('short', 'off', (l) => month(l, [5000000], 6900000)),
        ('nothing', 'off', (l) => month(l, [], 2300000)),
        ('millions', 'off', (l) => month(l, [512345600], 230000000)),
      ]) {
    shot('coins case $name', (tester, shot) async {
      await ready(tester);
      model(tester)
        ..uiSetViewPreference('look_home', 'coins')
        ..uiSetViewPreference('home_savings', style);
      await tester.pumpAndSettle();
      await shot.save();
    }, fresh: seed);
  }

  for (final palette in SpendWisePalette.all) {
    shot('coins palette ${palette.id}', (tester, shot) async {
      addTearDown(() => SpendWiseColors.apply(SpendWisePalette.sage));
      await ready(tester);
      SpendWiseColors.apply(palette);
      model(tester).uiSetViewPreference('look_home', 'coins');
      await tester.pumpAndSettle();
      await shot.save();
    });
  }

  for (final count in [0, 1, 2, 6, 12]) {
    shot('coins accounts $count', (tester, shot) async {
      await ready(tester);
      final ledger = LocalLedger.openInMemoryForTests()..completeOnboarding();
      addTearDown(ledger.close);
      count == 0 ? ledger.seedDemoData() : seedAccounts(ledger, count);
      final view = SpendWiseController.forTests(ledger);
      await icons(tester, view);
      await tester.pumpWidget(
        RepaintBoundary(
          key: const ValueKey('shot'),
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: SpendWiseColors.ground.isLight
                ? SpendWiseTheme.light
                : SpendWiseTheme.dark,
            home: Scaffold(body: AccountsCoins(viewModel: view)),
          ),
        ),
      );
      await tester.runAsync(() async {
        for (final app in view.sources) {
          await precacheImage(
            MemoryImage(app.iconPng!),
            tester.element(find.byType(AccountsCoins)),
          );
        }
      });
      await roll(tester, shot, 'in', [200, 400, 600]);
      await tester.pumpAndSettle();
      await shot.save();
      if (count != 6) return;
      final finger = await tester.startGesture(
        tester.getCenter(find.text('Meezan Current')) - const Offset(0, 40),
      );
      await roll(tester, shot, 'press', [240]);
      await finger.moveBy(const Offset(0, 40));
      await finger.up();
      await tester.pumpAndSettle();
    }, size: Size(393, count == 12 ? 1300 : 852));
  }
}
