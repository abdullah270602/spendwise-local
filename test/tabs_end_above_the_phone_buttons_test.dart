import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:spendwise/app/spendwise_controller.dart';
import 'package:spendwise/app/theme.dart';
import 'package:spendwise/data/local_ledger.dart';
import 'package:spendwise/features/shell/spendwise_shell.dart';

/// A phone with three buttons along its foot takes 48 points the floating bar
/// then stands on. What a tab has to say must still end above that bar.
void main() {
  testWidgets('the way to put the cards back is never behind the bar', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(411, 923);
    tester.view.devicePixelRatio = 1;
    const buttons = FakeViewPadding(top: 52, bottom: 48);
    tester.view.padding = buttons;
    tester.view.viewPadding = buttons;
    addTearDown(tester.view.reset);
    final ledger = LocalLedger.openInMemoryForTests()
      ..completeOnboarding()
      ..seedDemoData();
    addTearDown(ledger.close);
    await tester.pumpWidget(
      MaterialApp(
        theme: SpendWiseTheme.dark,
        home: SpendWiseShell(viewModel: SpendWiseController.forTests(ledger)),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Accounts').last);
    await tester.pumpAndSettle();
    final bar = tester.getRect(find.text('Insights').last).top - 16;
    await tester.tap(find.text('Take cards out').first);
    await tester.pumpAndSettle();
    expect(
      tester.getRect(find.text('Put cards back').first).bottom,
      lessThan(bar),
    );
  });
}
