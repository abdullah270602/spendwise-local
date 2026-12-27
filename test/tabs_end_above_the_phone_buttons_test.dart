import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:spendwise/app/spendwise_controller.dart';
import 'package:spendwise/app/theme.dart';
import 'package:spendwise/data/local_ledger.dart';
import 'package:spendwise/features/accounts/wallet/leather.dart';
import 'package:spendwise/features/shell/spendwise_shell.dart';

/// A phone with three buttons along its foot takes 48 points the floating bar
/// then stands on. What a tab has to say must still end above that bar.
void main() {
  testWidgets('the wallet the cards came out of is never behind the bar', (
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
    await tester.tap(find.byTooltip('Accounts'));
    await tester.pumpAndSettle();
    final bar = tester.getRect(find.byTooltip('Insights')).top - 16;
    await tester.tap(find.byTooltip('Take cards out'));
    await tester.pumpAndSettle();
    // Its notch and snap are clear of the bar, and that much can be touched.
    final leather = find.byWidgetPredicate(
      (widget) => widget is CustomPaint && widget.painter is WalletFront,
    );
    expect(tester.getTopLeft(leather.first).dy + 60, lessThan(bar));
  });
}
