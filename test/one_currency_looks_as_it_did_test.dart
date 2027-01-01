import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:spendwise/app/spendwise_controller.dart';
import 'package:spendwise/app/theme.dart';
import 'package:spendwise/features/accounts/wallet/card_pocket.dart';
import 'package:spendwise/features/shell/spendwise_shell.dart';

import 'support/three_currencies.dart';

/// Home, Accounts and Insights for somebody whose accounts are all in rupees,
/// against how they were before the app kept any other currency.
///
/// `fixtures/one_currency.txt` was written by this test at 57d6bc8, before
/// those three screens knew of a second one. Every word is in it, where it
/// stands, how large it is and in what colour. It is not to be written again to
/// make a change pass: a difference is a change to a screen that was promised
/// none.
///
/// Accounts is held to that down to its total. The wallet under it was then
/// redrawn on purpose, for every currency alike, and its lines were taken out
/// of the file rather than written again. So was Home's line for money moved
/// between the owner's own accounts, when he asked for less on the page, and the
/// line at its foot, which now says when a bank was last heard from and is
/// `last_heard_test.dart`'s to hold. And so was the head of Insights, which
/// has an arrow each way beside the period's name since any month can be read
/// there; `insights_looks_at_any_dates_test.dart` holds that.
void main() {
  const file = 'test/fixtures/one_currency.txt';

  testWidgets('one currency looks as it did before there were three', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    final said = StringBuffer();
    for (final (width, text) in [(393.0, 1.0), (360.0, 1.0), (360.0, 2.0)]) {
      tester.view.physicalSize = Size(width, 1400);
      tester.platformDispatcher.textScaleFactorTestValue = text;
      final model = SpendWiseController.forTests(
        threeCurrencies(only: ['PKR'])..completeOnboarding(),
      )..setViewPreference('tour_seen', 'true');
      await tester.pumpWidget(
        MaterialApp(
          theme: SpendWiseTheme.dark,
          home: SpendWiseShell(key: UniqueKey(), viewModel: model),
        ),
      );
      await tester.pumpAndSettle();
      for (final tab in ['Home', 'Insights', 'Accounts']) {
        if (tab != 'Home') {
          await tester.tap(find.byTooltip(tab));
          await tester.pumpAndSettle();
        }
        said.writeln('$tab, $width wide, text at $text');
        // The month Home is named for, and the arrow after it, are not in it:
        // they are another width next month.
        _screen(
              tester,
              above: tab == 'Accounts' ? find.byType(CardPocket) : null,
            )
            .skip(switch (tab) {
              'Home' => 2,
              'Insights' => 4,
              _ => 0,
            })
            .forEach(said.writeln);
      }
      await tester.pumpWidget(const SizedBox());
      model.dispose();
    }
    if (Platform.environment['WRITE_FIXTURE'] == '1') {
      File(file).writeAsStringSync('$said');
    }
    expect(
      said.toString().split('\n'),
      File(file).readAsStringSync().replaceAll('\r', '').split('\n'),
    );
  });
}

/// Every line of words on the screen: where, how large, in what colour, and
/// what it says. Only those over [above], where it is given.
List<String> _screen(WidgetTester tester, {Finder? above}) => [
  for (final element in find.byType(RichText).hitTestable().evaluate())
    if (above == null ||
        tester.getTopLeft(find.byWidget(element.widget)).dy <
            tester.getTopLeft(above.first).dy)
      () {
        final words = element.widget as RichText;
        final style = words.text.style;
        final at = tester.getTopLeft(find.byWidget(words));
        return '  ${at.dx.round()},${at.dy.round()} '
            '${style?.fontSize} ${style?.color?.toARGB32().toRadixString(16)} '
            '${words.text.toPlainText().replaceAll('\n', ' / ')}';
      }(),
];
