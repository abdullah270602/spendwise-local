import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:spendwise/app/spendwise_controller.dart';
import 'package:spendwise/app/theme.dart';
import 'package:spendwise/data/local_ledger.dart';
import 'package:spendwise/features/review/alert_card.dart';
import 'package:spendwise/features/review/review_inbox_screen.dart';

/// Review asks about an alert, so the alert is what it shows.
void main() {
  testWidgets('every word of it, one question, and it leaves when answered', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 740);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final ledger = LocalLedger.openInMemoryForTests()
      ..completeOnboarding()
      ..seedDemoData();
    addTearDown(ledger.close);
    const words = 'Rs. 780 paid at Corner Bookshop.';
    for (final (i, text) in const [
      words,
      'You received Rs. 6,000 from Sample Sender.',
    ].indexed) {
      ledger.ingestNotification({
        'notificationKey': 'ask-$i',
        'snapshotHash': 'ask-$i',
        'packageName': 'com.example.bank',
        'postedAt': DateTime(2031, 3, 4, 10, i).millisecondsSinceEpoch,
        'title': 'Payment',
        'text': text,
      });
    }
    final model = SpendWiseController.forTests(ledger);
    await tester.pumpWidget(
      MaterialApp(
        theme: SpendWiseTheme.dark,
        home: ReviewPage(viewModel: model),
      ),
    );
    await tester.pumpAndSettle();

    final shown = tester.widget<AlertCard>(find.byType(AlertCard)).sample;
    expect(find.text(shown.body, findRichText: true), findsOneWidget);
    expect(find.text('Are these payments?'), findsOneWidget);

    // Tapping it opens every one of them.
    await tester.tap(find.byType(AlertCard));
    await tester.pumpAndSettle();
    expect(find.text('2 alerts, verbatim'), findsOneWidget);
    expect(find.text(words, findRichText: true), findsWidgets);
    await tester.tapAt(const Offset(180, 30));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Drop all 2'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    // Still the same alert on its way out, whatever the ledger says by now.
    expect(
      tester.widget<AlertCard>(find.byType(AlertCard)).sample.body,
      shown.body,
    );
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(AlertCard), findsNothing);
    expect(find.text('2 alerts settled.'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
  });
}
