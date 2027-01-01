// Draws screens to build/shots/*.png, in both grounds, with the real fonts and
// the demo ledger. A way to look at the app without a phone:
//
//   flutter test tool/shots.dart
//   flutter test tool/shots.dart --plain-name home
//
// SHOTS=<folder> puts them somewhere else.
//   SHOTS=C:/elsewhere flutter test tool/shots.dart --plain-name wallet
// ignore_for_file: invalid_use_of_visible_for_testing_member
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:spendwise/widgets/glaze_kit.dart';
import 'package:spendwise/features/insights/spending_analytics.dart';
import 'package:spendwise/features/insights/mixing_desk.dart';
import 'package:spendwise/app/palette.dart';
import 'package:spendwise/app/category_tones.dart';
import 'package:spendwise/app/ground.dart';
import 'package:spendwise/app/spendwise_controller.dart';
import 'package:spendwise/app/theme.dart';
import 'package:spendwise/data/local_ledger.dart';
import 'package:spendwise/domain/domain.dart' as domain;
import 'package:spendwise/domain/domain.dart' show AccountType;
import 'package:spendwise/features/accounts/account_screen.dart';
import 'package:spendwise/features/accounts/wallet/card_pocket.dart';
import 'package:spendwise/features/accounts/wallet/leather.dart';
import 'package:spendwise/features/accounts/wallet/wallet_kit.dart';
import 'package:spendwise/features/dashboard/coins/coin_kit.dart';
import 'package:spendwise/features/help/help_screen.dart';
import 'package:spendwise/features/insights/category_entries_screen.dart';
import 'package:spendwise/features/debts/debt_sheets.dart' as debt_sheets;
import 'package:spendwise/features/insights/day_columns.dart';
import 'package:spendwise/features/onboarding/onboarding_screen.dart';
import 'package:spendwise/features/reports/report_screen.dart';
import 'package:spendwise/features/review/review_inbox_screen.dart';
import 'package:spendwise/features/security/lock_screen.dart';
import 'package:spendwise/features/security/pin_setup_screen.dart';
import 'package:spendwise/features/settings/app_lock_screen.dart';
import 'package:spendwise/features/settings/appearance_screen.dart';
import 'package:spendwise/features/settings/backup_screen.dart';
import 'package:spendwise/features/settings/brightness_screen.dart';
import 'package:spendwise/features/settings/erase_screen.dart';
import 'package:spendwise/features/settings/export_screen.dart';
import 'package:spendwise/features/settings/home_categories_screen.dart';
import 'package:spendwise/features/settings/home_period_screen.dart';
import 'package:spendwise/features/settings/home_savings_screen.dart';
import 'package:spendwise/features/settings/palette_screen.dart';
import 'package:spendwise/features/settings/parser_health_screen.dart';
import 'package:spendwise/features/settings/settings_screen.dart';
import 'package:spendwise/features/settings/source_selection_screen.dart';
import 'package:spendwise/features/settings/wallet_colour_screen.dart';
import 'package:spendwise/features/shell/spendwise_shell.dart';
import 'package:spendwise/features/shell/spendwise_view_model.dart';
import 'package:spendwise/features/subscriptions/subscriptions_screen.dart';
import 'package:spendwise/features/tour/spotlight.dart';
import 'package:spendwise/features/transactions/entry_row.dart';
import 'package:spendwise/features/transactions/ledger_screen.dart';
import 'package:spendwise/features/transactions/transaction_details_screen.dart';
import 'package:spendwise/security/app_lock.dart';
import 'package:spendwise/security/pin_codec.dart';
import 'package:spendwise/platform/incoming_bridge.dart';
import 'package:spendwise/platform/reminder_bridge.dart';

import '../test/light_mode_fixture.dart';
import '../test/support/backup.dart';

typedef Steps = Future<void> Function(WidgetTester tester, Shot shot);

class Shot {
  Shot(this.tester, this.name);
  final WidgetTester tester;
  final String name;

  Future<void> save([String suffix = '']) => tester.runAsync(() async {
    final view = tester.renderObject<RenderRepaintBoundary>(
      find.byKey(const ValueKey('shot')),
    );
    final image = await view.toImage(pixelRatio: tester.view.devicePixelRatio);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    File('${Platform.environment['SHOTS'] ?? 'build/shots'}/$name$suffix.png')
      ..createSync(recursive: true)
      ..writeAsBytesSync(bytes!.buffer.asUint8List());
  });
}

Future<void> loadFonts() async {
  Future<void> load(String family, List<String> files) async {
    final loader = FontLoader(family);
    for (final file in files) {
      loader.addFont(
        File(file).readAsBytes().then((b) => ByteData.sublistView(b)),
      );
    }
    await loader.load();
  }

  await load('GlazeSans', [
    for (final w in [400, 500, 600, 700]) 'assets/fonts/GlazeSans-$w.ttf',
  ]);
  await load('GlazeSansWide', [
    for (final w in [500, 600]) 'assets/fonts/GlazeSansWide-$w.ttf',
  ]);
  final root = File(Platform.resolvedExecutable).parent.path;
  for (final up in ['', '/..', '/../..', '/../../..', '/../../../..']) {
    final icons = File('$root$up/material_fonts/MaterialIcons-Regular.otf');
    if (icons.existsSync()) await load('MaterialIcons', [icons.path]);
  }
}

void shot(
  String name,
  Steps steps, {
  double textScale = 1,
  double width = 393,
  Size? size,
  void Function(LocalLedger ledger)? seed,
  void Function(LocalLedger ledger)? fresh,
  Widget Function(SpendWiseController)? home,
  bool banks = false,
  double ratio = 2,
  bool settle = true,
}) {
  for (final ground in Ground.all) {
    testWidgets('$name ${ground.id}', (tester) async {
      tester.view.physicalSize = (size ?? Size(width, 852)) * ratio;
      tester.view.devicePixelRatio = ratio;
      final padding = FakeViewPadding(top: 35 * ratio, bottom: 20 * ratio);
      tester.view.viewPadding = padding;
      tester.view.padding = padding;
      tester.platformDispatcher.textScaleFactorTestValue = textScale;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearAllTestValues);
      final ledger = LocalLedger.openInMemoryForTests()..completeOnboarding();
      addTearDown(ledger.close);
      fresh == null ? ledger.seedDemoData() : fresh(ledger);
      seed?.call(ledger);
      final model = SpendWiseController.forTests(ledger)
        ..setViewPreference('tour_seen', 'true');
      if (banks) await _installBanks(tester, model);
      await tester.runAsync(() async => LeatherShader.load());
      await tester.pumpWidget(
        RepaintBoundary(
          key: const ValueKey('shot'),
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: ground.isLight ? SpendWiseTheme.light : SpendWiseTheme.dark,
            home: home?.call(model) ?? SpendWiseShell(viewModel: model),
          ),
        ),
      );
      if (settle) await tester.pumpAndSettle();
      await steps(
        tester,
        Shot(tester, '$name-${ground.isLight ? 'light' : 'dark'}'),
      );
    });
  }
}

/// Puts invented banks' icons on the phone, the way Android hands them over.
Future<void> _installBanks(
  WidgetTester tester,
  SpendWiseController model,
) async {
  final rows = await tester.runAsync(
    () async => [
      for (final (label, ground, mark) in const [
        ('Meezan', Color(0xFF6A1B7A), Color(0xFFFFFFFF)),
        ('UBL', Color(0xFF0066B3), Color(0xFFFFFFFF)),
        ('SadaPay', Color(0xFFFF6F61), Color(0xFFFFFFFF)),
        ('NayaPay', Color(0xFFFFFFFF), Color(0xFFF26722)),
        ('Easypaisa', Color(0xFFFFFFFF), Color(0xFF1FA84A)),
        ('JazzCash', Color(0xFFFFD200), Color(0xFFD9232E)),
      ])
        {
          'packageName': label,
          'label': label,
          'iconPng': await _icon(ground, mark),
        },
    ],
  );
  const channel = MethodChannel('com.spendwise.app/notifications');
  final messenger = tester.binding.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(
    channel,
    (call) async => switch (call.method) {
      'listNotificationSources' => rows,
      'isNotificationAccessGranted' => true,
      _ => null,
    },
  );
  addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
  model.didChangeAppLifecycleState(AppLifecycleState.resumed);
  await tester.pump();
}

Future<Uint8List> _icon(Color ground, Color mark) async {
  final recorder = ui.PictureRecorder();
  Canvas(recorder)
    ..drawRect(const Rect.fromLTWH(0, 0, 96, 96), Paint()..color = ground)
    ..drawCircle(const Offset(48, 48), 22, Paint()..color = mark)
    ..drawCircle(const Offset(57, 48), 15, Paint()..color = ground);
  final image = await recorder.endRecording().toImage(96, 96);
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  return data!.buffer.asUint8List();
}

/// Lets icons decode and their colours be read.
Future<void> _decoded(WidgetTester tester) async {
  for (var i = 0; i < 3; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 40)),
    );
    await tester.pumpAndSettle();
  }
}

/// An account whose alerts state its balance, with one payment [missed].
void _alerts(LocalLedger ledger, {required bool missed}) {
  ledger.addAccount(
    name: 'Northbank Current',
    type: AccountType.bank,
    accountSuffix: '4821',
    openingBalanceMinor: 18780000,
  );
  final now = DateTime.now();
  for (final (i, (days, spent, left, at)) in [
    (4, 2800, 185000, 'HILL GROCERS'),
    (2, 12000, 171550, 'BOOK CORNER'),
    (0, 350, 171200, 'VALLEY MART'),
  ].indexed) {
    ledger.ingestNotification({
      'packageName': 'com.example.bank',
      'notificationKey': 'n$i',
      'snapshotHash': 'n$i',
      'title': 'Northbank',
      'text':
          'PKR $spent.00 debited from A/C ****4821 at $at. '
          'Avl Bal PKR ${missed || i == 0 ? left : left + 1450}.00',
      'postedAt': now
          .subtract(Duration(days: days, minutes: 7))
          .millisecondsSinceEpoch,
    });
  }
}

