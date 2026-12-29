import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:spendwise/app/theme.dart';
import 'package:spendwise/features/review/alert_card.dart';
import 'package:spendwise/features/review/review_inbox_screen.dart';
import 'package:spendwise/features/shell/spendwise_view_model.dart';

/// The reported dead end, driven through the real screen: an alert SpendWise
/// could not read offered exactly one button, and that button threw the alert
/// away. If it was a real payment — which it usually is — there was nowhere
/// to go.
void main() {
  Future<void> openInbox(
    WidgetTester tester,
    _Fake viewModel, {
    bool light = false,
  }) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: light ? SpendWiseTheme.light : SpendWiseTheme.dark,
        home: Scaffold(body: ReviewInboxScreen(viewModel: viewModel)),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('keeping an alert is offered, and it is offered first', (
    tester,
  ) async {
    await openInbox(tester, _Fake());
    expect(find.text('Are these payments?'), findsOneWidget);
    expect(find.text('Yes, money out'), findsOneWidget);
    expect(find.text('Yes, money in'), findsOneWidget);
    expect(find.text('No, ignore both'), findsOneWidget);
    expect(find.textContaining('Attach'), findsNothing);
    expect(find.textContaining('Read them first'), findsOneWidget);
  });

  testWidgets('the two ways of saying yes are one row of equal halves', (
    tester,
  ) async {
    // Stacked, the wider button read as the more important one purely because
    // its label was longer. Neither the width nor the emphasis should depend
    // on how many characters a label happens to have.
    await openInbox(tester, _Fake());

    final file = tester.getRect(
      find.widgetWithText(FilledButton, 'Yes, money out'),
    );
    final drop = tester.getRect(
      find.widgetWithText(FilledButton, 'Yes, money in'),
    );

    expect(
      file.width,
      closeTo(drop.width, 0.5),
      reason: 'equal halves, whatever the labels say',
    );
    expect(file.top, closeTo(drop.top, 0.5), reason: 'one row, not two');
    expect(file.right, lessThanOrEqualTo(drop.left), reason: 'side by side');
    expect(
      file.height,
      closeTo(drop.height, 0.5),
      reason: 'and the same height, so neither sits proud of the other',
    );
  });

  testWidgets('no answer is written with an em dash', (tester) async {
    await openInbox(tester, _Fake());
    for (final text in tester.widgetList<Text>(find.byType(Text))) {
      expect(text.data ?? '', isNot(contains('—')), reason: text.data);
    }
  });

  testWidgets('answering the direction files them', (tester) async {
    final viewModel = _Fake();
    await openInbox(tester, viewModel);

    await tester.tap(find.text('Yes, money out'));
    await tester.pumpAndSettle();
    expect(find.text('Which account?'), findsNothing, reason: 'they have one');

    expect(tester.takeException(), isNull);
    final decision = viewModel.applied.single;
    expect(decision.kind, ReviewDecisionKind.fileAlerts);
    expect(decision.expense, isTrue);
    expect(decision.packageName, 'pk.wallet');
  });

  testWidgets('money in is reachable too, and is not the default', (
    tester,
  ) async {
    final viewModel = _Fake();
    await openInbox(tester, viewModel);
    await tester.tap(find.text('Yes, money in'));
    await tester.pumpAndSettle();

    expect(viewModel.applied.single.expense, isFalse);
  });

  testWidgets('backing out of the question files nothing', (tester) async {
    // A half-answered question must not become a decision.
    final viewModel = _Fake()..stuck = true;
    await openInbox(tester, viewModel);
    await tester.tap(find.text('Yes, money out'));
    await tester.pumpAndSettle();
    expect(find.text('Which account?'), findsOneWidget);

    await tester.tapAt(const Offset(20, 20));
    await tester.pumpAndSettle();

    expect(viewModel.applied, isEmpty);
  });

  testWidgets('dropping them still works, and asks nothing', (tester) async {
    final viewModel = _Fake();
    await openInbox(tester, viewModel);

    await tester.tap(find.text('No, ignore both'));
    await tester.pumpAndSettle();

    expect(find.textContaining('Which'), findsNothing);
    expect(viewModel.applied.single.kind, ReviewDecisionKind.dismissSource);
  });

  testWidgets('dropping says so where the question was, and offers Undo', (
    tester,
  ) async {
    // Dismissing is a soft flag in the ledger, so the alerts survive it --
    // but nothing in the app shows an ignored alert, so without this the most
    // destructive answer on the screen was the only one with no way back.
    final viewModel = _Fake();
    await openInbox(tester, viewModel);

    await tester.tap(find.text('No, ignore both'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.text('2 ignored.'), findsOneWidget);
    expect(find.text('Undo'), findsOneWidget);
  });

  testWidgets('and Undo puts back exactly what was hidden', (tester) async {
    final viewModel = _Fake();
    await openInbox(tester, viewModel);

    await tester.tap(find.text('No, ignore both'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();

    expect(viewModel.restored, {
      'a1': 'review',
      'a2': 'error',
    }, reason: 'the prior state, not a uniform one');
  });

  testWidgets('an answer that is not destructive offers no Undo', (
    tester,
  ) async {
    // Filing is undone by editing the entry it created, which the ledger
    // already offers. Only ignoring has no other way back.
    final viewModel = _Fake()..files = true;
    await openInbox(tester, viewModel);

    await tester.tap(find.text('Yes, money out'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.text('2 added to Wallet.'), findsOneWidget);
    expect(find.text('Undo'), findsNothing);
  });

  testWidgets('where they went both ways, each is answered by itself', (
    tester,
  ) async {
    final viewModel = _Fake()..raw = true;
    await openInbox(tester, viewModel);
    await tester.tap(find.text('Read them first'));
    await tester.pumpAndSettle();
    expect(find.text('Money out'), findsNWidgets(2));
    await tester.ensureVisible(find.text('Money in').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Money in').last);
    await tester.pumpAndSettle();

    final decision = viewModel.applied.single;
    expect(decision.kind, ReviewDecisionKind.fileAlerts);
    expect(decision.alertIds, ['a2']);
    expect(decision.expense, isFalse);
    expect(find.text('Are these payments?'), findsOneWidget);
  });

  for (final light in [false, true]) {
    testWidgets('it fits at twice the text, ${light ? 'light' : 'dark'}', (
      tester,
    ) async {
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await openInbox(tester, _Fake(), light: light);
      expect(tester.takeException(), isNull);
      final out = tester.getRect(
        find.widgetWithText(FilledButton, 'Yes, money out'),
      );
      final into = tester.getRect(
        find.widgetWithText(FilledButton, 'Yes, money in'),
      );
      expect(out.bottom, lessThan(into.top), reason: 'one under the other');
      expect(out.width, into.width);
    });
  }

  testWidgets('a move that went to someone else is spent, with a way back', (
    tester,
  ) async {
    final viewModel = _Moved();
    await openInbox(tester, viewModel);
    await tester.tap(find.byType(AlertCard));
    await tester.pumpAndSettle();
    expect(viewModel.corrected, isEmpty, reason: 'looking is not answering');
    expect(find.text('One alert, up close'), findsOneWidget);
    await tester.tapAt(const Offset(20, 20));
    await tester.pumpAndSettle();
    await tester.tap(find.text('No, it went to someone else'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(viewModel.corrected.single.kind, TransactionKind.expense);
    expect(viewModel.corrected.single.accountId, 'wallet');
    expect(viewModel.corrected.single.rememberPayeeCategory, isNull);
    expect(find.text('Now an expense.'), findsOneWidget);

    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(viewModel.corrected.last.kind, TransactionKind.transfer);
    expect(viewModel.corrected.last.toAccountId, 'savings');
  });
}

class _Moved extends _Fake {
  @override
  String? viewPreference(String key) => null;

  final corrected = <TransactionCorrectionDraft>[];

  @override
  List<ReviewViewData> get reviews => const [];

  @override
  List<TransactionViewData> get transactions => [
    TransactionViewData(
      id: 'move',
      title: 'Sample Person',
      subtitle: '',
      amount: const MoneyViewData(-50000),
      kind: TransactionKind.transfer,
      occurredAt: DateTime(2026, 9, 3),
      category: 'Transfer',
      accountId: 'wallet',
      accountName: 'Wallet',
      toAccountId: 'savings',
      isReviewed: corrected.isNotEmpty,
    ),
  ];

  @override
  Future<void> correctTransaction(
    String id,
    TransactionCorrectionDraft draft,
  ) async {
    corrected.add(draft);
    notifyListeners();
  }
}

class _Fake extends ChangeNotifier implements SpendWiseAdvancedViewModel {
  final applied = <ReviewDecision>[];

  /// Capture is live in these tests. Review and Insights now say out loud
  /// when nothing is being read, and a fake that refuses the question would
  /// drop every test here into the capture-off state rather than the one it
  /// is about.
  @override
  bool get notificationAccessGranted => true;

  @override
  List<SourceViewData> get sources => const [
    SourceViewData(
      packageName: 'com.example.bank',
      label: 'Example Bank',
      enabled: true,
    ),
  ];
  Map<String, String>? restored;

  /// What a dismissal would hide, and what putting it back would restore.
  /// Two rows with different prior states, because restoring them all as
  /// "review" would quietly lose the ones that failed to parse.
  ///
  /// Kept as state rather than a constant because the screen now counts these
  /// either side of an answer to find out what the answer really settled. A
  /// fake that still reports two alerts waiting after both were dropped would
  /// teach the screen that dropping does nothing.
  Map<String, String> waiting = {'a1': 'review', 'a2': 'error'};

  @override
  Map<String, String> unresolvedAlertStatuses(String? packageName) => {
    ...waiting,
  };

  @override
  Future<void> restoreAlerts(Map<String, String> statuses) async {
    restored = statuses;
    waiting = {...statuses};
  }

  /// Whether filing works, whether the alerts lack an account, and whether
  /// the alerts themselves can be read.
  bool files = false;
  bool stuck = false;
  bool raw = false;

  AlertViewData _raw(String id) => AlertViewData(
    id: id,
    observedAt: DateTime(2026, 9, 3),
    title: 'Wallet',
    body: 'Amount Rs. 250 was processed.',
    sourceLabel: 'Wallet',
    packageName: 'pk.wallet',
    status: 'review',
    accountName: stuck ? null : 'Wallet',
  );

  @override
  List<TransactionViewData> get transactions => [
    if (files && applied.isNotEmpty)
      for (final id in const ['a1', 'a2'])
        TransactionViewData(
          id: id,
          title: 'Sample Shop',
          subtitle: '',
          amount: const MoneyViewData(-25000),
          kind: TransactionKind.expense,
          occurredAt: DateTime(2026, 9, 3),
          category: 'Shopping',
          accountId: 'wallet',
          accountName: 'Wallet',
        ),
  ];

  @override
  List<AccountViewData> get accounts => const [
    AccountViewData(
      id: 'wallet',
      name: 'Wallet',
      type: 'Wallet',
      balance: MoneyViewData(0),
    ),
  ];

  @override
  List<ReviewViewData> get reviews => const [
    ReviewViewData(
      id: 'unparsed:pk.wallet',
      reason: ReviewReason.parseFailed,
      title: '2 unread alerts from Wallet',
      description: 'Nothing here says which way the money went.',
      transactions: [],
    ),
  ];

  @override
  List<AlertViewData> get unroutedAlerts => [if (stuck) _raw('a1')];

  @override
  List<AlertViewData> alerts({
    String? packageName,
    bool onlyUnresolved = true,
  }) => [
    if (raw) ...[_raw('a1'), _raw('a2')],
  ];

  @override
  Future<void> applyReviewDecision(ReviewDecision decision) async {
    applied.add(decision);
    if (files || decision.kind == ReviewDecisionKind.dismissSource) {
      waiting.clear();
    }
  }

  /// Review asks about loans coming home before it asks anything else, so
  /// it reads the open ones. None here: these tests are about the alert
  /// questions, and a loan question would claim their entries.
  @override
  List<DebtViewData> get debts => const [];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);

  /// The ledger's category list, which colour is now keyed to so a category
  /// holds one tone as its spending rank moves. Empty here: these fakes have
  /// no ledger, so tones fall back to the order of whatever is drawn, which
  /// is what every screen did before.
  @override
  List<CategoryViewData> get categories => const [];
}
