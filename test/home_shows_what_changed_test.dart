import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:spendwise/app/spendwise_controller.dart';
import 'package:spendwise/app/theme.dart';
import 'package:spendwise/data/local_ledger.dart';
import 'package:spendwise/domain/domain.dart';
import 'package:spendwise/features/dashboard/coins/coin_kit.dart';
import 'package:spendwise/features/dashboard/coins/home_coins.dart';
import 'package:spendwise/features/dashboard/dashboard_screen.dart';

import 'support/foreign.dart';

/// Home opens on how it was left, and shows only what has happened since.
void main() {
  setUpAll(loadLetters);

  const frame = Duration(milliseconds: 16);
  CoinTableState table(WidgetTester tester) =>
      tester.state<CoinTableState>(find.byType(CoinTable));
  String standing(WidgetTester tester) {
    final it = table(tester).standing;
    return '${it.left} ${it.gone}';
  }

  /// Android has closed the app and it is opened again: the same ledger, and
  /// nothing else of it.
  Future<SpendWiseController> opened(
    WidgetTester tester,
    LocalLedger ledger, {
    bool still = false,
  }) async {
    tester.view.physicalSize = const Size(360, 740);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.runAsync(() async {
      CoinShaders.load();
      while (CoinShaders.ready.value == null) {
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
    });
    await tester.pumpWidget(const SizedBox());
    final model = SpendWiseController.forTests(ledger);
    addTearDown(model.dispose);
    await tester.pumpWidget(
      MaterialApp(
        theme: SpendWiseTheme.dark,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(disableAnimations: still),
          child: child!,
        ),
        home: Scaffold(
          body: ListenableBuilder(
            listenable: model,
            builder: (_, _) => DashboardScreen(
              viewModel: model,
              onSeeLedger: () {},
              onOpenAccounts: () {},
            ),
          ),
        ),
      ),
    );
    return model;
  }

  final today = DateTime.now();
  final first = DateTime(today.year, today.month);

  /// 1,000 in and 200 out: sixteen coins left and four gone.
  ({LocalLedger ledger, String bank, String? wallet}) month({
    bool wallet = false,
  }) {
    final it = purse(wallet: wallet);
    it.ledger.completeOnboarding();
    it.ledger.setViewPreference('tour_seen', 'true');
    charge(
      it.ledger,
      it.bank,
      100000,
      currency: 'PKR',
      at: first,
      kind: TransactionKind.income,
    );
    charge(it.ledger, it.bank, 20000, currency: 'PKR', at: first);
    return it;
  }

  void pay(LocalLedger ledger, String bank, int minor) =>
      charge(ledger, bank, minor, currency: 'PKR', at: first);

  testWidgets('the first look pours, and the next begins where it was left', (
    tester,
  ) async {
    final (:ledger, :bank, wallet: _) = month();
    await opened(tester, ledger);
    await tester.pump(frame);
    expect(standing(tester), '0 0', reason: 'an empty table');
    await tester.pumpAndSettle();
    expect(standing(tester), '16 4');

    // Nothing has happened: nothing moves, but the light.
    await opened(tester, ledger);
    for (var i = 0; i < 80; i++) {
      expect(standing(tester), '16 4');
      expect(find.text('800'), findsOneWidget);
      expect(table(tester).motion.flying, 0);
      await tester.pump(frame);
    }
    await tester.pumpAndSettle();

    // Two payments came while it was closed.
    pay(ledger, bank, 10000);
    pay(ledger, bank, 5000);
    await opened(tester, ledger);
    for (var i = 0; i < 25; i++) {
      expect(standing(tester), '16 4');
      expect(find.text('800'), findsOneWidget, reason: 'as it was left');
      await tester.pump(frame);
    }
    final said = <int>[];
    for (var i = 0; i < 90; i++) {
      await tester.pump(frame);
      final figure = tester
          .widgetList<Text>(find.byType(Text))
          .map((it) => it.data)
          .firstWhere((it) => it != null && RegExp(r'^\d{3}$').hasMatch(it))!;
      said.add(int.parse(figure));
      final now = table(tester);
      expect(
        now.standing.left + now.standing.gone + now.motion.flying,
        20,
        reason: 'no coin comes from nowhere',
      );
    }
    expect(said.toSet().length, greaterThan(10), reason: 'it counts');
    expect(said, orderedEquals([...said]..sort((a, b) => b.compareTo(a))));
    expect(said.last, 650);
    await tester.pumpAndSettle();
    expect(standing(tester), '13 7');
  });

  testWidgets('a deletion and an edit come back the way they went', (
    tester,
  ) async {
    final (:ledger, :bank, wallet: _) = month();
    pay(ledger, bank, 30000);
    await opened(tester, ledger);
    await tester.pumpAndSettle();
    expect(standing(tester), '10 10');

    final last = ledger.snapshot().transactions.firstWhere(
      (it) => it.amount.minorUnits.abs() == 30000,
    );
    ledger.deleteTransaction(last.id);
    await opened(tester, ledger);
    expect(standing(tester), '10 10');
    expect(find.text('500'), findsWidgets);
    await tester.pumpAndSettle();
    expect(standing(tester), '16 4');
    expect(find.text('800'), findsOneWidget);
  });

  testWidgets('the last of it deleted still has its name until it moves', (
    tester,
  ) async {
    final (:ledger, bank: _, wallet: _) = month();
    await opened(tester, ledger);
    await tester.pumpAndSettle();
    final spent = ledger.snapshot().transactions.firstWhere(
      (it) => it.amount.minorUnits.abs() == 20000,
    );
    ledger.deleteTransaction(spent.id);
    await opened(tester, ledger);
    expect(find.text('200'), findsOneWidget);
    expect(find.text('Nothing gone'), findsNothing);
    await tester.pumpAndSettle();
    expect(find.text('Nothing gone'), findsOneWidget);
    expect(standing(tester), '20 0');
  });

  testWidgets('one that is less than a coin moves the figures alone', (
    tester,
  ) async {
    final (:ledger, :bank, wallet: _) = month();
    await opened(tester, ledger);
    await tester.pumpAndSettle();
    pay(ledger, bank, 500);
    await opened(tester, ledger);
    expect(find.text('800'), findsOneWidget);
    for (var i = 0; i < 100; i++) {
      await tester.pump(frame);
      expect(standing(tester), '16 4');
    }
    expect(find.text('795'), findsOneWidget);
    await tester.pumpAndSettle();
  });

  testWidgets('what arrives while it opens does not wait for the light', (
    tester,
  ) async {
    final (:ledger, :bank, wallet: _) = month();
    await opened(tester, ledger);
    await tester.pumpAndSettle();
    final model = await opened(tester, ledger);
    await tester.pump(const Duration(milliseconds: 300));
    pay(ledger, bank, 10000);
    await model.setOwnNames(const []);
    var ms = 0;
    while (table(tester).motion.flying == 0 && ms < 2000) {
      await tester.pump(frame);
      ms += 16;
    }
    expect(ms, lessThan(700));
    await tester.pumpAndSettle();
    expect(standing(tester), '14 6');
    expect(find.text('700'), findsOneWidget);
  });

  testWidgets('half told is told again, and hidden at rest is kept', (
    tester,
  ) async {
    final (:ledger, :bank, wallet: _) = month();
    await opened(tester, ledger);
    await tester.pump(const Duration(milliseconds: 200));
    await opened(tester, ledger);
    await tester.pump(frame);
    expect(standing(tester), '0 0', reason: 'it was never seen');
    await tester.pumpAndSettle();

    pay(ledger, bank, 10000);
    await opened(tester, ledger);
    await tester.pump(const Duration(milliseconds: 100));
    for (final state in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
    expect(ledger.viewPreference('home_stood_PKR'), contains('80000'));
    for (final state in [
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
    await tester.pumpAndSettle();
    expect(ledger.viewPreference('home_stood_PKR'), contains('70000'));
  });

  testWidgets('it is kept without telling anybody', (tester) async {
    final (:ledger, bank: _, wallet: _) = month();
    final model = await opened(tester, ledger);
    var told = 0;
    model.addListener(() => told++);
    await tester.pumpAndSettle();
    expect(told, 0);
    expect(jsonDecode(ledger.viewPreference('home_stood_PKR')!), isA<List>());
  });

  testWidgets('another month, or a word it cannot read, pours', (tester) async {
    final (:ledger, bank: _, wallet: _) = month();
    await opened(tester, ledger);
    await tester.pumpAndSettle();
    final kept = ledger.viewPreference('home_stood_PKR')!;
    final day = first.toIso8601String().substring(0, 10);
    for (final words in [
      kept.replaceAll(day, '2019-01-01'),
      'not json',
      '[]',
      '["month $day",[1,2],[3],0]',
      kept.replaceAll('[20,16', '[20,-16'),
      kept.replaceAll('[20,16', '[20,16000'),
    ]) {
      expect(words, isNot(kept));
      await tester.pumpWidget(const SizedBox());
      ledger.setViewPreference('home_stood_PKR', words);
      await opened(tester, ledger);
      await tester.pump(frame);
      expect(standing(tester), '0 0', reason: words);
      expect(find.text('800'), findsOneWidget, reason: words);
      await tester.pumpAndSettle();
      expect(standing(tester), '16 4', reason: words);
      expect(ledger.viewPreference('home_stood_PKR'), kept);
    }
  });

  testWidgets('each currency has its own, and either may lead', (tester) async {
    final (:ledger, :bank, :wallet) = month(wallet: true);
    charge(ledger, wallet!, 90000, at: first, kind: TransactionKind.income);
    charge(ledger, wallet, 45000, at: first);
    await opened(tester, ledger);
    await tester.pumpAndSettle();
    expect(standing(tester), '16 4');
    expect(ledger.viewPreference('home_stood_USD'), isNull);

    ledger.setViewPreference('home_currency', 'USD');
    await opened(tester, ledger);
    await tester.pump(frame);
    expect(standing(tester), '0 0', reason: 'dollars were never looked at');
    await tester.pumpAndSettle();
    expect(standing(tester), '10 10');

    // Rupees go on from where rupees were.
    pay(ledger, bank, 10000);
    ledger.setViewPreference('home_currency', 'PKR');
    await opened(tester, ledger);
    expect(standing(tester), '16 4');
    await tester.pumpAndSettle();
    expect(standing(tester), '14 6');
    expect(ledger.viewPreference('home_stood_USD'), contains('45000'));
  });

  testWidgets('with nothing on it, what comes next comes to an empty table', (
    tester,
  ) async {
    final (:ledger, :bank, wallet: _) = month();
    await opened(tester, ledger);
    await tester.pumpAndSettle();
    for (final it in ledger.snapshot().transactions) {
      ledger.deleteTransaction(it.id);
    }
    await opened(tester, ledger);
    await tester.pumpAndSettle();
    expect(find.byType(CoinTable), findsNothing);
    expect(ledger.viewPreference('home_stood_PKR'), '');
    pay(ledger, bank, 100);
    await opened(tester, ledger);
    await tester.pump(frame);
    expect(standing(tester), '0 0');
    await tester.pumpAndSettle();
  });

  for (final lead in ['PKR', 'USD']) {
    testWidgets('after everything is erased, $lead begins with nothing', (
      tester,
    ) async {
      FlutterSecureStorage.setMockInitialValues({});
      const channel = MethodChannel('com.spendwise.app/notifications');
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (_) async => null);
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

      final old = month(wallet: true);
      charge(
        old.ledger,
        old.wallet!,
        90000,
        at: first,
        kind: TransactionKind.income,
      );
      final next = purse(wallet: true);
      final model = SpendWiseController.forTests(
        old.ledger,
        reopen: () async => next.ledger,
      );
      addTearDown(model.dispose);
      // The shell gives way to the first run as the app itself does it.
      Widget app() => MaterialApp(
        theme: SpendWiseTheme.dark,
        home: Scaffold(
          body: ListenableBuilder(
            listenable: model,
            builder: (_, _) => model.onboardingComplete
                ? DashboardScreen(
                    viewModel: model,
                    onSeeLedger: () {},
                    onOpenAccounts: () {},
                  )
                : const Text('Welcome'),
          ),
        ),
      );
      await opened(tester, month().ledger);
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(app());
      await tester.pumpAndSettle();
      await tester.tap(find.bySemanticsLabel(RegExp('Shows dollars on Home')));
      await tester.pumpAndSettle();
      for (final currency in ['PKR', 'USD']) {
        expect(old.ledger.viewPreference('home_stood_$currency'), isNotNull);
      }

      await tester.runAsync(model.eraseAllData);
      await tester.pumpAndSettle();
      expect(find.text('Welcome'), findsOneWidget);
      void nothingKept() {
        for (final currency in ['PKR', 'USD']) {
          expect(next.ledger.viewPreference('home_stood_$currency'), isNull);
        }
      }

      nothingKept();
      next.ledger.setViewPreference('home_currency', lead);
      charge(
        next.ledger,
        lead == 'PKR' ? next.bank : next.wallet!,
        70000,
        currency: lead,
        at: first,
        kind: TransactionKind.income,
      );
      await model.completeOnboarding();
      await tester.pump();
      nothingKept();
      await tester.pump(frame);
      expect(standing(tester), '0 0', reason: 'an empty table');
      expect(find.textContaining('700'), findsWidgets);
      await tester.pumpAndSettle();
      expect(standing(tester), '20 0');
      expect(
        next.ledger.viewPreference('home_stood_$lead'),
        contains('[70000,0,70000,0,0]'),
      );
    });
  }

  testWidgets('another ledger under the same Home does not go on from it', (
    tester,
  ) async {
    FlutterSecureStorage.setMockInitialValues({});
    const channel = MethodChannel('com.spendwise.app/notifications');
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (_) async => null);
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    // As a backup would be: complete, with a memory of its own or without.
    final brought = month();
    pay(brought.ledger, brought.bank, 30000);
    final model = SpendWiseController.forTests(
      month().ledger,
      reopen: () async => brought.ledger,
    );
    addTearDown(model.dispose);
    await opened(tester, month().ledger);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ListenableBuilder(
            listenable: model,
            builder: (_, _) => DashboardScreen(
              viewModel: model,
              onSeeLedger: () {},
              onOpenAccounts: () {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(standing(tester), '16 4');
    await tester.runAsync(model.eraseAllData);
    await tester.pump();
    expect(brought.ledger.viewPreference('home_stood_PKR'), isNull);
    await tester.pump(frame);
    expect(standing(tester), '0 0');
    await tester.pumpAndSettle();
    expect(standing(tester), '10 10');
  });

  testWidgets('less motion says the answer at once', (tester) async {
    final (:ledger, :bank, wallet: _) = month();
    await opened(tester, ledger, still: true);
    await tester.pumpAndSettle();
    pay(ledger, bank, 10000);
    await opened(tester, ledger, still: true);
    expect(find.text('700'), findsOneWidget);
    expect(standing(tester), '14 6');
    await tester.pumpAndSettle();
    expect(ledger.viewPreference('home_stood_PKR'), contains('70000'));
  });
}
