// Flow, closer than tool/shots.dart draws it: the pour frame by frame, the
// months and the accounts that are awkward to draw, and every palette.
//
//   flutter test --no-pub tool/look_flow.dart --plain-name "ribbon pour"
// ignore_for_file: invalid_use_of_visible_for_testing_member
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:spendwise/data/local_ledger.dart';
import 'package:spendwise/domain/domain.dart' as domain;
import 'package:spendwise/domain/domain.dart' show AccountType;
import 'package:spendwise/app/palette.dart';
import 'package:spendwise/app/spendwise_controller.dart';
import 'package:spendwise/app/theme.dart';
import 'package:spendwise/features/looks/flow/accounts_flow.dart';
import 'package:spendwise/features/looks/flow/flow_ribbon.dart';
import 'package:spendwise/features/shell/spendwise_shell.dart';
import 'package:spendwise/features/shell/spendwise_view_model.dart';

import 'shots.dart' as shots;
import 'shots.dart' show shot;

Future<void> ready(WidgetTester tester) => tester.runAsync(() async {
  FlowShader.load();
  while (FlowShader.ready.value == null) {
    if (FlowShader.failed.value) throw StateError('The shader did not load');
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
});

Future<void> flow(WidgetTester tester, {String? savings}) async {
  await ready(tester);
  final model = tester
      .widget<SpendWiseShell>(find.byType(SpendWiseShell))
      .viewModel;
  if (savings != null) model.uiSetViewPreference('home_savings', savings);
  model.uiSetViewPreference('look_home', 'flow');
  await tester.pump();
}

/// A month with these amounts, spread over the days so far.
void month(LocalLedger ledger, int received, Map<String, int> spent) {
  final account = ledger.addAccount(
    name: 'Meezan Current',
    type: AccountType.bank,
    accountSuffix: '4100',
    openingBalanceMinor: 20000000,
  );
  final now = DateTime.now();
  void add(int day, int minor, domain.TransactionKind kind, String category) =>
      ledger.addManualTransaction(
        kind: kind,
        amountMinor: minor,
        occurredAt: DateTime(now.year, now.month, day, 0, 1),
        accountId: account,
        description: 'Entry',
        categoryId: category,
      );
  if (received > 0) add(1, received, domain.TransactionKind.income, 'income');
  for (final (i, MapEntry(:key, :value)) in spent.entries.indexed) {
    add(
      math.max(1, now.day * (i + 1) ~/ (spent.length + 1)),
      value,
      domain.TransactionKind.expense,
      key,
    );
  }
}

/// Puts the banks' apps on the phone, with invented icons.
Future<void> icons(WidgetTester tester, SpendWiseController model) =>
    tester.runAsync(() async {
      final apps = await [
        for (final (name, back, front) in const [
          ('Meezan', Color(0xFF5B2A86), Color(0xFFF2C230)),
          ('SadaPay', Color(0xFFFF7B66), Color(0xFFFFFFFF)),
          ('NayaPay', Color(0xFFF26B21), Color(0xFF1B1B3A)),
          ('UBL', Color(0xFF0072BC), Color(0xFFFFFFFF)),
          ('JazzCash', Color(0xFFB01116), Color(0xFFFFC20E)),
          ('Easypaisa', Color(0xFFFFFFFF), Color(0xFF14A44D)),
        ])
          () async {
            final recorder = ui.PictureRecorder();
            Canvas(recorder)
              ..drawColor(back, BlendMode.src)
              ..drawCircle(const Offset(48, 48), 22, Paint()..color = front);
            final image = await recorder.endRecording().toImage(96, 96);
            final png = await image.toByteData(format: ui.ImageByteFormat.png);
            return {
              'packageName': 'test.$name',
              'label': name,
              'configured': true,
              'iconPng': png!.buffer.asUint8List(),
            };
          }(),
      ].wait;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('com.spendwise.app/notifications'),
        (call) async => switch (call.method) {
          'listNotificationSources' => apps,
          'isNotificationAccessGranted' => true,
          _ => null,
        },
      );
      model.didChangeAppLifecycleState(AppLifecycleState.resumed);
      while (model.sources.isEmpty) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
    });

void seedAccounts(LocalLedger ledger, List<(String, int, bool)> accounts) {
  for (final (i, (name, minor, saved)) in accounts.indexed) {
    ledger.addAccount(
      name: name,
      type: saved ? AccountType.savings : AccountType.bank,
      accountSuffix: '${4100 + i}',
      openingBalanceMinor: minor,
    );
  }
}

const twelve = [
  ('Meezan Current', 21450000, false),
  ('Everyday account with a long name', 9800000, false),
  ('UBL', 6400000, false),
  ('Credit card', -4120000, false),
  ('SadaPay', 1860000, false),
  ('Easypaisa', 415000, false),
  ('JazzCash', 32000, false),
  ('NayaPay', 0, false),
  ('NayaPay', 0, false),
  ('Emergency Fund', 30000000, true),
  ('Hajj', 8050000, true),
  ('Car', 1200000, true),
];