/// The first [count] of a dozen accounts chosen to be awkward.
void _purse(LocalLedger ledger, int count) {
  const names = [
    ('Meezan Current', 17250000, AccountType.bank),
    ('Cash', 991000, AccountType.cash),
    ('UBL Current', 6388000, AccountType.bank),
    ('SadaPay', 2220000, AccountType.wallet),
    ('NayaPay', 1760000, AccountType.wallet),
    ('Easypaisa', 495000, AccountType.wallet),
    ('JazzCash', 311000, AccountType.wallet),
    ('Northbank', 1234567800, AccountType.bank),
    ('Everyday account with a long name', 0, AccountType.bank),
    ('Credit card', -4120000, AccountType.card),
    ('UBL Current', 203000, AccountType.bank),
    ('Harbour', 88000, AccountType.bank),
  ];
  for (final (i, (name, minor, type)) in names.take(count).indexed) {
    if (type == AccountType.cash) {
      final cash = ledger.snapshot().accounts.firstWhere(
        (account) => account.type == type,
      );
      ledger.setAccountCurrentBalance(
        id: cash.id,
        currentBalanceMinor: 0,
        targetBalanceMinor: minor,
      );
      continue;
    }
    ledger.addAccount(
      name: name,
      type: type,
      accountSuffix: '${4100 + i * 37}',
      openingBalanceMinor: minor,
    );
  }
  if (count < 4) return;
  for (final (name, minor) in const [
    ('Meezan Savings', 24710000),
    ('Hajj Fund', 8090000),
  ]) {
    ledger.addAccount(
      name: name,
      type: AccountType.savings,
      accountSuffix: '55$minor'.substring(0, 4),
      openingBalanceMinor: minor,
    );
  }
}

/// The fronts of the wallets on Accounts, which open and close them.
final _leather = find.byWidgetPredicate(
  (widget) => widget is CustomPaint && widget.painter is WalletFront,
);

Future<void> tap(WidgetTester tester, Finder finder) async {
  await tester.tap(finder.first);
  await tester.pumpAndSettle();
}

Future<void> _tapText(WidgetTester tester, String text) async {
  await tester.ensureVisible(find.text(text).first);
  await tester.pumpAndSettle();
  await tap(tester, find.text(text));
}

/// A month of so much in and so much out, spread over the days so far.
void _month(LocalLedger ledger, List<int> received, int spent) {
  final account = ledger.addAccount(
    name: 'Northbank',
    type: AccountType.bank,
    accountSuffix: '4100',
    openingBalanceMinor: 20000000,
  );
  final now = DateTime.now();
  void add(int day, int minor, domain.TransactionKind kind, String category) =>
      ledger.addManualTransaction(
        kind: kind,
        amountMinor: minor,
        occurredAt: DateTime(now.year, now.month, day < 1 ? 1 : day, 0, 1),
        accountId: account,
        description: 'Entry',
        categoryId: category,
      );
  for (final (i, minor) in received.indexed) {
    add(
      now.day * i ~/ received.length,
      minor,
      domain.TransactionKind.income,
      'income',
    );
  }
  if (spent == 0) return;
  for (var i = 1; i <= 6; i++) {
    add(
      now.day * i ~/ 6,
      spent ~/ 6,
      domain.TransactionKind.expense,
      'groceries',
    );
  }
}

/// A charge in a currency its account does not keep.
void _foreign(LocalLedger ledger) {
  final now = DateTime.now();
  ledger.addManualTransaction(
    kind: domain.TransactionKind.expense,
    amountMinor: 4200,
    currency: 'USD',
    occurredAt: DateTime(now.year, now.month, 9, 11),
    accountId: ledger.snapshot().accounts.first.id,
    description: 'Northwind Storage',
    categoryId: 'subscriptions',
  );
}

/// Rupees, dollars and riyals: a charge answered and one still waiting, an
/// exchange, a loan in dollars and a subscription charged in them.
void _currencies(LocalLedger ledger, {bool several = true}) {
  ledger
    ..setViewPreference('home_currency', 'PKR')
    ..setOwnNames(['Sample Owner'])
    ..rememberAndroidSources([
      {
        'packageName': 'com.example.northbank',
        'label': 'Northbank',
        'configured': true,
      },
    ]);
  String account(String name, String currency, int minor, String digits) =>
      ledger.addAccount(
        name: name,
        type: currency == 'USD' ? AccountType.wallet : AccountType.bank,
        currency: currency,
        accountSuffix: digits,
        openingBalanceMinor: minor,
        sourceIds: [
          if (currency == 'PKR')
            ledger
                .sources()
                .firstWhere((it) => it.packageName == 'com.example.northbank')
                .id,
        ],
      );
  final bank = account('Northbank Current', 'PKR', 15000000, '4821');
  final wallet = several ? account('PocketPay', 'USD', 140000, '') : null;
  final riyals = several ? account('Najd Bank', 'SAR', 39600, '7730') : null;
  final now = DateTime.now();
  String add(
    String name,
    int minor,
    String from, {
    int daysAgo = 0,
    int minutes = 0,
    String? to,
    String currency = 'PKR',
    String category = 'subscriptions',
    bool income = false,
  }) => ledger.addManualTransaction(
    kind: to != null
        ? domain.TransactionKind.transfer
        : income
        ? domain.TransactionKind.income
        : domain.TransactionKind.expense,
    amountMinor: minor,
    currency: currency,
    occurredAt: DateTime(
      now.year,
      now.month,
      now.day - daysAgo,
      11,
      59 - minutes,
    ),
    accountId: to == null ? from : null,
    fromAccountId: to == null ? null : from,
    toAccountId: to,
    description: to == null ? name : null,
    categoryId: to == null ? category : 'transfer',
  );
  void cost(String id, int minor, [String currency = 'PKR']) =>
      ledger.priceTransaction(
        id,
        domain.Money(minorUnits: minor, currency: currency),
      );
  for (final (days, minor) in [(62, 558400), (31, 558800), (1, 560000)]) {
    cost(add('OpenAI', 2000, bank, daysAgo: days, currency: 'USD'), minor);
    add('Netflix', 110000, bank, daysAgo: days, minutes: 20);
  }
  add(
    'Studio invoice',
    4500000,
    bank,
    daysAgo: 2,
    income: true,
    category: 'income',
  );
  add('Corner Grocer', 184000, bank, minutes: 9, category: 'groceries');
  // As the bank said it, and nothing about what it took.
  ledger.ingestNotification({
    'notificationKey': 'waiting',
    'snapshotHash': 'waiting',
    'packageName': 'com.example.northbank',
    'postedAt': now.subtract(const Duration(minutes: 1)).millisecondsSinceEpoch,
    'title': 'Card used online',
    'text': 'You spent USD 20.00 at NORTHWIND STORAGE with your card xxx4821.',
  });
  if (wallet == null || riyals == null) return;
  add('Notion', 1500, wallet, daysAgo: 1, minutes: 30, currency: 'USD');
  add(
    'Kite Studio',
    120000,
    wallet,
    daysAgo: 2,
    currency: 'USD',
    category: 'income',
    income: true,
  );
  add(
    'HungerStation',
    4600,
    riyals,
    daysAgo: 2,
    currency: 'SAR',
    category: 'food',
  );
  cost(
    add('', 2800000, bank, daysAgo: 1, minutes: 40, to: wallet),
    10000,
    'USD',
  );
  add('', 50000, wallet, minutes: 30, currency: 'USD', to: bank);
  final lent = add('Sample Friend', 50000, wallet, daysAgo: 3, currency: 'USD');
  ledger.settleDebt(
    debtId: ledger
        .openDebt(
          transactionId: lent,
          kind: DebtKind.lent,
          counterparty: 'Sample Friend',
        )
        .id,
    amountMinor: 12000,
    currency: 'USD',
  );
}

/// The entry called [title], opened as a screen of its own.
Widget Function(SpendWiseController) _entry(String title) => (model) {
  final entry = model.transactions.firstWhere((item) => item.title == title);
  return TransactionDetailsScreen(viewModel: model, transaction: entry);
};

/// An alert the reader was not sure of. The demo ledger holds none, and the
/// screen draws the entry it is handed when the ledger does not know it.
Widget _unsure(SpendWiseController model) {
  final account = model.accounts.first;
  final at = DateTime.now();
  return TransactionDetailsScreen(
    viewModel: model,
    transaction: TransactionViewData(
      id: 'unsure',
      title: 'AL-NOOR TRD 8841',
      subtitle: account.name,
      amount: const MoneyViewData(-115000),
      kind: TransactionKind.expense,
      occurredAt: at,
      category: 'Shopping',
      accountName: account.name,
      accountId: account.id,
      isReviewed: false,
      evidence: [
        EvidenceViewData(
          id: 'alert',
          sourceLabel: 'Northbank',
          observedAt: at,
          state: EvidenceState.accepted,
          title: 'Northbank',
          body: 'Debit PKR 1,150 a/c 7104 AL-NOOR TRD 8841',
          parserId: 'pk.generic.debit',
          confidence: .62,
          reasons: const ['matched_rule_debit'],
        ),
      ],
    ),
  );
}

