// ignore_for_file: invalid_use_of_visible_for_testing_member
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:spendwise/core/now.dart';
import 'package:spendwise/app/spendwise_controller.dart';
import 'package:spendwise/app/theme.dart';
import 'package:spendwise/features/subscriptions/renewals.dart';
import 'package:spendwise/features/accounts/account_screen.dart';
import 'package:spendwise/features/review/review_inbox_screen.dart';
import 'package:spendwise/features/subscriptions/subscription_screen.dart';
import 'package:spendwise/features/subscriptions/subscriptions_screen.dart';
import 'package:spendwise/features/transactions/ledger_screen.dart';
import 'package:spendwise/features/transactions/manual_transaction_sheet.dart';
import 'package:spendwise/features/transactions/transaction_details_screen.dart';

import 'subscriptions_fixture.dart';
import 'support/foreign.dart';
import 'support/three_currencies.dart';

/// Somebody whose accounts are all in rupees has never heard of any of this.
///
/// `support/one_currency.txt` was written down before the app learned to show
/// a second currency: every line of text on these screens, how it was set and
/// where it stood. Nothing here may differ from it. A deliberate change to one
/// of these screens writes it again with `--update-goldens`; a change about
/// currencies never does. The Ledger's six were written again when its balance
/// was taken off and In and Out took its place, and again when a day began to
/// say what went out on it and a search what each month cost. A loan's sheet was
/// when it was given "Join with another", and again when it began to say what
/// happened and could be shared. Nothing else was.
void main() {
  // The month it was written down in: another's name is another width, and
  // January's last month has its year after it.
  final today = DateTime(2026, 12, 15);
  setUp(() => debugNow = today);
  tearDown(() => debugNow = null);

  final kept = File('test/support/one_currency.txt');
  final now = <String>[];
  final was = kept.existsSync()
      ? kept.readAsStringSync().replaceAll('\r', '').split('\n=== ')
      : const <String>[];

  setUpAll(loadLetters);
  tearDownAll(() {
    if (autoUpdateGoldenFiles) kept.writeAsStringSync(now.join('\n=== '));
  });

  /// Days and months move on; everything else holds still.
  final dates = RegExp(
    r'\b(Mon|Tue|Wed|Thu|Fri|Sat|Sun|Today|Yesterday|Jan\w*|Feb\w*|Mar\w*|'
    r'Apr\w*|May|June?|July?|Aug\w*|Sep\w*|Oct\w*|Nov\w*|Dec\w*)\b|'
    r'\b20\d\d\b|\b\d\d:\d\d\b',
  );

  /// The same letters are a fraction wider on one system than on another, so
  /// what is set from the right may stand one across from where it was kept.
  final across = RegExp(r'(?<= \| )-?\d+(?=,-?\d+ \| )');
  String asKept(String line, String kept) {
    final here = across.firstMatch(line), there = across.firstMatch(kept);
    if (here == null || there == null) return line;
    final off = int.parse(here[0]!) - int.parse(there[0]!);
    return off.abs() > 1
        ? line
        : line.replaceRange(here.start, here.end, there[0]!);
  }

  void look(WidgetTester tester, String name) {
    final lines = <String>[name];
    for (final it
        in tester.allRenderObjects.whereType<RenderParagraph>().toSet()) {
      if (!it.hasSize || it.size.isEmpty) continue;
      final said = it.text.toPlainText().replaceAll('\u00A0', ' ');
      // An icon is a letter of its own font.
      if (said.trim().isEmpty || said.codeUnitAt(0) >= 0xD800) continue;
      final at = it.localToGlobal(Offset.zero);
      final styles = <String>{};
      it.text.visitChildren((span) {
        final style = span.style;
        if (style != null && (span as TextSpan).text != null) {
          styles.add(
            '${style.fontSize} ${style.fontWeight?.value} '
            '${style.color?.toARGB32().toRadixString(16)}',
          );
        }
        return true;
      });
      final dated = dates.hasMatch(said);
      lines.add(
        [
          dated
              ? said.replaceAll(dates, '#').replaceAll(RegExp(r' #$'), '')
              : said,
          if (dated)
            'y ${at.dy.round()}'
          else
            '${at.dx.round()},${at.dy.round()}',
          styles.join(' / '),
        ].join(' | '),
      );
    }
    final all = lines.join('\n');
    now.add(all);
    if (autoUpdateGoldenFiles) return;
    final kept = was.firstWhere((it) => it.startsWith('$name\n')).split('\n');
    expect(
      [
        for (final (i, line) in lines.indexed)
          i < kept.length ? asKept(line, kept[i]) : line,
      ].join('\n'),
      kept.join('\n'),
    );
  }

  for (final text in [1.0, 2.0]) {
    Future<SpendWiseController> open(
      WidgetTester tester,
      Widget Function(SpendWiseController) screen,
    ) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = text;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearAllTestValues);
      final ledger = threeCurrencies(
        only: ['PKR'],
        month: DateTime(today.year, today.month - 1),
      );
      final model = SpendWiseController.forTests(ledger);
      addTearDown(model.dispose);
      await tester.pumpWidget(
        MaterialApp(
          theme: SpendWiseTheme.dark,
          home: Scaffold(body: screen(model)),
        ),
      );
      await tester.pumpAndSettle();
      return model;
    }

    Future<void> tap(WidgetTester tester, Finder what) async {
      await tester.ensureVisible(what.first);
      await tester.pumpAndSettle();
      await tester.tap(what.first);
      await tester.pumpAndSettle();
    }

    testWidgets('the ledger, at $text', (tester) async {
      await open(
        tester,
        (model) => LedgerScreen(
          viewModel: model,
          decisions: 2,
          onOpenReview: () {},
          now: () => today,
        ),
      );
      await tap(tester, find.byTooltip('Previous month'));
      look(tester, 'ledger $text');
      await tap(tester, find.byTooltip('Filter the ledger'));
      look(tester, 'ledger filter $text');
      tester.state<NavigatorState>(find.byType(Navigator)).pop();
      await tester.pumpAndSettle();
      await tap(tester, find.byTooltip('Search the ledger'));
      await tester.enterText(find.byType(TextField), 'sample');
      await tester.pumpAndSettle();
      look(tester, 'ledger search $text');
    });

    for (final (title, touch) in [
      ('A SHOP PKR', ['−PKR\u00A0410', 'PKR Bank']),
      ('Sample Friend PKR', ['Open the loan']),
    ]) {
      testWidgets('the entry $title, at $text', (tester) async {
        await open(
          tester,
          (model) => TransactionDetailsScreen(
            viewModel: model,
            transaction: model.transactions.lastWhere(
              (item) => item.title == title && item.amount.minorUnits < 0,
            ),
          ),
        );
        look(tester, 'entry $title $text');
        for (final it in touch) {
          final target = find.textContaining(it);
          if (target.evaluate().isEmpty) continue;
          await tap(tester, target);
          look(
            tester,
            'entry $title ${it.replaceFirst('PKR\u00A0', '')} $text',
          );
          tester.state<NavigatorState>(find.byType(Navigator)).pop();
          await tester.pumpAndSettle();
        }
      });
    }

    testWidgets('a move, at $text', (tester) async {
      await open(
        tester,
        (model) => TransactionDetailsScreen(
          viewModel: model,
          transaction: model.transactions.firstWhere(
            (item) => item.toAccountId != null,
          ),
        ),
      );
      look(tester, 'move $text');
    });

    testWidgets('the account, at $text', (tester) async {
      await open(
        tester,
        (model) => AccountScreen(
          viewModel: model,
          account: model.accounts.firstWhere((item) => item.name == 'PKR Bank'),
        ),
      );
      look(tester, 'account $text');
    });

    testWidgets('Review with nothing in it, at $text', (tester) async {
      await open(tester, (model) => ReviewPage(viewModel: model));
      look(tester, 'review $text');
    });

    testWidgets('by hand, at $text', (tester) async {
      await open(tester, (model) => ManualTransactionSheet(viewModel: model));
      look(tester, 'by hand $text');
      await tap(tester, find.text('Transfer'));
      look(tester, 'by hand, a move $text');
    });

    testWidgets('the subscriptions, at $text', (tester) async {
      debugToday = trayToday;
      debugSubscriptions = () =>
          twelve().where((item) => item.currency == 'PKR').toList();
      addTearDown(() => debugToday = debugSubscriptions = null);
      await open(tester, (model) => SubscriptionsScreen(viewModel: model));
      look(tester, 'subscriptions $text');
      await open(
        tester,
        (model) => SubscriptionScreen(
          viewModel: model,
          item: debugSubscriptions!().first,
        ),
      );
      look(tester, 'subscription $text');
    });
  }
}
