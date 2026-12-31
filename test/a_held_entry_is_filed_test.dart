import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:spendwise/app/spendwise_controller.dart';
import 'package:spendwise/app/theme.dart';
import 'package:spendwise/core/debt_kind.dart';
import 'package:spendwise/data/local_ledger.dart';
import 'package:spendwise/domain/domain.dart' as domain;
import 'package:spendwise/features/shell/spendwise_shell.dart';
import 'package:spendwise/features/shell/spendwise_view_model.dart';
import 'package:spendwise/features/transactions/filing.dart';
import 'package:spendwise/features/transactions/transaction_details_screen.dart';

/// Holding an entry on the Ledger changes its category, and choosing several
/// changes them together. Every name and figure is invented.
void main() {
  late LocalLedger ledger;
  late SpendWiseController model;
  late String bank, purse;
  var minute = 0;

  String add(
    String name, {
    String? category = 'groceries',
    domain.TransactionKind kind = domain.TransactionKind.expense,
    String? to,
    String currency = 'PKR',
  }) => ledger.addManualTransaction(
    kind: kind,
    amountMinor: 280000,
    currency: currency,
    // The first added stands first.
    occurredAt: DateTime.now().subtract(Duration(minutes: minute++)),
    accountId: bank,
    toAccountId: to,
    description: name,
    categoryId: category,
  );

  String of(String id) =>
      model.transactions.firstWhere((it) => it.id == id).category;

  setUp(() {
    minute = 0;
    ledger = LocalLedger.openInMemoryForTests()..completeOnboarding();
    bank = ledger.addAccount(
      name: 'Everyday',
      type: domain.AccountType.bank,
      openingBalanceMinor: 10000000,
    );
    purse = ledger.addAccount(
      name: 'Purse',
      type: domain.AccountType.bank,
      openingBalanceMinor: 0,
    );
  });
  tearDown(() => ledger.close());

  Future<void> open(
    WidgetTester tester, {
    double text = 1,
    bool still = false,
  }) async {
    tester.view.physicalSize = const Size(360, 740);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = text;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    model = SpendWiseController.forTests(ledger)
      ..setViewPreference('tour_seen', 'true')
      ..setViewPreference('ledger_span', 'all');
    await tester.pumpWidget(
      MaterialApp(
        theme: SpendWiseTheme.dark,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(disableAnimations: still),
          child: child!,
        ),
        home: SpendWiseShell(viewModel: model),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Ledger'));
    await tester.pumpAndSettle();
  }

  Future<void> hold(WidgetTester tester, String name) async {
    await tester.longPress(find.text(name).first);
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, Finder what) async {
    await tester.tap(what, warnIfMissed: false);
    await tester.pumpAndSettle();
  }

  Finder tile(String name) => find.bySemanticsLabel(RegExp('^$name(,|\$)'));

  testWidgets('held, touched, filed, and taken back', (tester) async {
    final lamp = add('Lamp House');
    await open(tester);
    await hold(tester, 'Lamp House');
    expect(find.text('−PKR\u00A02,800 · Groceries'), findsOneWidget);
    expect(find.byType(Switch), findsNothing, reason: 'there is only the one');
    await tap(tester, tile('Shopping'));
    expect(of(lamp), 'Shopping');
    expect(find.text('All categories'), findsNothing);
    expect(find.text('Filed under Shopping.'), findsOneWidget);
    await tap(tester, find.text('Undo'));
    expect(of(lamp), 'Groceries');
  });

  testWidgets('a tap still opens it', (tester) async {
    add('Lamp House');
    await open(tester);
    await tap(tester, find.text('Lamp House'));
    expect(find.byType(TransactionDetailsScreen), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    await hold(tester, 'Lamp House');
    expect(find.text('All categories'), findsOneWidget);
  });

  testWidgets('the categories stay where they are, whatever is filed', (
    tester,
  ) async {
    for (final (name, category) in [
      ('Lamp House', 'home'),
      ('Lamp House', 'home'),
      ('Bus Stop', 'travel'),
      ('Book Nook', 'education'),
    ]) {
      add(name, category: category);
    }
    await open(tester);
    await hold(tester, 'Book Nook');
    final before = {
      for (final name in ['Education', 'Home', 'Travel', 'Food & dining'])
        name: tester.getRect(tile(name).last),
    };
    await tap(tester, tile('Travel'));
    for (final next in ['Bus Stop', 'Lamp House']) {
      await hold(tester, next);
      for (final MapEntry(:key, :value) in before.entries) {
        expect(tester.getRect(tile(key).last), value, reason: '$key on $next');
      }
      await tap(tester, tile('Food & dining').last);
    }
  });

  testWidgets('where this payee went before comes first', (tester) async {
    add('Zed Mart', category: 'other');
    add('Zed Mart', category: 'insurance');
    await open(tester);
    await hold(tester, 'Zed Mart');
    expect(find.text('As before'), findsOneWidget);
    final place = tester.getTopLeft(find.text('As before')).dy;
    expect(place, lessThan(tester.getTopLeft(find.text('Shopping')).dy));
    await tap(tester, tile('Insurance').first);
    expect(model.transactions.map((it) => it.category).toSet(), {'Insurance'});
  });

  testWidgets('one of a shop, unless all of them are asked for', (
    tester,
  ) async {
    final ids = [for (var i = 0; i < 3; i++) add('Zed Mart')];
    await open(tester);
    await hold(tester, 'Zed Mart');
    expect(find.text('All 3 from Zed Mart, and new ones'), findsOneWidget);
    expect(tester.widget<Switch>(find.byType(Switch)).value, isFalse);
    await tap(tester, tile('Shopping'));
    expect(ids.map(of), ['Shopping', 'Groceries', 'Groceries']);
    expect(model.filesItself('Zed Mart'), isFalse);

    await hold(tester, 'Zed Mart');
    await tap(tester, find.byType(Switch));
    await tap(tester, tile('Transport'));
    expect(ids.map(of).toSet(), {'Transport'});
    expect(model.filesItself('Zed Mart'), isTrue);
    expect(
      find.text('3 filed under Transport. New ones from Zed Mart too.'),
      findsOneWidget,
    );
    await tap(tester, find.text('Undo'));
    expect(ids.map(of), ['Shopping', 'Groceries', 'Groceries']);
    expect(model.filesItself('Zed Mart'), isFalse);
  });

  testWidgets('a payee that files itself follows the one that is moved', (
    tester,
  ) async {
    final ids = [for (var i = 0; i < 3; i++) add('Zed Mart')];
    ledger.fileTransactions([ids.first], 'groceries', learn: true);
    await open(tester);
    await hold(tester, 'Zed Mart');
    expect(find.text('All 3 from Zed Mart'), findsOneWidget);
    await tap(tester, tile('Shopping'));
    expect(ids.map(of), ['Shopping', 'Groceries', 'Groceries']);
    expect(
      find.text('Filed under Shopping. New ones from Zed Mart too.'),
      findsOneWidget,
    );
    expect(model.filesItself('Zed Mart'), isTrue);
  });

  testWidgets('all of them go through the full list too', (tester) async {
    final ids = [for (var i = 0; i < 2; i++) add('Zed Mart')];
    await open(tester);
    await hold(tester, 'Zed Mart');
    await tap(tester, find.byType(Switch));
    await tap(tester, find.text('All categories'));
    expect(find.text('File it under'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'Insur');
    await tester.pumpAndSettle();
    await tap(tester, find.text('Insurance'));
    expect(ids.map(of).toSet(), {'Insurance'});
  });

  testWidgets('a loan and a move say why, and ask nothing', (tester) async {
    final lent = add('A Friend');
    ledger.openDebt(
      transactionId: lent,
      kind: DebtKind.lent,
      counterparty: 'A Friend',
    );
    add(
      'Top-up',
      kind: domain.TransactionKind.transfer,
      category: null,
      to: purse,
    );
    await open(tester);
    await hold(tester, 'A Friend');
    expect(find.textContaining('part of a loan'), findsOneWidget);
    expect(find.text('All categories'), findsNothing);
    await hold(tester, 'Top-up');
    expect(find.textContaining('A move between'), findsOneWidget);
    expect(find.text('All categories'), findsNothing);
  });

  testWidgets('money in is offered what money in can be', (tester) async {
    add('Pay day', kind: domain.TransactionKind.income, category: 'other');
    await open(tester);
    await hold(tester, 'Pay day');
    expect(tile('Income'), findsOneWidget);
    expect(find.text('Groceries'), findsNothing);
  });

  testWidgets('several are chosen, across the tabs, and filed', (tester) async {
    final a = add('Lamp House'), b = add('Bus Stop'), c = add('Book Nook');
    add('Pay day', kind: domain.TransactionKind.income, category: 'income');
    await open(tester);
    await hold(tester, 'Lamp House');
    await tap(tester, find.text('Choose more'));
    await tap(tester, find.text('Bus Stop'));
    expect(find.byType(TransactionDetailsScreen), findsNothing);
    await tap(tester, find.text('Pay day'));
    expect(find.text('2 chosen'), findsOneWidget);

    // Another tab has its own bar, and the marks are there on the way back.
    await tester.flingFrom(const Offset(200, 480), const Offset(-200, 0), 1200);
    await tester.pumpAndSettle();
    expect(find.text('2 chosen'), findsNothing);
    await tap(tester, find.byTooltip('Ledger'));
    expect(find.text('2 chosen'), findsOneWidget);

    await tap(tester, find.text('File under'));
    expect(find.text('2 entries'), findsOneWidget);
    expect(find.text('Choose more'), findsNothing);
    await tap(tester, tile('Shopping'));
    expect([a, b, c].map(of), ['Shopping', 'Shopping', 'Groceries']);
    expect(find.text('File under'), findsNothing);
    expect(find.text('2 filed under Shopping.'), findsOneWidget);
    await tap(tester, find.text('Undo'));
    expect([a, b, c].map(of).toSet(), {'Groceries'});
  });

  testWidgets('back leaves the choosing, then the search', (tester) async {
    add('Lamp House');
    await open(tester);
    await tap(tester, find.byTooltip('Search the ledger'));
    await tester.enterText(find.byType(TextField), 'lamp');
    await tester.pumpAndSettle();
    await hold(tester, 'Lamp House');
    await tap(tester, find.text('Choose more'));
    expect(find.text('1 chosen'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('1 chosen'), findsNothing);
    expect(find.byType(TextField), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsNothing);
  });

  testWidgets('one deleted while it was chosen is not counted', (tester) async {
    final gone = add('Lamp House');
    add('Bus Stop');
    await open(tester);
    await hold(tester, 'Bus Stop');
    await tap(tester, find.text('Choose more'));
    await tap(tester, find.text('Lamp House'));
    await model.deleteTransaction(gone);
    await tester.pumpAndSettle();
    expect(find.text('1 chosen'), findsOneWidget);
  });

  testWidgets('the figures ask what it cost, and can be held as well', (
    tester,
  ) async {
    add('Far Shop', currency: 'USD');
    await open(tester);
    await tester.longPress(find.text('Add cost'));
    await tester.pumpAndSettle();
    expect(find.text('All categories'), findsOneWidget);
    await tester.tapAt(const Offset(180, 20));
    await tester.pumpAndSettle();
    await tap(tester, find.text('Add cost'));
    expect(find.text('All categories'), findsNothing);
    expect(find.byType(BottomSheet), findsOneWidget);
  });

  testWidgets('a screen reader is offered it by name', (tester) async {
    final heard = tester.ensureSemantics();
    final lamp = add('Lamp House');
    await open(tester);
    final row = find.semantics.byLabel(RegExp('^Lamp House'));
    tester.semantics.customAction(
      row,
      const CustomSemanticsAction(label: 'Change category'),
    );
    await tester.pumpAndSettle();
    tester.semantics.tap(find.semantics.byLabel('Shopping'));
    await tester.pumpAndSettle();
    expect(of(lamp), 'Shopping');
    heard.dispose();
  });

  for (final still in [false, true]) {
    testWidgets('at twice the text size, still: $still', (tester) async {
      final lamp = add('Lamp House');
      add('Lamp House', category: 'insurance');
      await open(tester, text: 2, still: still);
      await hold(tester, 'Lamp House');
      expect(tester.takeException(), isNull);
      await tester.ensureVisible(find.text('Choose more'));
      await tap(tester, find.text('Choose more'));
      expect(tester.takeException(), isNull);
      await tap(tester, find.text('File under'));
      await tester.ensureVisible(find.text('Shopping'));
      await tap(tester, find.text('Shopping'));
      expect(of(lamp), 'Shopping');
    });
  }

  group('the most used', () {
    const categories = [
      CategoryViewData(id: 'food', name: 'Food', kind: 'expense'),
      CategoryViewData(id: 'income', name: 'Income', kind: 'income'),
      CategoryViewData(id: 'lent', name: 'Lent out', kind: 'both'),
      CategoryViewData(id: 'other', name: 'Other', kind: 'both'),
      CategoryViewData(id: 'transport', name: 'Transport', kind: 'expense'),
      CategoryViewData(id: 'x', name: 'Zoo', kind: 'expense', isSystem: false),
    ];
    TransactionViewData entry(String category, [int day = 1]) =>
        TransactionViewData(
          id: '$category$day',
          title: category,
          subtitle: '',
          amount: const MoneyViewData(-100),
          kind: TransactionKind.expense,
          occurredAt: DateTime(2026, 1, day),
          category: category,
          accountId: 'bank',
        );
    List<String> most(List<String> used, {int most = 2}) => mostUsedCategories(
      [for (final (day, it) in used.indexed) entry(it, day + 1)],
      categories,
      TransactionKind.expense,
      most: most,
    );

    test('a new ledger is offered the usual ones', () {
      expect(most([]), ['food', 'transport']);
    });

    test('its owner\'s own is among them once it is used', () {
      expect(most(['Zoo', 'Zoo', 'Transport']), ['transport', 'x']);
    });

    test('one overtaking another moves nothing', () {
      expect(
        most(['Zoo', 'Zoo', 'Transport']),
        most(['Zoo', 'Transport', 'Transport']),
      );
    });

    test('never what says nothing, or what is said elsewhere', () {
      expect(most(['Other', 'Other', 'Lent out'], most: 9), [
        'food',
        'transport',
        'x',
      ]);
    });

    test('an old habit is forgotten', () {
      final now = [
        for (var i = 0; i < 300; i++) entry('Zoo', i),
        for (var i = 300; i < 500; i++)
          entry(i.isEven ? 'Food' : 'Transport', i),
      ];
      expect(
        mostUsedCategories(now, categories, TransactionKind.expense, most: 2),
        ['food', 'transport'],
      );
    });
  });
}