void main() {
  setUpAll(() async {
    PackageInfo.setMockInitialValues(
      appName: 'SpendWise',
      packageName: 'com.spendwise.app',
      version: '1.0.0',
      buildNumber: '60',
      buildSignature: '',
    );
    await loadFonts();
    await CoinShaders.load();
  });

  shot('home', (tester, shot) async => shot.save());

  // What the foot says when nothing can be heard.
  for (final (name, text) in [
    ('home-unheard', 1.0),
    ('home-unheard-large', 2.0),
  ]) {
    shot(
      name,
      (tester, shot) async {
        await tester.pumpAndSettle();
        final foot = find.textContaining('Not hearing');
        await tester.scrollUntilVisible(
          foot,
          200,
          scrollable: find.byType(Scrollable).last,
        );
        await tester.pumpAndSettle();
        await shot.save();
      },
      textScale: text,
      banks: true,
    );
  }

  shot('home-held', (tester, shot) async {
    final finger = await tester.startGesture(const Offset(150, 360));
    await finger.moveBy(const Offset(-30, 0));
    await finger.moveBy(const Offset(-10, 0));
    await tester.pumpAndSettle();
    await shot.save();
    await finger.up();
    await tester.pumpAndSettle();
  });

  shot('home-large', (tester, shot) async => shot.save(), textScale: 1.6);
  shot(
    'home-huge',
    (tester, shot) async => shot.save(),
    textScale: 2,
    size: const Size(360, 740),
  );
  shot('home-narrow', (tester, shot) async {
    await shot.save();
  }, size: const Size(360, 640));

  // Frame by frame, as a phone would draw it.
  Future<void> roll(WidgetTester tester, Shot shot, List<int> at) async {
    var now = 0;
    for (final ms in at) {
      while (now < ms) {
        now += 16;
        await tester.pump(const Duration(milliseconds: 16));
      }
      await shot.save('-${'$ms'.padLeft(4, '0')}');
    }
  }

  shot('home-arrives', (tester, shot) async {
    await roll(tester, shot, [for (var ms = 100; ms <= 1900; ms += 150) ms]);
    await tester.pumpAndSettle();
  }, settle: false);

  shot('home-returns', (tester, shot) async {
    await tap(tester, find.byTooltip('Ledger'));
    await tester.tap(find.byTooltip('Home'));
    await roll(tester, shot, [for (var ms = 60; ms <= 760; ms += 100) ms]);
    await tester.pumpAndSettle();
  });

  // Android closed the app, a payment came, and it is opened again.
  shot('home-reopens', (tester, shot) async {
    final shell = tester.widget<SpendWiseShell>(find.byType(SpendWiseShell));
    final model = shell.viewModel as SpendWiseController;
    await tester.pumpWidget(const SizedBox());
    await model.saveManualTransaction(
      ManualTransactionDraft(
        kind: TransactionKind.expense,
        amount: const MoneyViewData(2400000),
        occurredAt: DateTime.now(),
        accountId: model.accounts.first.id,
        title: 'Laptop repair',
        category: 'Shopping',
      ),
    );
    await tester.pumpWidget(
      RepaintBoundary(
        key: const ValueKey('shot'),
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: shot.name.endsWith('light')
              ? SpendWiseTheme.light
              : SpendWiseTheme.dark,
          home: SpendWiseShell(viewModel: model),
        ),
      ),
    );
    await roll(tester, shot, [for (var ms = 0; ms <= 1500; ms += 100) ms]);
    await tester.pumpAndSettle();
  });

  shot('home-spends', (tester, shot) async {
    final model =
        tester.widget<SpendWiseShell>(find.byType(SpendWiseShell)).viewModel
            as SpendWiseController;
    await model.saveManualTransaction(
      ManualTransactionDraft(
        kind: TransactionKind.expense,
        amount: const MoneyViewData(2400000),
        occurredAt: DateTime.now(),
        accountId: model.accounts.first.id,
        title: 'Laptop repair',
        category: 'Shopping',
      ),
    );
    await roll(tester, shot, [for (var ms = 60; ms <= 860; ms += 100) ms]);
    await tester.pumpAndSettle();
  });

  shot('home-dragged', (tester, shot) async {
    final finger = await tester.startGesture(const Offset(330, 420));
    await tester.pump(const Duration(milliseconds: 16));
    for (var i = 0; i < 27; i++) {
      await finger.moveBy(const Offset(-11, 0));
      await tester.pump(const Duration(milliseconds: 16));
      if (i > 2 && i % 4 == 0) {
        await shot.save('-${'$i'.padLeft(2, '0')}');
      }
    }
    await finger.up();
    await roll(tester, shot, [100, 220, 340, 460]);
    await tester.pumpAndSettle();
  });

  for (final (name, savings, categories, seed)
      in <(String, String, String, void Function(LocalLedger))>[
        ('siblings', 'siblings', 'off', (l) => l.seedDemoData()),
        ('divided', 'divided', 'top', (l) => l.seedDemoData()),
        ('all', 'off', 'all', (l) => l.seedDemoData()),
        ('mostly', 'off', 'all', (l) => _month(l, [5000000, 900000], 4900000)),
        ('short', 'off', 'off', (l) => _month(l, [5000000], 6900000)),
        ('nothing', 'off', 'off', (l) => _month(l, [], 2300000)),
        ('millions', 'off', 'off', (l) => _month(l, [512345600], 230000000)),
        ('untouched', 'off', 'off', (l) => _month(l, [9000000], 0)),
      ]) {
    shot(
      'home-case-$name',
      (tester, shot) async {
        await shot.save();
        if (categories == 'off') return;
        await tester.drag(find.byType(CustomScrollView), const Offset(0, -900));
        await tester.pumpAndSettle();
        await shot.save('-foot');
      },
      fresh: (ledger) {
        seed(ledger);
        ledger
          ..setViewPreference('home_savings', savings)
          ..setViewPreference('home_categories', categories);
      },
    );
  }

  shot('ledger', (tester, shot) async {
    await tap(tester, find.byTooltip('Ledger'));
    await shot.save();
  });

  for (final (name, scale) in [('', 1.0), ('-large', 2.0)]) {
    shot('ledger-hold$name', width: 360, textScale: scale, (
      tester,
      shot,
    ) async {
      await tap(tester, find.byTooltip('Ledger'));
      Future<void> hold(Finder row) async {
        await tester.ensureVisible(row);
        await tester.pumpAndSettle();
        await tester.longPress(row);
        await tester.pumpAndSettle();
      }

      await hold(find.text('Al-Fatah').first);
      await shot.save();
      await tap(tester, find.text('Choose more'));
      await tap(tester, find.byType(EntryRow).at(1));
      await tap(tester, find.byType(EntryRow).at(2));
      await shot.save('-choosing');
      await tap(tester, find.text('All'));
      await shot.save('-everything');
      await tap(tester, find.text('File under'));
      await shot.save('-several');
      await tap(tester, find.text('Shopping').last);
      await shot.save('-filed');
    });
  }

  for (final (name, width, scale) in [
    ('', 411.0, 1.0),
    ('-narrow', 360.0, 1.0),
    ('-large', 360.0, 2.0),
  ]) {
    shot('ledger-wheel$name', width: width, textScale: scale, (
      tester,
      shot,
    ) async {
      await tap(tester, find.byTooltip('Ledger'));
      final rows = find.text('Shell fuel');
      Future<void> hold(double across, Offset slide, String to) async {
        await tester.scrollUntilVisible(
          rows,
          200,
          scrollable: find
              .descendant(
                of: find.byType(LedgerScreen),
                matching: find.byWidgetPredicate(
                  (it) => it is Scrollable && it.axis == Axis.vertical,
                ),
              )
              .first,
        );
        await tester.ensureVisible(rows.first);
        await tester.pumpAndSettle();
        final box = tester.getRect(rows.first);
        final finger = await tester.startGesture(
          Offset(width * across, box.center.dy),
        );
        await tester.pump(const Duration(milliseconds: 400));
        await tester.pumpAndSettle();
        if (slide != Offset.zero) {
          await finger.moveBy(slide);
          await tester.pumpAndSettle();
        }
        await shot.save(to);
        await finger.moveTo(box.center);
        await finger.moveBy(const Offset(0, 1));
        await finger.cancel();
        await tester.pumpAndSettle();
      }

      await hold(.5, Offset.zero, '');
      await hold(.5, const Offset(30, -50), '-slid');
      await hold(.92, const Offset(-60, -20), '-right');
      await hold(.06, const Offset(50, -40), '-left');
      for (final (at, name) in [(150.0, '-top'), (270.0, '-high')]) {
        final list = tester.state<ScrollableState>(
          find.descendant(
            of: find.byType(LedgerScreen),
            matching: find.byWidgetPredicate(
              (it) => it is Scrollable && it.axis == Axis.vertical,
            ),
          ),
        );
        final row = find.text('Foodpanda');
        list.position.jumpTo(0);
        await tester.pumpAndSettle();
        while (row.evaluate().isEmpty) {
          list.position.jumpTo(list.position.pixels + 200);
          await tester.pumpAndSettle();
        }
        list.position.jumpTo(
          math.max(
            0,
            list.position.pixels + tester.getCenter(row.first).dy - at,
          ),
        );
        await tester.pumpAndSettle();
        final finger = await tester.startGesture(tester.getCenter(row.first));
        await tester.pump(const Duration(milliseconds: 400));
        await tester.pumpAndSettle();
        await shot.save(name);
        await finger.cancel();
        await tester.pumpAndSettle();
      }
    });
  }

  shot('ledger-landing', width: 411, (tester, shot) async {
    await tap(tester, find.byTooltip('Ledger'));
    final row = find.text('Al-Fatah').first;
    final finger = await tester.startGesture(
      Offset(205, tester.getCenter(row).dy),
    );
    await tester.pump(const Duration(milliseconds: 360));
    for (final at in [60, 140]) {
      await tester.pump(const Duration(milliseconds: 80));
      await shot.save('-0-open-$at');
    }
    await tester.pumpAndSettle();
    await finger.moveBy(
      tester.getCenter(find.text('Shopping').last) -
          Offset(205, tester.getCenter(row).dy) -
          const Offset(0, 40),
    );
    await tester.pumpAndSettle();
    await shot.save('-1-chosen');
    await finger.up();
    await tester.pump();
    for (var at = 90; at <= 1530; at += 90) {
      await tester.pump(const Duration(milliseconds: 90));
      await shot.save('-2-${at.toString().padLeft(4, '0')}');
    }
  });

  shot(
    'ledger-hold-again',
    width: 360,
    (tester, shot) async {
      await tap(tester, find.byTooltip('Ledger'));
      await tester.longPress(find.text('Zed Mart').first);
      await tester.pumpAndSettle();
      await shot.save();
      await tap(tester, find.byType(Switch));
      await shot.save('-all');
      await tester.tap(find.text('Rides').first);
      await tester.pumpAndSettle();
      await shot.save('-filed');
    },
    seed: (ledger) {
      final bank = ledger.snapshot().accounts.first.id;
      final rides = ledger.addCategory('Rides').id;
      for (final (i, category) in ['other', rides, rides].indexed) {
        ledger.addManualTransaction(
          kind: domain.TransactionKind.expense,
          amountMinor: 145000,
          currency: 'PKR',
          occurredAt: DateTime.now().subtract(Duration(days: i)),
          accountId: bank,
          description: 'Zed Mart',
          categoryId: category,
        );
      }
    },
  );

  shot('ledger-moves', (tester, shot) async {
    await tap(tester, find.byTooltip('Ledger'));
    final model =
        tester.widget<SpendWiseShell>(find.byType(SpendWiseShell)).viewModel
            as SpendWiseController;
    await shot.save('-0');
    await model.saveManualTransaction(
      ManualTransactionDraft(
        kind: TransactionKind.expense,
        amount: const MoneyViewData(240000),
        occurredAt: DateTime.now(),
        accountId: model.accounts.first.id,
        title: 'Laptop repair',
        category: 'Shopping',
      ),
    );
    await roll(tester, Shot(tester, '${shot.name}-comes'), [
      for (var ms = 16; ms <= 400; ms += 48) ms,
    ]);
    await tester.pumpAndSettle();
    await model.deleteTransaction(
      model.transactions.firstWhere((it) => it.title == 'Laptop repair').id,
    );
    await roll(tester, Shot(tester, '${shot.name}-goes'), [
      for (var ms = 16; ms <= 450; ms += 48) ms,
    ]);
    await tester.pumpAndSettle();
  });

  shot('ledger-deletes', (tester, shot) async {
    await tap(tester, find.byTooltip('Ledger'));
    await tap(tester, find.text('Al-Fatah'));
    await tap(tester, find.byTooltip('More'));
    await tap(tester, find.text('Delete transaction'));
    await tester.tap(find.text('Delete transaction').last);
    await roll(tester, shot, [for (var ms = 16; ms <= 1000; ms += 64) ms]);
    await tester.pumpAndSettle();
    await shot.save('-done');
  });

  shot('ledger-search', (tester, shot) async {
    await tap(tester, find.byTooltip('Ledger'));
    await tap(tester, find.byTooltip('Search the ledger'));
    await tester.enterText(find.byType(TextField), 'meezan');
    await tester.pumpAndSettle();
    await shot.save();
  });

  shot('ledger-filter', (tester, shot) async {
    await tap(tester, find.byTooltip('Ledger'));
    await tap(tester, find.byTooltip('Filter the ledger'));
    await tap(tester, find.text('Money out'));
    await tap(tester, find.widgetWithText(ChoiceChip, 'Groceries'));
    await shot.save('-sheet');
    await tap(tester, find.byType(FilledButton));
    await shot.save();
  });

  shot('ledger-months', (tester, shot) async {
    await tap(tester, find.byTooltip('Ledger'));
    await tap(tester, find.byTooltip('Previous month'));
    await shot.save('-before');
    await tap(tester, find.bySemanticsLabel(RegExp('^Showing ')));
    await shot.save();
  });

  shot('ledger-scrolled', (tester, shot) async {
    await tap(tester, find.byTooltip('Ledger'));
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -420));
    await tester.pumpAndSettle();
    await shot.save();
  });

  shot(
    'ledger-review',
    (tester, shot) async => shot.save(),
    size: const Size(360, 800),
    home: (model) => Scaffold(
      body: LedgerScreen(viewModel: model, decisions: 3, onOpenReview: () {}),
    ),
  );

  shot(
    'ledger-large',
    (tester, shot) async {
      await tap(tester, find.byTooltip('Ledger'));
      await shot.save();
      await tap(tester, find.byTooltip('Record something by hand'));
      await shot.save('-add');
    },
    textScale: 2,
    size: const Size(360, 800),
  );

  shot('insights', (tester, shot) async {
    await tap(tester, find.byTooltip('Insights'));
    await shot.save();
  });

  // A month before, so there is something to compare with.
  void before(LocalLedger ledger) {
    final now = DateTime.now();
    final account = ledger.snapshot().accounts.first.id;
    for (final (day, minor, category) in const [
      (1, 2210000, 'bills'),
      (3, 310000, 'food'),
      (9, 640000, 'groceries'),
      (14, 520000, 'travel'),
    ]) {
      ledger.addManualTransaction(
        kind: domain.TransactionKind.expense,
        amountMinor: minor,
        occurredAt: DateTime(now.year, now.month - 1, day, 9),
        accountId: account,
        description: 'Earlier',
        categoryId: category,
      );
    }
  }

  void insights(
    String name, {
    Map<String, String> prefs = const {},
    Steps? then,
    double textScale = 1,
    double width = 393,
  }) => shot(
    'insights-$name',
    (tester, shot) async {
      await tap(tester, find.byTooltip('Insights'));
      await then?.call(tester, shot);
      await shot.save();
    },
    textScale: textScale,
    width: width,
    seed: (ledger) {
      before(ledger);
      prefs.forEach(ledger.setViewPreference);
    },
  );

  insights(
    'held',
    then: (tester, shot) async {
      await tester.tapAt(
        tester.getTopLeft(find.byType(DayColumns)) + const Offset(50, 60),
      );
      await tester.pumpAndSettle();
    },
  );
  insights(
    'focused',
    then: (tester, shot) => tap(tester, find.text('Groceries')),
  );
  insights(
    'entries',
    then: (tester, shot) async {
      await tap(tester, find.text('Groceries'));
      await tap(tester, find.textContaining('See 2'));
    },
  );
  // A category that has filled up with everybody nobody has filed.
  void other(LocalLedger ledger) {
    final now = DateTime.now();
    final accounts = [
      for (final account in ledger.snapshot().accounts)
        if (account.type == AccountType.bank) account.id,
    ];
    for (final (i, (name, minor)) in const [
      ('Valley Tailors', 480000),
      ('Sara Example', 1250000),
      ('VALLEY TAILORS (NBK AC', 310000),
      ('Corner Laundry', 45000),
      ('Omar Sample', 700000),
      ('Corner Laundry', 52000),
      ('Paper Lane Stationers', 128000),
      ('AMZN Mktp', 412500),
      ('Corner Laundry', 38000),
      ('Amazon', 229900),
      ('Hill View Parking', 10000),
      ('Sara Example', 400000),
      ('Dana Placeholder', 90000),
      ('Green Door Repairs', 265000),
    ].indexed) {
      ledger.addManualTransaction(
        kind: domain.TransactionKind.expense,
        amountMinor: minor,
        occurredAt: i < 9
            ? DateTime(now.year, now.month, math.max(1, now.day - i), 0, i)
            : DateTime(now.year, now.month - i + 7, 11, 9),
        accountId: accounts[i % accounts.length],
        description: name,
        categoryId: 'other',
      );
    }
  }

  for (final (name, width, textScale) in const [
    ('', 393.0, 1.0),
    ('-narrow', 360.0, 1.0),
    ('-large', 360.0, 2.0),
  ]) {
    shot(
      'sorting$name',
      (tester, shot) async {
        await shot.save();
        await tap(tester, find.textContaining('Show all'));
        await shot.save('-ever');
        await _tapText(tester, 'Corner Laundry');
        await shot.save('-open');
        await tap(tester, find.text('Choose'));
        await _tapText(tester, 'Corner Laundry');
        await tap(tester, find.text('Corner Laundry'));
        await tap(tester, find.text('Corner Laundry'));
        await tap(tester, find.text('−520'));
        if (textScale == 1) await _tapText(tester, 'Omar Sample');
        await shot.save('-chosen');
        await tap(tester, find.text('File under'));
        await shot.save('-asked');
        await tap(tester, find.text('Shopping'));
        await shot.save('-filed');
        final model = tester
            .widget<CategoryEntriesScreen>(find.byType(CategoryEntriesScreen))
            .viewModel;
        await model.uiFileEntries([
          for (final it in model.transactions)
            if (it.category == 'Other') it.id,
        ], 'Shopping');
        await tester.pumpAndSettle(const Duration(seconds: 1));
        await shot.save('-empty');
      },
      width: width,
      textScale: textScale,
      seed: other,
      home: (model) => CategoryEntriesScreen(
        viewModel: model,
        currency: 'PKR',
        category: 'Other',
        resolution: AnalyticsResolution.thisMonth,
        tone: model.tonesFor(const ['Other']).of('Other'),
      ),
    );
  }
  insights('week', prefs: {'insights_period': 'thisWeek'});
  for (final (name, scale) in [('dates', 1.0), ('dates-large', 2.0)]) {
    insights(
      name,
      textScale: scale,
      then: (tester, shot) async {
        await tap(tester, find.byTooltip('Earlier'));
        await shot.save('-month');
        await tap(tester, find.byIcon(Icons.expand_more_rounded).first);
        await shot.save('-chooser');
        await tester.scrollUntilVisible(
          find.text('Pick two dates'),
          120,
          scrollable: find.byType(Scrollable).last,
        );
        await tester.pumpAndSettle();
        await shot.save('-chooser-down');
        await _tapText(tester, 'Pick two dates');
        await shot.save('-calendar');
        await tester.tap(find.text('3').first);
        await tester.pumpAndSettle();
        await tester.tap(find.text('12').first);
        await tester.pumpAndSettle();
        await shot.save('-picked');
        await tester.tap(find.text('Show'));
        await tester.pumpAndSettle();
        await tester.pageBack();
        await tester.pumpAndSettle();
      },
    );
  }

  /// Money held for somebody, handed on a part at a time.
  for (final (name, scale) in [('held-for', 1.0), ('held-for-large', 2.0)]) {
    shot(
      name,
      (tester, shot) async {
        await _tapText(tester, 'Open');
        await shot.save();
        await tap(tester, find.byTooltip('Share with them'));
        await shot.save('-message');
      },
      textScale: scale,
      fresh: (ledger) {
        final bank = ledger.addAccount(
          name: 'Meezan Current',
          type: AccountType.bank,
          openingBalanceMinor: 50000000,
        );
        String add(domain.TransactionKind kind, int major, int days) =>
            ledger.addManualTransaction(
              kind: kind,
              amountMinor: major * 100,
              occurredAt: DateTime.now().subtract(Duration(days: days)),
              accountId: bank,
              description: 'Sample Friend',
            );
        final debt = ledger.openDebt(
          transactionId: add(domain.TransactionKind.income, 50000, 40),
          kind: DebtKind.holding,
          counterparty: 'Sample Friend',
        );
        for (final (major, days) in [(12000, 31), (8000, 12)]) {
          ledger.settleDebt(
            debtId: debt.id,
            amountMinor: major * 100,
            transactionId: add(domain.TransactionKind.expense, major, days),
          );
        }
        ledger.settleDebt(debtId: debt.id, amountMinor: 500000);
      },
      home: (model) => Scaffold(
        body: Center(
          child: Builder(
            builder: (context) => TextButton(
              onPressed: () => debt_sheets.openDebt(
                context,
                viewModel: model,
                debt: model.debts.single,
              ),
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );
  }
  insights('months', prefs: {'insights_period': 'months'});
  insights('changed', prefs: {'insights_change': 'amounts'});
  insights('dial', prefs: {'insights_share': 'chronograph'});
  insights('desk', prefs: {'insights_share': 'desk'});
  insights(
    'desk-large',
    prefs: {'insights_share': 'desk'},
    width: 360,
    textScale: 2,
    then: (tester, shot) async {
      await tester.ensureVisible(find.byType(MixingDesk));
      await tester.pumpAndSettle();
    },
  );
  // Every colour there is, by eye.
  for (final palette in SpendWisePalette.all) {
    shot(
      'palette-${palette.id}',
      (tester, shot) => shot.save(),
      size: const Size(393, 852),
      home: (_) => _Colours(palette),
    );
  }
  insights(
    'trace',
    prefs: {'insights_share': 'off', 'insights_change': 'seismograph'},
  );
  insights('gate', prefs: {'insights_share': 'off', 'insights_change': 'gate'});
  insights('narrow', width: 360);
  insights(
    'large',
    width: 360,
    textScale: 2,
    then: (tester, shot) => tap(tester, find.text('Groceries')),
  );
  insights(
    'period',
    then: (tester, shot) => tap(tester, find.text('This month')),
  );
  for (final (name, row) in [
    ('sections', null),
    ('choose-days', 'Over time'),
    ('choose-where', 'Where your money went'),
    ('choose-change', 'What changed'),
  ]) {
    insights(
      name,
      prefs: {'insights_change': 'gate'},
      then: (tester, shot) async {
        final door = find.text('Change what Insights shows');
        // Not the first one: the tabs lie in a pager, and that is it.
        final page = find
            .byWidgetPredicate(
              (widget) =>
                  widget is Scrollable &&
                  widget.axisDirection == AxisDirection.down,
            )
            .hitTestable()
            .first;
        await tester.scrollUntilVisible(door, 300, scrollable: page);
        await tester.pumpAndSettle();
        await tester.drag(page, const Offset(0, -300));
        await tester.pumpAndSettle();
        await tap(tester, door);
        if (row != null) await tap(tester, find.text(row));
      },
    );
  }

  shot('accounts', (tester, shot) async {
    await tap(tester, find.byTooltip('Accounts'));
    await shot.save();
  });

  Future<void> openAccounts(WidgetTester tester) =>
      tap(tester, find.byTooltip('Accounts'));

  for (final count in [1, 2, 4, 7, 12]) {
    shot(
      'wallet-$count',
      (tester, shot) async {
        await openAccounts(tester);
        await _decoded(tester);
        await shot.save();
        if (count != 7) {
          for (final leather in {
            if (count > 2) _leather.last,
            _leather.first,
          }) {
            await tester.ensureVisible(leather);
            await tester.pumpAndSettle();
            await tap(tester, leather);
          }
          return shot.save('-closed');
        }
        await tap(tester, find.byTooltip('Take cards out'));
        await shot.save('-out');
        await tester.drag(
          find.byType(SingleChildScrollView),
          const Offset(0, -520),
        );
        await tester.pumpAndSettle();
        await shot.save('-outmid');
        await tester.drag(
          find.byType(SingleChildScrollView),
          const Offset(0, -4000),
        );
        await tester.pumpAndSettle();
        await shot.save('-outend');
      },
      banks: true,
      ratio: 2.625,
      size: const Size(411, 923),
      fresh: (ledger) => _purse(ledger, count),
    );
  }

  shot(
    'wallet-moves',
    (tester, shot) async {
      Future<void> film(String name, int frames, int every) async {
        for (var i = 1; i <= frames; i++) {
          await tester.pump(const Duration(milliseconds: 16));
          if (i % every == 0) {
            await shot.save('-$name${'$i'.padLeft(2, '0')}');
          }
        }
        await tester.pumpAndSettle();
      }

      await tester.tap(find.byTooltip('Accounts'));
      await film('in', 40, 8);
      await _decoded(tester);
      await tester.tap(find.text('UBL Current'));
      await film('open', 28, 4);
      await _decoded(tester);
      await shot.save('-page');
      await tester.pageBack();
      await film('close', 28, 4);
      await tester.tap(find.byTooltip('Take cards out'));
      await film('out', 48, 8);
      await tester.tap(find.byTooltip('Put cards back'));
      await film('back', 48, 8);
      await shot.save('-back');
    },
    banks: true,
    size: const Size(411, 923),
    fresh: (ledger) => _purse(ledger, 7),
  );

  // A card pulled down off its page and let go of, and the light that says the
  // leather can be touched.
  for (final (name, text) in [
    ('wallet-pull', 1.0),
    ('wallet-pull-large', 2.0),
  ]) {
    shot(
      name,
      (tester, shot) async {
        const frame = Duration(milliseconds: 8);
        await openAccounts(tester);
        await _decoded(tester);
        Future<void> glint(String part) async {
          await tester.pump(const Duration(seconds: 3));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 750));
          await shot.save('-$part');
          await tester.pumpAndSettle();
        }

        await glint('glint');
        await tester.tap(find.text('UBL Current'));
        await tester.pumpAndSettle();
        final finger = await tester.startGesture(const Offset(180, 220));
        for (var i = 1; i <= 36; i++) {
          await finger.moveBy(const Offset(.5, 5), timeStamp: frame * i);
          await tester.pump(frame);
          if (i % 9 == 0) await shot.save('-down${'$i'.padLeft(2, '0')}');
        }
        await finger.up(timeStamp: frame * 36);
        for (var i = 1; i <= 36; i++) {
          await tester.pump(frame);
          if (i % 6 == 0) await shot.save('-let${'$i'.padLeft(2, '0')}');
        }
        await tester.pumpAndSettle();
      },
      banks: true,
      textScale: text,
      size: const Size(411, 923),
      fresh: (ledger) => _purse(ledger, 7),
    );
  }

  shot(
    'wallet-hand',
    (tester, shot) async {
      await openAccounts(tester);
      await _decoded(tester);
      final pack = tester.getRect(find.byType(CardPocket).first);
      final finger = await tester.startGesture(
        pack.topCenter + const Offset(-90, 80),
      );
      await tester.pump(const Duration(milliseconds: 200));
      await finger.moveBy(
        const Offset(0, 22),
        timeStamp: const Duration(milliseconds: 200),
      );
      for (var i = 1; i <= 30; i++) {
        await finger.moveBy(const Offset(5, 6));
        await tester.pump(const Duration(milliseconds: 16));
        if (i % 6 == 0) await shot.save('-riffle${'$i'.padLeft(2, '0')}');
      }
      await finger.up();
      for (var i = 1; i <= 12; i++) {
        await tester.pump(const Duration(milliseconds: 16));
        if (i % 6 == 0) await shot.save('-let${'$i'.padLeft(2, '0')}');
      }
      await tester.pumpAndSettle();
    },
    banks: true,
    size: const Size(411, 923),
    fresh: (ledger) => _purse(ledger, 7),
  );

  // Closing and opening, a frame every 50 ms from the moment the finger is
  // lifted, and turned round half way.
  for (final (name, count) in [
    ('wallet-strap', 6),
    ('wallet-strap-one', 1),
    ('wallet-strap-many', 12),
  ]) {
    shot(
      name,
      (tester, shot) async {
        await openAccounts(tester);
        await _decoded(tester);
        Future<void> film(String part, int frames, {int turn = -1}) async {
          await tester.tap(_leather.first);
          await tester.pump();
          for (var i = 0; i < frames; i++) {
            await shot.save('-$part${'$i'.padLeft(2, '0')}');
            if (i == turn) await tester.tap(_leather.first);
            for (var step = 0; step < 5; step++) {
              await tester.pump(const Duration(milliseconds: 10));
            }
          }
          await tester.pumpAndSettle();
        }

        await film('shut', 20);
        final press = await tester.startGesture(
          tester.getCenter(_leather.first),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));
        await shot.save('-press');
        await press.cancel();
        await tester.pumpAndSettle();
        await film('open', 20);
        await film('turn', 20, turn: 5);
      },
      banks: true,
      size: const Size(411, 923),
      fresh: (ledger) => _purse(ledger, count),
    );
  }

  shot(
    'wallet-large',
    (tester, shot) async {
      await openAccounts(tester);
      await _decoded(tester);
      await shot.save();
      await tap(tester, _leather);
      await shot.save('-closed');
    },
    banks: true,
    width: 360,
    textScale: 2,
    ratio: 2.625,
    fresh: (ledger) => _purse(ledger, 4),
  );

  shot(
    'wallet-filter',
    (tester, shot) async {
      await openAccounts(tester);
      await shot.save();
      await tap(tester, find.textContaining('USD'));
      await shot.save('-usd');
      await tap(tester, _leather);
      await shot.save('-usd-closed');
      await tap(tester, find.text('Show all'));
      await shot.save('-closed');
    },
    ratio: 2.625,
    size: const Size(411, 923),
    fresh: (ledger) {
      for (final (name, type, currency, minor) in const [
        ('Meezan Current', AccountType.bank, 'PKR', 17250000),
        ('SadaPay', AccountType.wallet, 'PKR', 2220000),
        ('Travel card', AccountType.card, 'USD', 184000),
        ('Freelance', AccountType.bank, 'USD', 90000),
        ('Riyadh Current', AccountType.bank, 'SAR', 610000),
        ('Hajj Fund', AccountType.savings, 'PKR', 8090000),
        ('Dollar Savings', AccountType.savings, 'USD', 500000),
      ]) {
        ledger.addAccount(
          name: name,
          type: type,
          currency: currency,
          openingBalanceMinor: minor,
        );
      }
    },
  );

  shot(
    'wallet-cash',
    (tester, shot) async {
      await openAccounts(tester);
      await tap(tester, find.text('Cash'));
      await shot.save();
    },
    banks: true,
    fresh: (ledger) => _purse(ledger, 7),
  );

  shot('account', (tester, shot) async {
    await openAccounts(tester);
    await tap(tester, find.text('Meezan Current'));
    await shot.save();
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -900));
    await tester.pumpAndSettle();
    await shot.save('-foot');
    await tap(tester, find.text('Edit account'));
    await shot.save('-edit');
    await tester.tapAt(const Offset(10, 50));
    await tester.pumpAndSettle();
    await tap(tester, find.text('Adjust balance'));
    await tester.enterText(find.byType(TextFormField), '190000');
    await tester.pumpAndSettle();
    await shot.save('-adjust');
  });

  shot('account-add', (tester, shot) async {
    await openAccounts(tester);
    await tap(tester, find.byTooltip('Add account'));
    await shot.save();
  });

  shot('accounts-foot', (tester, shot) async {
    await openAccounts(tester);
    await tester.drag(
      find.byType(SingleChildScrollView),
      const Offset(0, -900),
    );
    await tester.pumpAndSettle();
    await shot.save();
  });

  shot(
    'accounts-large',
    (tester, shot) async {
      await openAccounts(tester);
      await shot.save();
      await tap(tester, find.text('Cash'));
      await shot.save('-page');
    },
    textScale: 2,
    width: 360,
  );

  for (final (name, width, scale) in [
    ('', 393.0, 1.0),
    ('-large', 360.0, 2.0),
  ]) {
    shot(
      'accounts-empty$name',
      (tester, shot) async {
        await openAccounts(tester);
        await shot.save();
      },
      fresh: (_) {},
      width: width,
      textScale: scale,
    );
    shot(
      'subscriptions-empty$name',
      (tester, shot) => shot.save(),
      fresh: (_) {},
      home: (model) => SubscriptionsScreen(viewModel: model),
      width: width,
      textScale: scale,
    );
  }

  void bank(LocalLedger ledger, String name, int rupees, {bool put = false}) =>
      ledger.addAccount(
        name: name,
        type: put ? AccountType.savings : AccountType.bank,
        accountSuffix: put ? null : '4821',
        openingBalanceMinor: rupees * 100,
      );

  shot('accounts-single', (tester, shot) async {
    await openAccounts(tester);
    await shot.save();
  }, fresh: (ledger) => bank(ledger, 'Everyday', 84200));

  shot(
    'accounts-edges',
    (tester, shot) async {
      await openAccounts(tester);
      await shot.save();
    },
    fresh: (ledger) {
      bank(ledger, 'Everyday', 50000);
      bank(ledger, 'Joint', 50000);
      bank(ledger, 'Credit card', -21000);
      bank(ledger, 'Old wallet', 40);
      bank(ledger, 'Rainy day', 50000, put: true);
    },
  );

  for (final (suffix, scale, width) in const [
    ('', 1.0, 393.0),
    ('-large', 2.0, 360.0),
  ]) {
    shot('add$suffix', textScale: scale, width: width, (tester, shot) async {
      await tap(tester, find.byTooltip('Record something by hand'));
      await shot.save();
      await tester.enterText(find.byType(TextField).first, '2350');
      await tester.enterText(find.byType(TextField).last, 'im');
      for (var ms = 0; ms < 300; ms += 60) {
        await tester.pump(const Duration(milliseconds: 60));
        if (suffix.isEmpty) await shot.save('-opens-$ms');
      }
      await tester.pumpAndSettle();
      await shot.save('-names');
      await _tapText(tester, 'Imtiaz Super Market');
      await shot.save('-filled');
      await tap(tester, find.text('Transfer'));
      await tap(tester, find.text('Add transfer'));
      await shot.save('-refused');
      await tap(tester, find.text('Expense'));
      await _tapText(tester, 'Category');
      await shot.save('-category');
    });
  }

  for (final (suffix, scale, width) in const [
    ('', 1.0, 393.0),
    ('-large', 2.0, 360.0),
  ]) {
    shot('message$suffix', textScale: scale, width: width, (
      tester,
      shot,
    ) async {
      final messenger = tester.binding.defaultBinaryMessenger;
      const channel = IncomingBridge.channel;
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      Future<void> send(String text) async {
        messenger.setMockMethodCallHandler(
          channel,
          (_) async => {'text': text},
        );
        await messenger.handlePlatformMessage(
          channel.name,
          const StandardMethodCodec().encodeMethodCall(
            const MethodCall('arrived'),
          ),
          (_) {},
        );
        await tester.pumpAndSettle();
      }

      final now = DateTime.now();
      final on = '${now.year}-${'${now.month}'.padLeft(2, '0')}';
      await send('PKR 4,500.00 paid at SAMPLE CLINIC on $on-01 14:20.');
      await shot.save();
      await tester.tapAt(const Offset(180, 40));
      await tester.pumpAndSettle();
      await send('PKR 5,400.00 paid at IMTIAZ SUPER MARKET on $on-05.');
      await shot.save('-twice');
      await tester.tapAt(const Offset(180, 40));
      await tester.pumpAndSettle();
      await send('PKR 900.00 paid at SAMPLE CLINIC. Thank you.');
      await shot.save('-undated');
      await tester.tapAt(const Offset(180, 40));
      await tester.pumpAndSettle();
      await send('See you at the park');
      await shot.save('-nothing');
    });
  }

  shot(
    'settings',
    (tester, shot) async => shot.save(),
    home: (model) => SettingsScreen(viewModel: model),
  );

  shot(
    'appearance',
    (tester, shot) async => shot.save(),
    home: (model) => AppearanceScreen(viewModel: model),
  );

  shot(
    'review',
    (tester, shot) async => shot.save(),
    home: (model) => ReviewPage(viewModel: model),
  );

  shot('entry-expense', (tester, shot) async {
    await shot.save();
    await _tapText(tester, 'Whose money was this?');
    await _tapText(tester, 'Where this came from');
    await shot.save('-open');
  }, home: _entry('Imtiaz Super Market'));

  shot(
    'entry-edits',
    (tester, shot) async {
      await _tapText(tester, 'Expense');
      await shot.save('-kind');
      await _tapText(tester, 'Transfer');
      await shot.save('-destination');
      await _tapText(tester, 'Emergency Fund');
      await shot.save('-done');
      await tap(tester, find.text('Undo'));
      await _tapText(tester, 'Imtiaz Super Market');
      await shot.save('-name');
      await tester.tapAt(const Offset(200, 60));
      await tester.pumpAndSettle();
      await tap(tester, find.textContaining('5,400'));
      await shot.save('-amount');
      await tester.tapAt(const Offset(200, 60));
      await tester.pumpAndSettle();
      await _tapText(tester, 'Groceries');
      await tap(tester, find.text('Food & dining'));
      await tap(tester, find.byType(Switch));
      await shot.save('-category');
    },
    seed: _foreign,
    home: _entry('Imtiaz Super Market'),
  );

  shot(
    'entry-transfer',
    (tester, shot) async => shot.save(),
    home: _entry('Into the emergency fund'),
  );

  shot(
    'entry-income',
    (tester, shot) async => shot.save(),
    home: _entry('Salary'),
  );

  shot('entry-pending', (tester, shot) async {
    await shot.save();
  }, home: _unsure);

  shot(
    'entry-pending-large',
    (tester, shot) async => shot.save(),
    home: _unsure,
    textScale: 2,
    width: 360,
  );

  shot('entry-date', (tester, shot) async {
    await tap(tester, find.textContaining(', 18:00'));
    await shot.save('-day');
    await _tapText(tester, 'OK');
    await shot.save('-time');
  }, home: _entry('Imtiaz Super Market'));

  // A payment out of its row and back into it: opening, pulled and let go of,
  // sent back, and caught on its way. The number is the frame, at 120 a second.
  for (final (name, text) in [
    ('entry-flight', 1.0),
    ('entry-flight-large', 2.0),
  ]) {
    shot(
      name,
      (tester, shot) async {
        const frame = Duration(microseconds: 8333);
        await tap(tester, find.byTooltip('Ledger'));
        await _decoded(tester);
        await shot.save('-list');
        // A row clear of the bar at the bottom, however large it is set.
        final row = find.text(text > 1 ? 'Into the Hajj fund' : 'Al-Fatah');
        Future<void> film(String part, int frames, int every) async {
          for (var i = 1; i <= frames; i++) {
            await tester.pump(frame);
            if (i % every == 0) {
              await shot.save('-$part${'$i'.padLeft(2, '0')}');
            }
          }
        }

        await tester.tap(row);
        await film('open', 48, 4);
        await tester.pumpAndSettle();
        await shot.save('-page');
        final finger = await tester.startGesture(const Offset(180, 420));
        for (var i = 1; i <= 32; i++) {
          await finger.moveBy(const Offset(.6, 5), timeStamp: frame * i);
          await tester.pump(frame);
          if (i % 8 == 0) await shot.save('-pull${'$i'.padLeft(2, '0')}');
        }
        await finger.up(timeStamp: frame * 32);
        await film('drop', 48, 4);
        await tester.pumpAndSettle();
        await shot.save('-back');
      },
      banks: true,
      textScale: text,
      size: const Size(393, 852),
    );
  }

  shot(
    'entry-foreign',
    (tester, shot) async {
      await shot.save();
      await _tapText(tester, 'Add cost');
      await shot.save('-cost');
    },
    seed: _foreign,
    home: _entry('Northwind Storage'),
  );

  // Several currencies, and one with a single charge in another.
  for (final (size, text, width) in [
    ('', 1.0, 360.0),
    ('-large', 2.0, 360.0),
  ]) {
    void money(
      String name,
      Steps steps, {
      Widget Function(SpendWiseController)? home,
      bool several = true,
    }) => shot(
      'money-$name$size',
      steps,
      textScale: text,
      size: Size(width, 800),
      home: home,
      fresh: (ledger) => _currencies(ledger, several: several),
    );
    AccountScreen account(SpendWiseController model, String name) =>
        AccountScreen(
          viewModel: model,
          account: model.accounts.firstWhere((it) => it.name == name),
        );
    TransactionViewData waiting(SpendWiseController model) => model.transactions
        .firstWhere((it) => it.uncounted && it.evidence.isNotEmpty);
    Widget entry(
      SpendWiseController model,
      bool Function(TransactionViewData) which,
    ) => TransactionDetailsScreen(
      viewModel: model,
      transaction: model.transactions.firstWhere(which),
    );

    money('insights', (tester, shot) async {
      await tap(tester, find.byTooltip('Insights'));
      await shot.save();
    });
    money('ledger', (tester, shot) async {
      await tap(tester, find.byTooltip('Ledger'));
      await shot.save();
      await tester.drag(find.byType(CustomScrollView), const Offset(0, -330));
      await tester.pumpAndSettle();
      await shot.save('-down');
      await tap(tester, find.byTooltip('Filter the ledger'));
      await _tapText(tester, 'Not counted yet');
      await shot.save('-sheet');
      await tap(tester, find.byType(FilledButton));
      await shot.save('-waiting');
    });
    money('one', (tester, shot) async {
      await tap(tester, find.byTooltip('Ledger'));
      await shot.save();
    }, several: false);
    money(
      'review',
      (tester, shot) async {
        await shot.save();
        await _tapText(tester, 'Add cost');
        await shot.save('-asked');
      },
      home: (model) => ReviewPage(viewModel: model),
      several: false,
    );
    money('entry', (tester, shot) async {
      await shot.save();
      await _tapText(tester, 'Add cost');
      await shot.save('-cost');
      await tester.enterText(find.byType(TextField), '56000');
      await tester.pumpAndSettle();
      await shot.save('-far');
      await tester.enterText(find.byType(TextField), '5600');
      await tester.pumpAndSettle();
      await shot.save('-typed');
      await tap(tester, find.textContaining('Count PKR'));
      await shot.save('-answered');
    }, home: (model) => entry(model, (it) => it.id == waiting(model).id));
    money(
      'exchange',
      (tester, shot) async => shot.save(),
      home: (model) =>
          entry(model, (it) => it.between != null && !it.uncounted),
    );
    money('loan', (tester, shot) async {
      await shot.save();
      await _tapText(tester, 'Open the loan');
      await shot.save('-sheet');
    }, home: (model) => entry(model, (it) => it.debtId != null));
    money(
      'account',
      (tester, shot) async => shot.save(),
      home: (model) => account(model, 'Northbank Current'),
    );
    money(
      'account-usd',
      (tester, shot) async => shot.save(),
      home: (model) => account(model, 'PocketPay'),
    );
    money('subscriptions', (tester, shot) async {
      await shot.save();
      await tester.drag(find.byType(ListView), const Offset(0, -420));
      await tester.pumpAndSettle();
      await shot.save('-down');
      await _tapText(tester, 'OpenAI');
      await shot.save('-page');
      await tester.scrollUntilVisible(
        find.text('Manual'),
        100,
        scrollable: find.byType(Scrollable).last,
      );
      await _tapText(tester, 'Manual');
      await shot.save('-manual');
      // Android says no, so the second is what a refusal looks like.
      final messenger = tester.binding.defaultBinaryMessenger;
      const channel = ReminderBridge.channel;
      messenger.setMockMethodCallHandler(channel, (_) async => false);
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      await tester.ensureVisible(find.byType(Switch));
      await tester.pumpAndSettle();
      await shot.save('-reminder');
      await tap(tester, find.byType(Switch));
      await tester.ensureVisible(find.text('Turn them on in settings'));
      await tester.pumpAndSettle();
      await shot.save('-refused');
    }, home: (model) => SubscriptionsScreen(viewModel: model));
    money('add', (tester, shot) async {
      await tap(tester, find.byTooltip('Record something by hand'));
      await tester.enterText(find.byType(TextField).first, '28000');
      await _tapText(tester, 'Transfer');
      await _tapText(tester, 'Choose');
      await shot.save('-to');
      await _tapText(tester, 'PocketPay');
      await shot.save();
    });
  }

  // The tops of Home and the Ledger, with one currency and with three.
  for (final several in [true, false]) {
    shot(
      'tops-${several ? 'three' : 'one'}',
      (tester, shot) async {
        Future<void> turn(String home, String to) async {
          final said = find.bySemanticsLabel(RegExp(home));
          final switched = find.text(to);
          await tap(tester, said.evaluate().isNotEmpty ? said : switched);
        }

        await shot.save('-home');
        if (several) {
          await turn('Shows dollars on Home', 'USD');
          await shot.save('-home-usd');
        }
        await tester.drag(find.byType(CustomScrollView), const Offset(0, -900));
        await tester.pumpAndSettle();
        await shot.save('-home-foot');
        await tap(tester, find.byTooltip('Ledger'));
        await shot.save('-ledger');
        if (several && find.text('USD').evaluate().isNotEmpty) {
          await turn('^US dollars', 'USD');
          await shot.save('-ledger-usd');
        }
        await tap(tester, find.byTooltip('Previous month'));
        await tap(tester, find.byTooltip('Previous month'));
        await tap(tester, find.byTooltip('Previous month'));
        await shot.save('-ledger-empty');
        await tap(tester, find.bySemanticsLabel(RegExp('^Showing ')));
        await tap(tester, find.text('All months'));
        await shot.save('-ledger-all');
        await tap(tester, find.byTooltip('Search the ledger'));
        await tester.enterText(find.byType(TextField), 'o');
        await tester.pumpAndSettle();
        await shot.save('-ledger-search');
      },
      size: const Size(411, 923),
      fresh: (ledger) => _currencies(ledger, several: several),
    );
  }

  shot('entry-loan', (tester, shot) async {
    await shot.save();
    await _tapText(tester, 'Open the loan');
    await shot.save('-sheet');
    await tap(tester, find.text('Record cash coming back'));
    await tester.enterText(find.byType(TextField), '6000');
    await tester.pumpAndSettle();
    await shot.save('-cash');
    await tap(tester, find.text('Record it'));
    await shot.save('-part');
  }, home: _entry('To Hamza'));

  shot(
    'entry-repaid',
    (tester, shot) async {
      await shot.save();
      await _tapText(tester, 'Record it against this loan');
      await shot.save('-sheet');
      await tap(tester, find.text('Record it'));
      await shot.save('-done');
    },
    seed: (ledger) => ledger.addManualTransaction(
      kind: domain.TransactionKind.income,
      amountMinor: 1000000,
      occurredAt: DateTime.now(),
      accountId: ledger.snapshot().accounts.first.id,
      description: 'From Hamza',
    ),
    home: _entry('From Hamza'),
  );

  shot('entry-lend', (tester, shot) async {
    await _tapText(tester, 'Whose money was this?');
    await _tapText(tester, 'I lent it out');
    await shot.save();
  }, home: _entry('Shell fuel'));

  shot(
    'entry-narrow',
    (tester, shot) async => shot.save(),
    width: 360,
    textScale: 2,
    home: _entry('Into the emergency fund'),
  );
  supportingShots();
}

