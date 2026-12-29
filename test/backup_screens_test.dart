import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:spendwise/app/spendwise_controller.dart';
import 'package:spendwise/app/theme.dart';
import 'package:spendwise/data/local_ledger.dart';
import 'package:spendwise/domain/domain.dart' show AccountType, TransactionKind;
import 'package:spendwise/features/settings/backup_screen.dart';
import 'package:spendwise/features/shell/spendwise_view_model.dart'
    hide TransactionKind;

import 'support/backup.dart';

void main() {
  Future<void> pump(
    WidgetTester tester,
    Widget screen, {
    double text = 1,
  }) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = text;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    await tester.pumpWidget(
      MaterialApp(
        key: UniqueKey(),
        theme: SpendWiseTheme.dark,
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute<void>(builder: (_) => screen),
              ),
              child: const Text('the app'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('the app'));
    await tester.pumpAndSettle();
  }

  Future<void> tapOn(WidgetTester tester, String label) async {
    // A field just typed in scrolls itself into view first.
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text(label));
    await tester.pumpAndSettle();
    await tester.tap(find.text(label));
    await tester.pumpAndSettle();
  }

  for (final text in [1.0, 2.0]) {
    testWidgets('a password is asked twice before anything is saved, at '
        '$text', (tester) async {
      final model = FakeKeeper(empty: false);
      await pump(tester, BackupScreen(viewModel: model), text: text);
      expect(find.text('I have a backup'), findsNothing);
      final fields = find.byType(TextField);

      await tester.enterText(fields.first, 'short');
      await tapOn(tester, 'Save the backup');
      expect(find.text('Use at least 8 characters.'), findsOneWidget);

      await tester.enterText(fields.first, 'long enough');
      await tester.enterText(fields.last, 'long enouhg');
      await tapOn(tester, 'Save the backup');
      expect(find.text('The two are not the same.'), findsOneWidget);
      expect(model.asked, isEmpty);
      expect(find.textContaining('nobody can open the file'), findsOneWidget);

      await tester.enterText(fields.last, 'long enough');
      await tapOn(tester, 'Save the backup');
      expect(model.asked, ['long enough']);
      expect(
        find.text('Backup saved and checked. 1,012 entries in it.'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('what is inside is shown before it is brought back, at $text', (
      tester,
    ) async {
      final model = FakeKeeper();
      await pump(tester, RestoreScreen(viewModel: model), text: text);
      await tapOn(tester, 'Choose the file');
      expect(find.text('spendwise-12-dec-2026.backup'), findsOneWidget);

      model.refusal = const BackupException(BackupProblem.wrongPassword);
      await tester.enterText(find.byType(TextField), 'a guess');
      await tester.pumpAndSettle();
      await tapOn(tester, 'See what is inside');
      expect(
        find.text('That is not the password for this backup.'),
        findsOneWidget,
      );

      model.refusal = null;
      await tapOn(tester, 'See what is inside');
      expect(find.text('1,012'), findsOneWidget);
      expect(model.restored, isFalse);
      await tapOn(tester, 'Bring it back');
      expect(model.restored, isTrue);

      expect(find.text('Everything is back.'), findsOneWidget);
      expect(find.text('Notification access'), findsOneWidget);
      expect(find.text('Off, so nothing is being read'), findsOneWidget);
      expect(find.text('None switched on'), findsOneWidget);
      await tapOn(tester, 'Open SpendWise');
      expect(find.text('the app'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  test('the row in Settings says when, and how far behind it is', () {
    final ledger = LocalLedger.openInMemoryForTests();
    addTearDown(ledger.close);
    final model = SpendWiseController.forTests(ledger);
    expect(backupState(model), 'Everything, in one locked file');
    final year = DateTime.now().year;
    model.setViewPreference(
      backupSavedAt,
      DateTime(year, 1, 1, 9).toUtc().toIso8601String(),
    );
    expect(backupState(model), 'Last saved 1 Jan, nothing new since');
    ledger.addManualTransaction(
      kind: TransactionKind.expense,
      amountMinor: 100,
      occurredAt: DateTime(year, 1, 1, 10),
      accountId: ledger.addAccount(name: 'Bank', type: AccountType.bank),
    );
    expect(
      backupState(SpendWiseController.forTests(ledger)),
      'Last saved 1 Jan, 1 entry ago',
    );
  });

  testWidgets('closing the picker is not a failure', (tester) async {
    final model = FakeKeeper()
      ..keeps = false
      ..file = null;
    await pump(tester, RestoreScreen(viewModel: model));
    await tapOn(tester, 'Choose the file');
    expect(find.text('Choose the file'), findsOneWidget);
    expect(find.textContaining('Could not'), findsNothing);
  });

  testWidgets('every refusal is one plain sentence', (tester) async {
    for (final problem in BackupProblem.values) {
      final model = FakeKeeper()..refusal = BackupException(problem);
      await pump(tester, RestoreScreen(viewModel: model));
      await tapOn(tester, 'Choose the file');
      expect(find.text(problem.sentence), findsOneWidget);
    }
  });

  testWidgets('accounts made here first are said to go', (tester) async {
    final model = FakeKeeper(
      accounts: const [
        AccountViewData(
          id: 'a',
          name: 'Everyday',
          type: 'Bank',
          balance: MoneyViewData(0),
        ),
      ],
    );
    await pump(tester, RestoreScreen(viewModel: model));
    await tapOn(tester, 'Choose the file');
    await tester.enterText(find.byType(TextField), 'the password');
    await tester.pumpAndSettle();
    await tapOn(tester, 'See what is inside');
    expect(find.textContaining('takes the place of'), findsOneWidget);
  });
}
