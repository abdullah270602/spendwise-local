// Orbit in the cases the shared shots do not reach, all of it invented.
//
//   flutter test tool/look_orbit.dart --name "orbit "
import 'package:flutter_test/flutter_test.dart';
import 'package:spendwise/data/local_ledger.dart';
import 'package:spendwise/domain/domain.dart' as domain;
import 'package:spendwise/features/shell/spendwise_shell.dart';
import 'package:spendwise/features/shell/spendwise_view_model.dart';

import 'shots.dart' as shots;

Future<void> _look(WidgetTester tester, String screen) async {
  if (screen == 'accounts') {
    await shots.tap(tester, find.text('Accounts'));
  }
  tester
      .widget<SpendWiseShell>(find.byType(SpendWiseShell))
      .viewModel
      .uiSetViewPreference('look_$screen', 'orbit');
  await tester.pumpAndSettle();
}

void _spend(
  LocalLedger ledger,
  int rupees,
  int daysAgo, {
  bool income = false,
}) {
  final now = DateTime.now();
  ledger.addManualTransaction(
    kind: income
        ? domain.TransactionKind.income
        : domain.TransactionKind.expense,
    amountMinor: rupees * 100,
    occurredAt: DateTime(now.year, now.month, now.day - daysAgo, 9),
    accountId: ledger.snapshot().accounts.first.id,
    description: 'Invented',
    categoryId: income ? 'income' : 'food',
  );
}

void Function(LocalLedger) _accounts(List<(String, int, bool)> rows) =>
    (ledger) {
      for (final (name, rupees, savings) in rows) {
        ledger.addAccount(
          name: name,
          type: savings ? domain.AccountType.savings : domain.AccountType.bank,
          accountSuffix: '4821',
          openingBalanceMinor: rupees * 100,
        );
      }
    };

void main() {
  shots.main();

  shots.shot('orbit home', (tester, shot) async {
    await _look(tester, 'home');
    final finger = await tester.startGesture(const Offset(120, 420));
    for (var i = 0; i < 12; i++) {
      await finger.moveBy(const Offset(16.5, 0));
      await tester.pump(const Duration(milliseconds: 40));
    }
    await shot.save('-drag');
    await tester.pump(const Duration(milliseconds: 600));
    await finger.up();
    for (var i = 1; i <= 4; i++) {
      await tester.pump(const Duration(milliseconds: 110));
      await shot.save('-back$i');
    }
    await tester.pumpAndSettle();
    await tester.flingFrom(const Offset(120, 420), const Offset(120, 0), 1500);
    await tester.pumpAndSettle();
    await shot.save('-flung');
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
  });

  void home(
    String name, {
    Map<String, String> prefs = const {},
    void Function(LocalLedger)? fresh,
  }) => shots.shot(
    'orbit home $name',
    (tester, shot) async {
      await _look(tester, 'home');
      await shot.save();
    },
    fresh: fresh,
    seed: (ledger) => prefs.forEach(ledger.setViewPreference),
  );

  home('divided', prefs: {'home_savings': 'divided'});
  void recent(LocalLedger ledger) {
    _accounts([('Meezan Current', 40000, false)])(ledger);
    _spend(ledger, 60000, 5, income: true);
    _spend(ledger, 15000, 3);
    _spend(ledger, 9000, 2);
    _spend(ledger, 12000, 0);
  }

  final today = DateTime.now().day;
  home('week', prefs: {'home_period': 'd7'}, fresh: recent);
  home(
    'one day',
    prefs: {
      'home_period': HomePeriod(
        kind: HomePeriodKind.dayRange,
        startDay: today,
        endDay: today,
      ).encode(),
    },
    fresh: recent,
  );
  home(
    'short',
    fresh: (ledger) {
      _accounts([('Meezan Current', 40000, false)])(ledger);
      _spend(ledger, 60000, 18, income: true);
      _spend(ledger, 35000, 14);
      _spend(ledger, 45000, 9);
      _spend(ledger, 22000, 3);
    },
  );
  home(
    'nothing in',
    fresh: (ledger) {
      _accounts([('Meezan Current', 40000, false)])(ledger);
      _spend(ledger, 3500, 14);
      _spend(ledger, 4500, 3);
    },
  );

  void accounts(
    String name,
    List<(String, int, bool)> rows, {
    double textScale = 1,
  }) => shots.shot(
    'orbit accounts $name',
    (tester, shot) async {
      await _look(tester, 'accounts');
      await shot.save();
      await tester.drag(
        find.text('Available to spend').hitTestable(),
        const Offset(0, -260),
      );
      await tester.pump(const Duration(milliseconds: 16));
      await shot.save('-scrolled');
      await tester.pumpAndSettle();
    },
    fresh: _accounts(rows),
    textScale: textScale,
  );

  shots.shot('orbit accounts opening', (tester, shot) async {
    await _look(tester, 'accounts');
    final thumb = await tester.startGesture(const Offset(200, 300));
    await tester.pump(const Duration(milliseconds: 150));
    await tester.pump(const Duration(milliseconds: 200));
    await shot.save('-pressed');
    await thumb.up();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 90));
    await shot.save();
    await tester.pumpAndSettle();
  });

  accounts('one', [('Meezan Current', 84000, false)]);
  accounts('twelve', [
    ('Meezan Current', 173000, false),
    ('UBL Salary', 96000, false),
    ('SadaPay', 41500, false),
    ('NayaPay', 24500, false),
    ('Easypaisa', 8200, false),
    ('JazzCash', 4000, false),
    ('A very long account name that will not fit', 1200, false),
    ('Credit card', -32000, false),
    ('Emergency Fund', 250000, true),
    ('Hajj Fund', 86500, true),
    ('Car', 30000, true),
  ]);
}
