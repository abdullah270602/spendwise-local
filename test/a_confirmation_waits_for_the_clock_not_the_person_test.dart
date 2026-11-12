import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:spendwise/features/shell/spendwise_view_model.dart';
import 'package:spendwise/features/transactions/transaction_details_screen.dart';

/// The bar that would not leave, and why it stopped being a decision.
///
/// Filing a payee under a category used to say so afterwards, with "Just
/// this once" for the payment that did not mean it. Adding that one action
/// changed something nothing in this repository says. Flutter's `SnackBar`
/// constructor reads
///
///     persist = persist ?? action != null;
///
/// so **a snack bar carrying an action never times out**. It waits for a tap
/// instead of the clock, and the `duration` beside it is ignored. The bar sat
/// over the ledger after every correction until it was dismissed by hand.
///
/// `persist: false` fixes that, and it is kept explicit in the source so the
/// next action added here cannot quietly bring the behaviour back. But that
/// only addressed the mechanism. The design fault was putting the decision
/// there at all: a question asked six seconds after the fact, over a
/// different screen, with a clock running, is the worst moment to ask
/// anybody anything.
///
/// So the decision moved to a checkbox on the correction sheet, under the
/// category it is about, where the payee and the category are both on screen
/// and nothing is counting down. What is left here is a receipt — no action,
/// and a close icon for anyone who has read it and wants the screen back
/// before the six seconds are up.
void main() {
  Future<BuildContext> host(WidgetTester tester) async {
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
    return anchor;
  }

  const lesson = CategoryLesson(
    merchant: 'Corner Grocer',
    categoryName: 'Groceries',
    seen: 1,
    needed: 1,
  );

  testWidgets('the receipt leaves on its own', (tester) async {
    final anchor = await host(tester);
    ScaffoldMessenger.of(anchor).showSnackBar(categoryLessonBar(lesson));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(
      find.textContaining('files itself'),
      findsOneWidget,
      reason: 'it has to be said at all before it can be said briefly',
    );

    await tester.pump(const Duration(seconds: 8));
    await tester.pumpAndSettle();

    expect(find.textContaining('files itself'), findsNothing);
  });

  testWidgets('it can be dismissed without waiting', (tester) async {
    // Six seconds is short enough not to be in the way and long enough to
    // read. It is still six seconds of something sitting over the ledger,
    // and a reader who has finished with it should not have to wait.
    final anchor = await host(tester);
    ScaffoldMessenger.of(anchor).showSnackBar(categoryLessonBar(lesson));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    final close = find.byType(IconButton);
    expect(close, findsOneWidget);
    await tester.tap(close);
    await tester.pumpAndSettle();

    expect(find.textContaining('files itself'), findsNothing);
  });

  testWidgets('and it carries no decision', (tester) async {
    // What this file is really guarding. An action here is both a decision
    // in the wrong place and, because of the default above, a bar that never
    // leaves.
    final anchor = await host(tester);
    ScaffoldMessenger.of(anchor).showSnackBar(categoryLessonBar(lesson));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.byType(SnackBarAction), findsNothing);
    expect(categoryLessonBar(lesson).action, isNull);
  });

  testWidgets('a lesson with nobody to learn from is still just a receipt', (
    tester,
  ) async {
    final anchor = await host(tester);
    ScaffoldMessenger.of(anchor).showSnackBar(
      categoryLessonBar(
        const CategoryLesson(
          merchant: null,
          categoryName: 'Groceries',
          seen: 0,
          needed: 1,
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.textContaining('Nothing to learn from'), findsOneWidget);

    await tester.pump(const Duration(seconds: 8));
    await tester.pumpAndSettle();
    expect(find.textContaining('Nothing to learn from'), findsNothing);
  });
}
