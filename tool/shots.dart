// Draws screens to build/shots/*.png, in both grounds, with the real fonts and
// the demo ledger. A way to look at the app without a phone:
//
//   flutter test tool/shots.dart
//   flutter test tool/shots.dart --plain-name home
// ignore_for_file: invalid_use_of_visible_for_testing_member
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:spendwise/app/ground.dart';
import 'package:spendwise/app/spendwise_controller.dart';
import 'package:spendwise/app/theme.dart';
import 'package:spendwise/data/local_ledger.dart';
import 'package:spendwise/features/insights/day_columns.dart';
import 'package:spendwise/domain/domain.dart' show AccountType;
import 'package:spendwise/domain/domain.dart' as domain;
import 'package:spendwise/features/review/review_inbox_screen.dart';
import 'package:spendwise/features/settings/appearance_screen.dart';
import 'package:spendwise/features/settings/settings_screen.dart';
import 'package:spendwise/features/shell/spendwise_shell.dart';
import 'package:spendwise/features/transactions/ledger_screen.dart';
import 'package:spendwise/features/transactions/ledger_summary.dart';
import 'package:spendwise/features/shell/spendwise_view_model.dart';
import 'package:spendwise/features/transactions/transaction_details_screen.dart';

typedef Steps = Future<void> Function(WidgetTester tester, Shot shot);

class Shot {
  Shot(this.tester, this.name);
  final WidgetTester tester;
  final String name;

  Future<void> save([String suffix = '']) => tester.runAsync(() async {
    final view = tester.renderObject<RenderRepaintBoundary>(
      find.byKey(const ValueKey('shot')),
    );
    final image = await view.toImage(pixelRatio: 2);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    File('build/shots/$name$suffix.png')
      ..createSync(recursive: true)
      ..writeAsBytesSync(bytes!.buffer.asUint8List());
  });
}

Future<void> _fonts() async {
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
}) {
  for (final ground in Ground.all) {
    testWidgets('$name ${ground.id}', (tester) async {
      tester.view.physicalSize = (size ?? Size(width, 852)) * 2;
      tester.view.devicePixelRatio = 2;
      tester.view.viewPadding = const FakeViewPadding(top: 70, bottom: 40);
      tester.view.padding = const FakeViewPadding(top: 70, bottom: 40);
      tester.platformDispatcher.textScaleFactorTestValue = textScale;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearAllTestValues);
      final ledger = LocalLedger.openInMemoryForTests()..completeOnboarding();
      addTearDown(ledger.close);
      fresh == null ? ledger.seedDemoData() : fresh(ledger);
      seed?.call(ledger);
      final model = SpendWiseController.forTests(ledger)
        ..setViewPreference('tour_seen', 'true');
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
      await tester.pumpAndSettle();
      await steps(
        tester,
        Shot(tester, '$name-${ground.isLight ? 'light' : 'dark'}'),
      );
    });
  }
}

Future<void> tap(WidgetTester tester, Finder finder) async {
  await tester.tap(finder.first);
  await tester.pumpAndSettle();
}

