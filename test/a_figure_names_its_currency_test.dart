import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:spendwise/app/money_words.dart';
import 'package:spendwise/app/theme.dart';
import 'package:spendwise/features/shell/spendwise_view_model.dart';
import 'package:spendwise/widgets/money_figure.dart';
import 'package:spendwise/widgets/waiting_line.dart';

import 'support/money.dart';

/// One way to draw a currency beside its figure, one way to say it aloud, and
/// one line for money that is not counted yet.
void main() {
  MoneyViewData usd(int minor) => MoneyViewData(minor, currency: 'USD');

  TransactionViewData waiting(int minor, {bool move = false}) =>
      TransactionViewData(
        id: '$minor',
        title: 'A SHOP',
        subtitle: '',
        amount: usd(move ? minor : -minor),
        kind: move ? TransactionKind.transfer : TransactionKind.expense,
        occurredAt: DateTime(2026, 11, 10),
        category: 'Other',
        uncounted: true,
      );

  setUpAll(() async {
    for (final (family, file) in [
      ('GlazeSans', 'GlazeSans-500'),
      ('GlazeSansWide', 'GlazeSansWide-600'),
    ]) {
      final bytes = File('assets/fonts/$file.ttf').readAsBytes();
      await (FontLoader(
        family,
      )..addFont(bytes.then(ByteData.sublistView))).load();
    }
  });

  Future<void> pump(WidgetTester tester, Widget child, {double text = 1}) {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = text;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    return tester.pumpWidget(
      MaterialApp(
        theme: SpendWiseTheme.dark,
        home: Scaffold(
          body: Padding(padding: const EdgeInsets.all(24), child: child),
        ),
      ),
    );
  }

  test('a code never parts from its figure', () {
    expect(formatMoney(usd(-2050)), joined('−USD 20.50'));
    expect(formatMoney(usd(-2050)), isNot(contains(' ')));
  });

  test('money is read out in words, and nothing else is touched', () {
    expect(spoken(formatMoney(usd(-2000))), 'minus 20 US dollars');
    expect(spoken(formatMoney(usd(100))), '1 US dollar');
    expect(
      spoken('Works out at PKR 285.60 per USD.'),
      'Works out at 285.60 Pakistani rupees per US dollar.',
    );
    expect(
      spoken('USD 12,345.50 → SAR 350, from ABC Bank'),
      '12,345.50 US dollars → 350 Saudi riyals, from ABC Bank',
    );
    expect(spoken('5,600'), '5,600');
  });

  testWidgets('the space after a code is the one the design asks for', (
    tester,
  ) async {
    for (final (style, gap) in [
      (SpendWiseType.hero, 7.0),
      (SpendWiseType.figure, 5.5),
      (SpendWiseType.amount, 4.0),
      (SpendWiseType.rowStrong, 4.0),
    ]) {
      await pump(tester, MoneyFigure(usd(2000), style: style));
      final line = tester.renderObject<RenderParagraph>(
        find.byType(RichText).last,
      );
      Rect at(int i) => line
          .getBoxesForSelection(
            TextSelection(baseOffset: i, extentOffset: i + 1),
          )
          .single
          .toRect();
      expect(at(3).width, closeTo(gap, .6), reason: '$style');
      expect(line.size.height, closeTo(style.fontSize! * style.height!, 1));
    }
  });

  testWidgets('a figure shrinks to its room and is said in full', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await pump(
      tester,
      MoneyFigure(
        usd(-123456789050),
        style: SpendWiseType.figure,
        travel: const Duration(seconds: 1),
      ),
      text: 2,
    );
    expect(tester.takeException(), isNull);
    expect(tester.getRect(find.byType(MoneyFigure)).right, lessThan(337));
    expect(
      find.bySemanticsLabel('minus 1,234,567,890.50 US dollars'),
      findsOneWidget,
    );
    handle.dispose();
  });

  testWidgets('a figure never counts from one currency to another', (
    tester,
  ) async {
    Widget figure(MoneyViewData it) => MoneyFigure(
      it,
      style: SpendWiseType.figure,
      travel: const Duration(seconds: 1),
    );
    await pump(tester, figure(usd(100000)));
    await pump(tester, figure(usd(200000)));
    await tester.pump(const Duration(milliseconds: 60));
    expect(find.text(joined('USD 2,000')), findsNothing, reason: 'on its way');
    await pump(tester, figure(const MoneyViewData(5000)));
    expect(find.text(joined('PKR 50')), findsOneWidget);
    await tester.pumpAndSettle();
  });

  testWidgets('the waiting line says what is left out, and is one button', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    for (final text in [1.0, 2.0]) {
      var taps = 0;
      for (final (entries, said, spokenAs) in [
        (
          [waiting(2000)],
          'USD 20 is not counted yet',
          '20 US dollars is not counted yet. Add cost',
        ),
        (
          [waiting(2000), waiting(1500), waiting(900, move: true)],
          '3 payments are not counted yet',
          '3 payments are not counted yet. Add cost',
        ),
        (
          [waiting(1234567890, move: true)],
          'USD 12,345,678.90 is not counted yet',
          '12,345,678.90 US dollars is not counted yet. Add amount',
        ),
      ]) {
        await pump(
          tester,
          Column(
            children: [WaitingLine(waiting: entries, onTap: () => taps++)],
          ),
          text: text,
        );
        expect(tester.takeException(), isNull);
        expect(find.text(joined(said)), findsOneWidget);
        expect(find.bySemanticsLabel(spokenAs), findsOneWidget);
        final box = tester.getSize(find.byType(WaitingLine));
        expect(box.height, greaterThanOrEqualTo(48));
        await tester.tap(find.byType(WaitingLine));
      }
      expect(taps, 3);
    }
    handle.dispose();
  });
}
