import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:spendwise/features/shell/spendwise_view_model.dart';
import 'package:spendwise/features/transactions/entry_sheets.dart';
import 'package:spendwise/features/transactions/transaction_details_screen.dart';

/// The bar that would not leave.
///
/// Every change on an entry is kept at once and leaves a receipt with an
/// Undo on it. Flutter's `SnackBar` constructor reads
///
///     persist = persist ?? action != null;
///
/// so **a snack bar carrying an action never times out**: it waits for a tap
/// instead of the clock, and the `duration` beside it is ignored. One shipped
/// that way once and sat over the ledger after every correction until it was
/// dismissed by hand. `persist: false` is what these hold in place.
///
/// The other half is what the bar may carry. Whether a payee should file
/// itself is a decision, and it lives on the entry under the category it is
/// about, where nothing is counting down. The bar only ever offers the way
/// back from something already done.
void main() {
  Future<void> show(WidgetTester tester, SnackBar bar) async {
    late BuildContext anchor;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) {
              anchor = context;
              return const SizedBox.expand();
            },
          ),
        ),
      ),
    );
    ScaffoldMessenger.of(anchor).showSnackBar(bar);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
  }

  testWidgets('the receipt leaves on its own, Undo or not', (tester) async {
    await show(tester, changeReceipt('Renamed.', onUndo: () {}));
    expect(find.text('Renamed.'), findsOneWidget);

    await tester.pump(const Duration(seconds: 8));
    await tester.pumpAndSettle();
    expect(find.text('Renamed.'), findsNothing);
  });

  testWidgets('and the only thing it offers is the way back', (tester) async {
    var undone = 0;
    await show(tester, changeReceipt('Renamed.', onUndo: () => undone++));

    expect(find.byType(SnackBarAction), findsOneWidget);
    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(undone, 1);
    expect(find.text('Renamed.'), findsNothing);
  });

  test('a payee nobody named is said to have taught nothing', () {
    expect(
      categoryLessonSentence(
        const CategoryLesson(
          merchant: null,
          categoryName: 'Groceries',
          seen: 0,
          needed: 1,
        ),
      ),
      contains('Nothing to learn from'),
    );
  });
}