Future<void> _tapText(WidgetTester tester, String text) async {
  await tester.ensureVisible(find.text(text).first);
  await tester.pumpAndSettle();
  await tap(tester, find.text(text));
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
  setUpAll(_fonts);

  shot('home', (tester, shot) async => shot.save());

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

  shot('ledger', (tester, shot) async {
    await tap(tester, find.text('Ledger'));
    await shot.save();
  });

  shot('ledger-search', (tester, shot) async {
    await tap(tester, find.text('Ledger'));
    await tap(tester, find.byTooltip('Search the ledger'));
    await tester.enterText(find.byType(TextField), 'meezan');
    await tester.pumpAndSettle();
    await shot.save();
  });

  shot('ledger-filter', (tester, shot) async {
    await tap(tester, find.text('Ledger'));
    await tap(tester, find.byTooltip('Filter the ledger'));
    await tap(tester, find.text('Money out'));
    await tap(tester, find.widgetWithText(ChoiceChip, 'Groceries'));
    await shot.save('-sheet');
    await tap(tester, find.byType(FilledButton));
    await shot.save();
  });

  shot('ledger-months', (tester, shot) async {
    await tap(tester, find.text('Ledger'));
    await tap(tester, find.byTooltip('Previous month'));
    await shot.save('-before');
    await tap(tester, find.bySemanticsLabel(RegExp('^Showing ')));
    await shot.save();
  });

  shot('ledger-scrolled', (tester, shot) async {
    await tap(tester, find.text('Ledger'));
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

  shot('ledger-held', (tester, shot) async {
    await tap(tester, find.text('Ledger'));
    await tester.tapAt(
      tester.getTopLeft(find.byType(LedgerTrace)) + const Offset(60, 20),
    );
    await tester.pumpAndSettle();
    await shot.save();
  });

  shot(
    'ledger-large',
    (tester, shot) async {
      await tap(tester, find.text('Ledger'));
      await shot.save();
      await tap(tester, find.byTooltip('Record something by hand'));
      await shot.save('-add');
    },
    textScale: 2,
    size: const Size(360, 800),
  );

  shot('insights', (tester, shot) async {
    await tap(tester, find.text('Insights'));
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
      await tap(tester, find.text('Insights'));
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
  insights('week', prefs: {'insights_period': 'thisWeek'});
  insights('months', prefs: {'insights_period': 'months'});
  insights('changed', prefs: {'insights_change': 'amounts'});
  insights('dial', prefs: {'insights_share': 'chronograph'});
  insights('desk', prefs: {'insights_share': 'desk'});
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
        await tester.scrollUntilVisible(
          door,
          300,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        await tester.drag(find.byType(Scrollable).first, const Offset(0, -300));
        await tester.pumpAndSettle();
        await tap(tester, door);
        if (row != null) await tap(tester, find.text(row));
      },
    );
  }

  shot('accounts', (tester, shot) async {
    await tap(tester, find.text('Accounts'));
    await shot.save();
  });

  Future<void> openAccounts(WidgetTester tester) =>
      tap(tester, find.text('Accounts'));

  shot('plates-lifted', (tester, shot) async {
    await openAccounts(tester);
    await tester.tapAt(const Offset(196, 260));
    await tester.pumpAndSettle();
    await shot.save();
  });

  shot('plates-setting-down', (tester, shot) async {
    await tester.tap(find.text('Accounts'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 330));
    await shot.save();
    await tester.pumpAndSettle();
  });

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
    await tester.drag(find.byType(ListView), const Offset(0, -900));
    await tester.pumpAndSettle();
    await shot.save();
  });

  shot(
    'accounts-large',
    (tester, shot) async {
      await openAccounts(tester);
      await shot.save();
      await tap(tester, find.text('Meezan Current'));
      await shot.save('-page');
    },
    textScale: 2,
    width: 360,
  );

  shot('accounts-empty', (tester, shot) async {
    await openAccounts(tester);
    await shot.save();
  }, fresh: (_) {});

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

  shot('add', (tester, shot) async {
    await tap(tester, find.byTooltip('Record something by hand'));
    await shot.save();
    await tester.enterText(find.byType(TextField).first, '125000');
    await tap(tester, find.text('Transfer'));
    await tap(tester, find.text('Add transfer'));
    await shot.save('-refused');
    await tap(tester, find.text('Category'));
    await shot.save('-category');
  });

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
    await _tapText(tester, 'Where this came from');
    await _tapText(tester, 'How it was read');
    await tester.ensureVisible(find.text('Reader'));
    await tester.pumpAndSettle();
    await shot.save('-evidence');
  }, home: _unsure);

  shot(
    'entry-foreign',
    (tester, shot) async {
      await shot.save();
      await _tapText(tester, 'Enter what it cost in PKR');
      await shot.save('-cost');
    },
    seed: _foreign,
    home: _entry('Northwind Storage'),
  );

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
}