void main() {
  // For its fonts; what it draws is left out by name.
  shots.main();

  shot('ribbon pour', (tester, shot) async {
    await flow(tester);
    for (var i = 1; i <= 120; i++) {
      await tester.pump(const Duration(milliseconds: 20));
      if (i % 12 == 0) await shot.save('-${i * 20}');
    }
    await tester.pumpAndSettle();
    await shot.save();
    final finger = await tester.startGesture(const Offset(340, 380));
    await tester.pump(const Duration(milliseconds: 16));
    for (var i = 0; i < 30; i++) {
      await finger.moveBy(const Offset(-10, 0));
      await tester.pump(const Duration(milliseconds: 16));
      if (i % 5 == 4) await shot.save('-drag$i');
    }
    await finger.up();
    for (var i = 1; i <= 12; i++) {
      await tester.pump(const Duration(milliseconds: 20));
      if (i % 4 == 0) await shot.save('-free$i');
    }
    await tester.pumpAndSettle();
    await tester.tap(find.text('Groceries'), warnIfMissed: false);
    await tester.pumpAndSettle();
    await shot.save('-focus');
  });

  for (final (name, received, spent) in [
    ('short', 5000000, {'bills': 3400000, 'food': 1900000, 'travel': 900000}),
    (
      'deep',
      2000000,
      {
        'bills': 3400000,
        'groceries': 2100000,
        'food': 1900000,
        'travel': 900000,
        'shopping': 400000,
        'transport': 250000,
      },
    ),
    ('none in', 0, {'bills': 1400000, 'food': 620000, 'groceries': 300000}),
    ('none out', 9000000, <String, int>{}),
    ('one', 9000000, {'groceries': 5000}),
  ]) {
    shot('ribbon $name', (tester, shot) async {
      await flow(tester);
      await tester.pumpAndSettle();
      await shot.save();
    }, fresh: (ledger) => month(ledger, received, spent));
  }

  for (final style in ['off', 'siblings', 'divided']) {
    shot('ribbon savings $style', (tester, shot) async {
      await flow(tester, savings: style);
      await tester.pumpAndSettle();
      await shot.save();
    });
  }

  shot(
    'ribbon large',
    (tester, shot) async {
      await flow(tester);
      await tester.pumpAndSettle();
      await shot.save();
    },
    textScale: 2,
    size: const Size(360, 1000),
  );

  void tiles(
    String name, {
    List<(String, int, bool)>? of,
    double textScale = 1,
    Size size = const Size(393, 852),
    SpendWisePalette? palette,
    bool frames = false,
  }) {
    late SpendWiseController model;
    shot(
      'tiles $name',
      (tester, shot) async {
        if (palette != null) {
          addTearDown(() => SpendWiseColors.apply(SpendWisePalette.sage));
          SpendWiseColors.apply(palette);
        }
        await icons(tester, model);
        final light = SpendWiseColors.ground.isLight;
        Widget app(Widget body) => RepaintBoundary(
          key: const ValueKey('shot'),
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: light ? SpendWiseTheme.light : SpendWiseTheme.dark,
            home: Scaffold(body: body),
          ),
        );
        await tester.pumpWidget(app(const SizedBox()));
        await tester.runAsync(() async {
          for (final source in model.sources) {
            await precacheImage(
              MemoryImage(source.iconPng!),
              tester.element(find.byType(Scaffold)),
            );
          }
        });
        await tester.pumpWidget(app(AccountsFlow(viewModel: model)));
        if (frames) {
          for (var i = 1; i <= 10; i++) {
            await tester.pump(const Duration(milliseconds: 80));
            await shot.save('-t${i * 80}');
          }
        }
        await tester.pumpAndSettle();
        await shot.save();
        if (frames) {
          final finger = await tester.startGesture(
            tester.getCenter(find.text('Emergency Fund')),
          );
          await tester.pump(const Duration(milliseconds: 200));
          await tester.pump(const Duration(milliseconds: 200));
          await shot.save('-down');
          await finger.up();
          for (var i = 1; i <= 3; i++) {
            await tester.pump(const Duration(milliseconds: 60));
            await shot.save('-open${i * 60}');
          }
          await tester.pumpAndSettle();
        }
      },
      fresh: of == null ? null : (ledger) => seedAccounts(ledger, of),
      textScale: textScale,
      size: size,
      home: (it) {
        model = it;
        return const Scaffold();
      },
    );
  }

  tiles('demo', frames: true);
  tiles('1', of: [twelve[0]]);
  tiles('2', of: [twelve[0], twelve[4]]);
  tiles('12', of: twelve, size: const Size(393, 1100));
  tiles('saved only', of: twelve.sublist(9));
  tiles('large', of: twelve, textScale: 2, size: const Size(360, 1900));
  for (final palette in SpendWisePalette.all) {
    tiles('palette ${palette.id}', palette: palette);
  }
}
