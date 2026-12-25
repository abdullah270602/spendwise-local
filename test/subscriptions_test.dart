import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:spendwise/app/spendwise_controller.dart';
import 'package:spendwise/app/subscriptions.dart';
import 'package:spendwise/data/local_ledger.dart';
import 'package:spendwise/features/shell/spendwise_view_model.dart';

class _Model extends ChangeNotifier implements SpendWiseAdvancedViewModel {
  _Model(this.transactions);

  @override
  List<TransactionViewData> transactions;
  final stored = <String, String>{};

  @override
  String? viewPreference(String key) => stored[key];
  @override
  void setViewPreference(String key, String value) => stored[key] = value;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final _today = DateTime.now();

TransactionViewData _entry(
  String title,
  int monthsAgo, {
  TransactionKind kind = TransactionKind.expense,
  String category = 'Other',
  String? debtId,
  String said = '',
}) => TransactionViewData(
  id: '$title$monthsAgo$kind$debtId',
  title: title,
  subtitle: '',
  amount: const MoneyViewData(-70000),
  kind: kind,
  // Early in the month, so that no month is too short for it.
  occurredAt: DateTime(_today.year, _today.month - monthsAgo, 1, 9),
  category: category,
  debtId: debtId,
  evidence: [
    if (said.isNotEmpty)
      EvidenceViewData(
        id: said,
        sourceLabel: '',
        observedAt: _today,
        state: EvidenceState.accepted,
        body: said,
      ),
  ],
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('only spending counts', () {
    final model = _Model([
      for (final ago in [1, 0]) ...[
        _entry('Netflix', ago),
        _entry('Spotify', ago, kind: TransactionKind.transfer),
        _entry('Canva', ago, kind: TransactionKind.income),
        _entry('Figma', ago, debtId: 'loan'),
        _entry('Notion', ago, category: 'Balance adjustment'),
      ],
    ]);
    expect(model.subscriptions.single.name, 'Netflix');
  });

  test('the alert names what the entry could not', () {
    final model = _Model([
      _entry('Sfpy', 1, said: 'You spent Rs. 700 online at Sfpy*netflix Xx.'),
      _entry('Payment', 0, said: 'You spent Rs. 700 online at Netflix +# Us.'),
    ]);
    final found = model.subscriptions.single;
    expect(found.name, 'Netflix');
    expect(found.charges, hasLength(2));
  });

  test('worked out once until something changes', () {
    final model = _Model([_entry('Netflix', 1), _entry('Netflix', 0)]);
    final first = model.subscriptions;
    expect(identical(model.subscriptions, first), isTrue);

    model.answerSubscription('netflix', false);
    expect(model.subscriptions, isEmpty);
    model.answerSubscription('netflix', true);
    expect(model.subscriptions, hasLength(1));

    model.transactions = [_entry('Spotify', 0)];
    expect(model.subscriptions.single.name, 'Spotify');
  });

  test('a damaged answer is no answer', () {
    final model = _Model([_entry('Netflix', 1), _entry('Netflix', 0)]);
    model.stored['subscription_answers'] = '{"netflix":';
    expect(model.subscriptions, hasLength(1));
  });

  test('answers are kept by the real ledger, one beside another', () {
    final ledger = LocalLedger.openInMemoryForTests();
    addTearDown(ledger.close);
    final controller = SpendWiseController.forTests(ledger);
    addTearDown(controller.dispose);
    controller
      ..answerSubscription('netflix', false)
      ..answerSubscription('spotify', true);
    expect(
      controller.viewPreference('subscription_answers'),
      '{"netflix":false,"spotify":true}',
    );
    expect(controller.subscriptions, isEmpty);
  });
}
