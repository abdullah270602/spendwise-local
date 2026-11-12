import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:spendwise/features/shell/spendwise_view_model.dart';
import 'package:spendwise/features/transactions/transaction_details_screen.dart';

/// The bar that would not leave.
///
/// Filing a payee under a category writes a standing rule and says so, with
/// "Just this once" for the payment that did not mean it. Adding that one
/// action changed something nothing in this app's code says: Flutter's
/// `SnackBar` constructor reads
///
///     persist = persist ?? action != null;
///
/// so **a snack bar carrying an action never times out**. It waits for the
/// person instead of the clock, and `duration` is simply ignored.
///
/// That default is right for the case it was written for. "Undo" on a
/// deletion is a decision still outstanding, and taking it off screen on a
/// timer loses work. This is the opposite: the rule is already written, the
/// action only takes it back, and nothing is pending. A bar that sits there
/// until it is dismissed reads as a job left unfinished — and it sat over
/// the ledger on every single correction.
///
/// The fix is `persist: false`. The test is here because the fault is
/// invisible in the code that caused it: the line that broke this was adding
/// an action, which looks nothing like a change to how long a message stays.
class _Model extends ChangeNotifier implements SpendWiseViewModel {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  testWidgets('the lesson bar leaves on its own', (tester) async {
    const lesson = CategoryLesson(
      merchant: 'Corner Grocer',
      categoryName: 'Groceries',
      seen: 1,
      needed: 1,
    );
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

    ScaffoldMessenger.of(anchor)
        .showSnackBar(categoryLessonBar(lesson, _Model()));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(
      find.textContaining('files itself'),
      findsOneWidget,
      reason: 'it has to be said at all before it can be said briefly',
    );
    expect(
      find.text('Just this once'),
      findsOneWidget,
      reason:
          'the undo is the reason the action is there, and the action is '
          'what triggered the bug',
    );

    await tester.pump(const Duration(seconds: 8));
    await tester.pumpAndSettle();

    expect(find.textContaining('files itself'), findsNothing);
  });

  testWidgets('and a lesson with nobody to learn from carries no action', (
    tester,
  ) async {
    // An alert naming no payee teaches nothing, so there is no rule and
    // nothing to undo. The bar is then only a receipt.
    const lesson = CategoryLesson(
      merchant: null,
      categoryName: 'Groceries',
      seen: 0,
      needed: 1,
    );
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

    ScaffoldMessenger.of(anchor)
        .showSnackBar(categoryLessonBar(lesson, _Model()));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.text('Just this once'), findsNothing);

    await tester.pump(const Duration(seconds: 8));
    await tester.pumpAndSettle();
    expect(find.textContaining('Nothing to learn from'), findsNothing);
  });
}