/// Everything reached from somewhere else: Review, Settings, first run, the
/// lock, the guide.
void supportingShots() {
  for (final (suffix, scale, width) in const [
    ('', 1.0, 393.0),
    ('-narrow', 1.0, 360.0),
    ('-large', 2.0, 360.0),
  ]) {
    void still(
      String name,
      Widget Function(SpendWiseController) home, [
      Steps? steps,
    ]) => shot(
      '$name$suffix',
      steps ?? (tester, shot) async => shot.save(),
      home: home,
      textScale: scale,
      width: width,
    );

    still('asks', (_) => ReviewPage(viewModel: _Asking()), (
      tester,
      shot,
    ) async {
      await shot.save('-1');
      await tester.tap(find.text('Later'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 110));
      await shot.save('-2');
      await tester.pumpAndSettle();
      await tap(tester, find.text('Later'));
      await shot.save('-3');
      await tester.ensureVisible(find.text('No, ignore both'));
      await tap(tester, find.text('No, ignore both'));
      await shot.save('-4');
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      await tap(tester, find.byType(FilledButton));
      await tester.pump(const Duration(seconds: 2));
      await tester.pumpAndSettle();
      await tap(tester, find.byType(FilledButton));
      await shot.save('-5');
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      await shot.save('-6');
    });
    if (suffix.isEmpty) {
      still('asks-moves', (_) => ReviewPage(viewModel: _Asking()), (
        tester,
        shot,
      ) async {
        Future<void> roll(String name) async {
          for (var ms = 0; ms <= 640; ms += 16) {
            await tester.pump(const Duration(milliseconds: 16));
            if (ms % 96 != 0) continue;
            await shot.save('-$name-${'$ms'.padLeft(3, '0')}');
          }
          await tester.pumpAndSettle();
        }

        await tester.tap(find.text('Later'));
        await roll('later');
        await tester.tap(find.text('Later'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('No, ignore both'));
        await roll('drop');
        await tester.pump(const Duration(seconds: 5));
        await tester.pumpAndSettle();
        await tester.tap(find.byType(FilledButton).first);
        await roll('settle');
        await tester.pump(const Duration(seconds: 5));
      });
    }
    still('prefs', (model) => SettingsScreen(viewModel: model), (
      tester,
      shot,
    ) async {
      await shot.save('-1');
      await tester.drag(find.byType(Scrollable).first, const Offset(0, -3000));
      await tester.pumpAndSettle();
      await shot.save('-2');
    });
    still('looks', (model) => AppearanceScreen(viewModel: model));
    still('ground', (model) => BrightnessScreen(viewModel: model));
    still('palette', (model) => PaletteScreen(viewModel: model));
    still(
      'leather',
      (model) => WalletColourScreen(viewModel: model, savings: true),
    );
    still('period', (model) => HomePeriodScreen(viewModel: model));
    still('savings', (model) => HomeSavingsScreen(viewModel: model));
    still('categories', (model) => HomeCategoriesScreen(viewModel: model));
    still('export', (model) => ExportScreen(viewModel: model));
    // A committee: four months paid in, then all of it received.
    (SpendWiseController, TransactionViewData) committee({
      required bool joined,
    }) {
      final ledger = LocalLedger.openInMemoryForTests()..completeOnboarding();
      addTearDown(ledger.close);
      final bank = ledger.addAccount(
        name: 'Northbank',
        type: AccountType.bank,
        openingBalanceMinor: 30000000,
      );
      String add(domain.TransactionKind kind, int minor, int month) =>
          ledger.addManualTransaction(
            kind: kind,
            amountMinor: minor,
            occurredAt: DateTime(2026, month, 5, 10),
            accountId: bank,
            description: 'Office committee',
          );
      const out = domain.TransactionKind.expense;
      final debt = ledger.openDebt(
        transactionId: add(out, 1000000, 5),
        kind: DebtKind.lent,
        counterparty: 'Office committee',
      );
      for (var month = 6; month <= 8; month++) {
        ledger.joinDebt(
          debtId: debt.id,
          transactionId: add(out, 1000000, month),
        );
      }
      ledger.openDebt(
        transactionId: add(out, 450000, 7),
        kind: DebtKind.lent,
        counterparty: 'Sana',
      );
      final prize = add(domain.TransactionKind.income, 10000000, 8);
      if (joined) ledger.joinDebt(debtId: debt.id, transactionId: prize);
      final model = SpendWiseController.forTests(ledger);
      return (model, model.transactions.firstWhere((it) => it.id == prize));
    }

    still(
      'total',
      (_) {
        final (model, entry) = committee(joined: false);
        return TransactionDetailsScreen(viewModel: model, transaction: entry);
      },
      (tester, shot) async {
        await _tapText(tester, 'Whose money was this?');
        await _tapText(tester, 'I borrowed it');
        await shot.save('-1');
        // The page behind and the name field say the same words.
        await tester.tap(find.text('Office committee').at(1));
        await tester.pumpAndSettle();
        await shot.save('-2');
        await _tapText(tester, 'Add it to the total');
        await shot.save('-3');
        await _tapText(tester, 'Open the total');
        await shot.save('-4');
        await _tapText(tester, 'Join with another');
        await _tapText(tester, 'Sana');
        await shot.save('-5');
      },
    );
    for (final missed in [true, false]) {
      still(
        missed ? 'bank-gap' : 'bank-same',
        (_) {
          final ledger = LocalLedger.openInMemoryForTests()
            ..completeOnboarding();
          addTearDown(ledger.close);
          _alerts(ledger, missed: missed);
          final model = SpendWiseController.forTests(ledger);
          return AccountScreen(
            viewModel: model,
            account: model.accounts.firstWhere((it) => !it.isCash),
          );
        },
        (tester, shot) async {
          await shot.save('-1');
          if (!missed) return;
          await _tapText(tester, 'Add the missing 1,450');
          await shot.save('-2');
        },
      );
    }
    still('backup', (model) => BackupScreen(viewModel: model));
    still('restore', (_) => RestoreScreen(viewModel: FakeKeeper()), (
      tester,
      shot,
    ) async {
      await shot.save('-1');
      await _tapText(tester, 'Choose the file');
      await tester.enterText(find.byType(TextField), 'the password');
      await tester.pumpAndSettle();
      await shot.save('-2');
      await _tapText(tester, 'See what is inside');
      await shot.save('-3');
      await _tapText(tester, 'Bring it back');
      await shot.save('-4');
    });
    still('begin', (_) => OnboardingScreen(viewModel: FakeKeeper()));
    still('sources', (_) => SourceSelectionScreen(viewModel: _Asking()));
    still('accuracy', (model) => ParserHealthScreen(viewModel: model));
    still('report', (model) => ReportScreen(viewModel: model));
    still('erase', (model) => EraseScreen(viewModel: model), (
      tester,
      shot,
    ) async {
      await shot.save('-1');
      await tester.enterText(find.byType(TextField), 'ERASE');
      await tester.pump();
      await tap(tester, find.text('Erase everything'));
      await tester.pump(const Duration(seconds: 9));
      await tester.pumpAndSettle();
      await shot.save('-2');
    });
    still('applock', (_) => AppLockScreen(lock: _lock()));
    still('lock', (_) => LockScreen(lock: _lock()), (tester, shot) async {
      await tester.tap(find.text('4'));
      await tester.tap(find.text('8'));
      await tester.pumpAndSettle();
      await shot.save();
    });
    still('pin', (_) => const PinSetupScreen(title: 'Set a PIN'), (
      tester,
      shot,
    ) async {
      for (final digit in ['4', '8', '2', '1']) {
        await tester.tap(find.text(digit));
      }
      await tester.pumpAndSettle();
      await shot.save();
    });
    still('guide', (model) => HelpScreen(viewModel: model));
    for (final chapter in [
      'Reading an alert',
      'Home',
      'Review',
      'Fixing an entry',
      'Accounts',
      'Lent, borrowed and held',
      'Insights',
    ]) {
      still(
        'guide-${chapter.split(RegExp('[ ,]')).first.toLowerCase()}',
        (model) => HelpScreen(viewModel: model),
        (tester, shot) async {
          await tester.scrollUntilVisible(find.text(chapter), 100);
          await tap(tester, find.text(chapter));
          await shot.save('-1');
          await tester.drag(
            find.byType(Scrollable).first,
            const Offset(0, -640),
          );
          await tester.pumpAndSettle();
          await shot.save('-2');
        },
      );
    }
    still('tour', (model) => SpendWiseShell(viewModel: model), (
      tester,
      shot,
    ) async {
      walkthroughRequested.value++;
      tester.binding.scheduleFrame();
      await tester.pumpAndSettle();
      await shot.save('-1');
      await tap(tester, find.text('Next'));
      await tester.pump();
      await shot.save('-2');
      await tap(tester, find.text('Skip'));
    });
    for (final fresh in [true, false]) {
      still(
        fresh ? 'first' : 'first-done',
        (_) => OnboardingScreen(viewModel: _Asking(fresh: fresh)),
        (tester, shot) async {
          await shot.save('-1');
          for (var card = 2; card <= 5; card++) {
            final next = find.byKey(const ValueKey('onboarding-next'));
            await tester.tap(next);
            if (card == 3) {
              await tester.pump();
              await tester.pump(const Duration(milliseconds: 90));
              await shot.save('-between');
            }
            await tester.pumpAndSettle();
            await shot.save('-$card');
          }
        },
      );
    }
  }
}

AppLockController _lock() => AppLockController(
  preferences: MapLockPreferences({
    AppLockController.pinKey: PinHash.create('4821', iterations: 200).encode(),
    AppLockController.lengthKey: '4',
  }),
);

/// A ledger with three questions in it. [fresh] is one nobody has set up.
class _Asking extends LightModeFixture {
  _Asking({this.fresh = false});

  final bool fresh;
  final _answered = <String>{};
  bool _dropped = false;

  @override
  bool get notificationAccessGranted => !fresh;

  @override
  List<AccountViewData> get accounts => fresh ? const [] : super.accounts;

  @override
  List<SourceViewData> get sources => [
    for (final (i, name) in const [
      'Daily Current',
      'Messages',
      'Northbank',
      'Pocket Wallet',
      'Calendar',
      'Podcasts',
    ].indexed)
      SourceViewData(
        packageName: 'com.example.$i',
        label: name,
        enabled: i < (fresh ? 0 : 3),
      ),
  ];

  @override
  bool isSharedSource(String packageName) => packageName.endsWith('1');

  @override
  List<TransactionViewData> get transactions => [
    ...super.transactions,
    for (final (id, title, kind) in const [
      ('m1', 'To Sample Owner', TransactionKind.transfer),
      ('u1', 'Riverline Fuel', TransactionKind.expense),
      ('u2', 'Orchard Cafe', TransactionKind.expense),
      ('u3', 'Chenab Grocers', TransactionKind.expense),
      ('u4', 'Hill Pharmacy', TransactionKind.expense),
    ])
      TransactionViewData(
        id: id,
        title: title,
        subtitle: 'Daily Current',
        amount: const MoneyViewData(-245000),
        kind: kind,
        occurredAt: DateTime(2026, 9, 9),
        category: 'Groceries',
        accountId: 'bank',
        accountName: 'Daily Current',
        isReviewed: _answered.contains(id),
      ),
  ];

  @override
  List<ReviewViewData> get reviews => [
    if (!_dropped)
      const ReviewViewData(
        id: 'unparsed:com.example.3',
        reason: ReviewReason.parseFailed,
        title: '2 unread alerts from Pocket Wallet',
        description: 'Nothing here says which way the money went.',
        transactions: [],
      ),
  ];

  @override
  List<AlertViewData> get unroutedAlerts => [
    if (!_dropped)
      AlertViewData(
        id: 'a1',
        observedAt: DateTime(2026, 9, 8, 14, 20),
        title: 'Pocket Wallet',
        body: 'Rs 1,150.00 at HILL PHARMACY was processed. Ref 40921.',
        sourceLabel: 'Pocket Wallet',
        packageName: 'com.example.3',
        status: 'review',
      ),
  ];

  @override
  List<AlertViewData> alerts({
    String? packageName,
    bool onlyUnresolved = true,
  }) => unroutedAlerts;

  @override
  Map<String, String> unresolvedAlertStatuses(String? packageName) =>
      _dropped ? const {} : const {'a1': 'review', 'a2': 'error'};

  CategoryLesson? takeCategoryLesson() => null;

  @override
  Future<void> applyReviewDecision(ReviewDecision decision) async {
    _answered.addAll(decision.transactionIds);
    if (decision.kind == ReviewDecisionKind.dismissSource) _dropped = true;
    notifyListeners();
  }
}

/// A palette as it is met: a desk of every category it has a tone for and one
/// lap more, the words written in it, and the chip that stands on it.
class _Colours extends StatelessWidget {
  _Colours(SpendWisePalette palette) {
    SpendWiseColors.apply(palette);
  }

  static final _names = [
    'Groceries', 'Food & dining', 'Transport', 'Bills & utilities', //
    'Housing', 'Health', 'Shopping', 'Travel', 'Education', 'Gifts',
    'Subscriptions', 'Entertainment', 'Personal care', 'Other',
  ];

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: SingleChildScrollView(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ReviewChip(count: 3, onTap: () {}),
              for (final (word, tone) in [
                ('Kept 85,600', SpendWiseColors.keep),
                ('Gone 32,000', SpendWiseColors.spend),
                ('Moved 18,000', SpendWiseColors.mine),
              ])
                Text(word, style: SpendWiseType.amount.copyWith(color: tone)),
              const SizedBox(height: 16),
              MixingDesk(
                categories: [
                  for (final (i, name) in _names.indexed)
                    CategoryAnalytics(
                      category: name,
                      amountMinor: 2000000 - i * 130000,
                      fraction: (20 - i * 1.3) / 161.7,
                    ),
                ],
                tones: CategoryTones(known: _names),
                selected: null,
                onSelect: (_) {},
                currency: 'PKR',
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
