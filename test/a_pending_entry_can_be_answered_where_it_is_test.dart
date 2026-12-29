import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:spendwise/app/theme.dart';
import 'package:spendwise/features/shell/spendwise_view_model.dart';
import 'package:spendwise/features/transactions/entry_evidence.dart';
import 'package:spendwise/features/transactions/transaction_details_screen.dart';

/// An entry the app is unsure of, opened from the register, used to be read
/// a paragraph and sent somewhere else.
///
/// The flag said: "It is in your ledger and counted in the month. Below 80%
/// SpendWise marks the entry rather than trusting it. Review is where it
/// gets confirmed; Edit is where it gets corrected." Forty-two words naming
/// two verbs, on a screen that had neither control — and the pending mark in
/// the register is exactly what makes a pending row the one you tap.
///
/// The two verbs are the two controls now. The one fact in that paragraph
/// nobody could have guessed — that an unconfirmed entry is counted anyway —
/// is what survived of it.
void main() {
  TransactionViewData pending({
    bool reviewed = false,
    List<EvidenceViewData> evidence = const [],
  }) => TransactionViewData(
    id: 'tx-1',
    title: 'Corner Grocer',
    subtitle: 'Pocket · wallet',
    amount: const MoneyViewData(-34800),
    kind: TransactionKind.expense,
    occurredAt: DateTime(2026, 9, 9, 18, 42),
    category: 'Groceries',
    accountName: 'Pocket',
    accountId: 'acct-wallet',
    evidenceCount: evidence.length,
    evidence: evidence,
    isReviewed: reviewed,
  );

  EvidenceViewData alert(String body, {String source = 'Northbank'}) =>
      EvidenceViewData(
        id: body,
        sourceLabel: source,
        observedAt: DateTime(2026, 9, 9, 18, 42),
        state: EvidenceState.accepted,
        title: source,
        body: body,
        confidence: .62,
      );

  Future<void> pump(
    WidgetTester tester,
    _Fake model, {
    TransactionViewData? entry,
    double text = 1,
  }) async {
    tester.view.physicalSize = const Size(1080, 6000);
    tester.view.devicePixelRatio = 3;
    tester.platformDispatcher.textScaleFactorTestValue = text;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    await tester.pumpWidget(
      MaterialApp(
        theme: SpendWiseTheme.dark,
        home: TransactionDetailsScreen(
          viewModel: model,
          transaction: entry ?? pending(),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('it can be confirmed without leaving the entry', (tester) async {
    final model = _Fake();
    await pump(tester, model);

    expect(find.text('Confirm'), findsOneWidget);
    await tester.tap(find.text('Confirm'));
    await tester.pumpAndSettle();

    expect(model.confirmed, ['tx-1']);
  });

  testWidgets('and the paragraph that sent you elsewhere is gone', (
    tester,
  ) async {
    await pump(tester, _Fake());

    expect(
      find.textContaining('Review is where it gets confirmed'),
      findsNothing,
    );
    expect(find.textContaining('Below 80%'), findsNothing);
    expect(
      find.textContaining('Already counted.'),
      findsOneWidget,
      reason:
          'the one thing in that paragraph a reader could not have '
          'worked out for themselves',
    );
  });

  testWidgets('the message goes back to its place once it is answered', (
    tester,
  ) async {
    final evidence = [alert('PKR 348 paid at CORNER GROCER from a/c 7104')];
    final model = _Fake(now: pending(evidence: evidence));
    model.answered = pending(evidence: evidence, reviewed: true);
    await pump(tester, model, entry: model.now);
    expect(find.text('Northbank wrote'), findsOneWidget);
    expect(find.text('Where this came from'), findsNothing);

    await tester.tap(find.text('Confirm'));
    await tester.pumpAndSettle();
    expect(find.text('Northbank wrote'), findsNothing);
    expect(find.text('Is this right?'), findsNothing);
    await tester.tap(find.text('Where this came from'));
    await tester.pumpAndSettle();
    expect(find.textContaining('CORNER GROCER'), findsOneWidget);
    // Neither helps anybody judge a payment. The export keeps both.
    expect(find.textContaining('Reader'), findsNothing);
    expect(find.textContaining('Because'), findsNothing);
  });

  testWidgets('with no words to quote it asks all the same', (tester) async {
    await pump(tester, _Fake());
    expect(find.text('Is this right?'), findsOneWidget);
    expect(find.textContaining('wrote'), findsNothing);
    expect(find.text('Where this came from'), findsOneWidget);
  });

  for (final text in [1.0, 2.0]) {
    testWidgets('a long message is four lines until it is touched, at $text', (
      tester,
    ) async {
      final long = 'PKR 348 paid at CORNER GROCER. ${'Terms apply. ' * 30}END';
      final entry = pending(evidence: [alert(long)]);
      await pump(tester, _Fake(), entry: entry, text: text);
      final words = find.textContaining('CORNER GROCER');
      expect(tester.widget<Text>(words).maxLines, 4);
      final short = tester.getSize(words).height;
      await tester.tap(words);
      await tester.pumpAndSettle();
      expect(tester.getSize(words).height, greaterThan(short * 1.5));
      await tester.tap(words);
      await tester.pumpAndSettle();
      expect(tester.getSize(words).height, short);
      expect(tester.takeException(), isNull);
    });
  }

  test('what the entry was made of is what is bright', () {
    List<String> bright(String said, {String title = 'Corner Grocer'}) => [
      for (final (start, end) in usedIn(
        said,
        TransactionViewData(
          id: 'x',
          title: title,
          subtitle: '',
          amount: const MoneyViewData(-34800),
          kind: TransactionKind.expense,
          occurredAt: DateTime(2026, 9, 9),
          category: '',
        ),
      ))
        said.substring(start, end).trim(),
    ];
    expect(bright('Rs.348.00 at CORNER  GROCER a/c **7104. Bal PKR 9,348.00'), [
      'Rs.348.00',
      'CORNER  GROCER',
      '7104',
    ], reason: 'the balance ends in the same digits and is another figure');
    expect(bright('Something else entirely'), isEmpty);
    expect(bright('348 (PKR)', title: ''), isEmpty);
    expect(bright('PKR 348 at A+B (LTD', title: 'A+B (LTD'), [
      'PKR 348',
      'A+B (LTD',
    ]);
  });
}

class _Fake extends ChangeNotifier implements SpendWiseAdvancedViewModel {
  _Fake({this.now});

  /// The entry as the ledger has it, and what a yes makes of it.
  TransactionViewData? now;
  TransactionViewData? answered;

  final confirmed = <String>[];

  @override
  List<TransactionViewData> get transactions => [?now];

  @override
  List<AccountViewData> get accounts => const [
    AccountViewData(
      id: 'acct-wallet',
      name: 'Pocket',
      type: 'wallet',
      balance: MoneyViewData(120000),
    ),
  ];

  @override
  List<CategoryViewData> get categories => const [];

  @override
  List<DebtViewData> get debts => const [];

  @override
  bool get busy => false;

  @override
  String? get errorMessage => null;

  @override
  Future<void> applyReviewDecision(ReviewDecision decision) async {
    expect(decision.kind, ReviewDecisionKind.confirm);
    confirmed.addAll(decision.transactionIds);
    now = answered;
    notifyListeners();
  }

  @override
  List<SourceViewData> get sources => const [];

  @override
  String? viewPreference(String key) => null;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
