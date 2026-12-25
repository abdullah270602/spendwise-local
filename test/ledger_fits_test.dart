import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:spendwise/app/theme.dart';
import 'package:spendwise/features/shell/spendwise_view_model.dart';
import 'package:spendwise/features/transactions/ledger_screen.dart';

/// The Ledger header on a 360dp phone, at the system font sizes Android will
/// actually hand it.
///
/// One line holds the month and four controls. The controls keep the size a
/// thumb needs and the month shrinks to what is left, so it is never cut and
/// nothing beneath it is pushed around.
void main() {
  const width = 360.0;
  const height = 800.0;

  /// The four, by the tooltips that name them.
  const controls = [
    'Previous month',
    'Next month',
    'Search the ledger',
    'Filter the ledger',
  ];

  Future<void> pumpLedger(
    WidgetTester tester,
    _Fake model, {
    double textScale = 1.0,
    int decisions = 0,
    VoidCallback? onOpenReview,
  }) async {
    tester.view.physicalSize = const Size(width * 3, height * 3);
    tester.view.devicePixelRatio = 3.0;
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(
      MaterialApp(
        theme: SpendWiseTheme.dark,
        home: Scaffold(
          body: LedgerScreen(
            viewModel: model,
            decisions: decisions,
            onOpenReview: onOpenReview,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  void expectHeaderOnScreen(WidgetTester tester) {
    expect(tester.takeException(), isNull, reason: 'the header overflowed');
    for (final label in ['Balance now', 'Grocer']) {
      final rect = tester.getRect(find.text(label).first);
      expect(rect.right, lessThanOrEqualTo(width), reason: '$label ran off');
      expect(rect.left, greaterThanOrEqualTo(0), reason: '$label ran off left');
    }
  }

  testWidgets('the header fits at double the text size', (tester) async {
    await pumpLedger(tester, _Fake(), textScale: 2.0);
    expectHeaderOnScreen(tester);
  });

  testWidgets('and fits showing every month, where the title is a word', (
    tester,
  ) async {
    await pumpLedger(tester, _Fake(span: 'all'), textScale: 2.0);
    expectHeaderOnScreen(tester);
  });

  testWidgets('and at the ordinary text size', (tester) async {
    await pumpLedger(tester, _Fake());
    expectHeaderOnScreen(tester);
  });

  testWidgets('the month is whole, and starts at the gutter', (tester) async {
    for (final scale in [1.0, 2.0]) {
      await pumpLedger(tester, _Fake(), textScale: scale);
      final title = find.byWidgetPredicate(
        (widget) => widget is Text && widget.style == SpendWiseType.lead,
      );
      expect(
        tester.renderObject<RenderParagraph>(title).didExceedMaxLines,
        isFalse,
      );
      expect(tester.getRect(title).left, SpendWiseTheme.gutter);
      expect(
        tester.getRect(title).right,
        lessThanOrEqualTo(
          tester.getRect(find.byTooltip('Previous month')).left,
        ),
      );
    }
  });

  testWidgets('decisions waiting are offered beside the balance', (
    tester,
  ) async {
    var opened = 0;
    for (final scale in [1.0, 2.0]) {
      await pumpLedger(
        tester,
        _Fake(),
        textScale: scale,
        decisions: 3,
        onOpenReview: () => opened++,
      );
      expect(tester.takeException(), isNull);
      await tester.tap(find.text('3 to review'));
    }
    expect(opened, 2);
  });

  testWidgets('every control in the header can be hit', (tester) async {
    await pumpLedger(tester, _Fake());

    for (final tooltip in controls) {
      expect(
        tester.getSize(find.byTooltip(tooltip)),
        const Size(kMinInteractiveDimension, kMinInteractiveDimension),
        reason: tooltip,
      );
    }
  });

  testWidgets('and still can at double the text size', (tester) async {
    await pumpLedger(tester, _Fake(), textScale: 2.0);

    for (final tooltip in controls) {
      final size = tester.getSize(find.byTooltip(tooltip));
      expect(size.width, greaterThanOrEqualTo(kMinInteractiveDimension));
      expect(size.height, greaterThanOrEqualTo(kMinInteractiveDimension));
    }
  });

  testWidgets('the register itself meets the guideline', (tester) async {
    final handle = tester.ensureSemantics();
    await pumpLedger(tester, _Fake());
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    handle.dispose();
  });
}

class _Fake extends ChangeNotifier implements SpendWiseAdvancedViewModel {
  _Fake({String? span}) : preferences = {'ledger_span': ?span};

  final Map<String, String> preferences;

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

  @override
  List<TransactionViewData> get transactions => [
    TransactionViewData(
      id: 'a',
      title: 'Grocer',
      subtitle: 'Everyday',
      amount: const MoneyViewData(-1500000),
      kind: TransactionKind.expense,
      occurredAt: DateTime.now(),
      category: 'Groceries',
      accountId: 'bank',
      accountName: 'Everyday',
    ),
  ];

  @override
  List<AccountViewData> get accounts => const [
    AccountViewData(
      id: 'bank',
      name: 'Everyday',
      type: 'Bank',
      balance: MoneyViewData(2500000000),
    ),
  ];

  @override
  List<CategoryViewData> get categories => const [];

  /// A balance wide enough to be worth measuring.
  @override
  DashboardViewData get dashboard => const DashboardViewData(
    netWorth: MoneyViewData(2500000000),
    incomeThisMonth: MoneyViewData(1800000000),
    spendingThisMonth: MoneyViewData(1500000),
    monthlyChangePercent: 0,
  );

  @override
  List<DebtViewData> get debts => const [];

  @override
  HomePeriod get homePeriod => HomePeriod.calendarMonth;

  @override
  String? viewPreference(String key) => preferences[key];

  @override
  void setViewPreference(String key, String value) => preferences[key] = value;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
