import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:spendwise/app/theme.dart';
import 'package:spendwise/features/shell/nav_bar.dart';

/// Four icons, and the name of the one you are in.
void main() {
  const names = ['Home', 'Ledger', 'Insights', 'Accounts'];
  final key = GlobalKey<NavBarState>();

  Future<void> open(WidgetTester tester, {double text = 1}) async {
    // The bar as a 360dp phone leaves it, beside the button that adds.
    tester.view.physicalSize = const Size(264, 200);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = text;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    var at = 0;
    await tester.pumpWidget(
      MaterialApp(
        theme: SpendWiseTheme.dark,
        home: Scaffold(
          body: StatefulBuilder(
            builder: (_, set) => Align(
              alignment: Alignment.bottomCenter,
              child: NavBar(
                key: key,
                names: names,
                selected: at,
                onSelected: (i) => set(() => at = i),
              ),
            ),
          ),
        ),
      ),
    );
  }

  for (final text in [1.0, 2.0]) {
    testWidgets('only the place you are in says its name, text $text', (
      tester,
    ) async {
      await open(tester, text: text);
      for (final name in ['Accounts', 'Ledger', 'Insights', 'Home']) {
        await tester.tap(find.byTooltip(name));
        await tester.pumpAndSettle();
        for (final other in names) {
          expect(
            find.text(other),
            other == name ? findsOneWidget : findsNothing,
          );
          // Every one of them is still big enough for a thumb.
          expect(
            tester.getSize(find.byTooltip(other)).width,
            greaterThanOrEqualTo(44),
          );
        }
        final word = tester.getRect(find.text(name));
        final place = tester.getRect(find.byTooltip(name));
        expect(word.left, greaterThan(place.left));
        expect(word.right, lessThan(place.right));
      }
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('a second tap in mid-air lands where it was sent', (
    tester,
  ) async {
    await open(tester);
    await tester.tap(find.byTooltip('Accounts'));
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    await tester.tap(find.byTooltip('Ledger'));
    await tester.pumpAndSettle();
    expect(find.text('Ledger'), findsOneWidget);
    expect(find.text('Accounts'), findsNothing);
    // What the tour lights up is what is there.
    expect(
      key.currentState!.placeOf(1)!.left,
      closeTo(tester.getRect(find.byTooltip('Ledger')).left, .5),
    );
  });

  testWidgets('all four are named to a screen reader', (tester) async {
    final handle = tester.ensureSemantics();
    await open(tester);
    for (final name in names) {
      expect(
        tester.getSemantics(find.bySemanticsLabel(name)),
        isSemantics(
          label: name,
          isButton: true,
          hasTapAction: true,
          isSelected: name == 'Home',
        ),
      );
    }
    handle.dispose();
  });
}
