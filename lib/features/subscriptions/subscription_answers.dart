import 'package:flutter/material.dart';

import '../../app/subscriptions.dart';
import '../../domain/subscriptions/subscription.dart';
import '../shell/spendwise_view_model.dart';
import '../transactions/transaction_details_screen.dart' show changeReceipt;
import 'renewals.dart';

/// Takes the owner's word that [item] is over, and offers the way back.
void sayCancelled(
  BuildContext context,
  SpendWiseViewModel model,
  Subscription item,
) {
  final messenger = ScaffoldMessenger.of(context);
  model.cancelSubscription(item.key);
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(
      changeReceipt(
        '${item.name} is cancelled. You will be told if it charges again.',
        onUndo: () => model.cancelSubscription(item.key, undo: true),
      ),
    );
}

/// It was not cancelled after all, however often that was said.
void keepSubscription(
  BuildContext context,
  SpendWiseViewModel model,
  Subscription item,
) {
  while (model.subscriptionCancelledOn(item.key) != null) {
    model.cancelSubscription(item.key, undo: true);
  }
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(content: Text('${item.name} is a subscription again.')),
    );
}

/// On the menu of an entry that belongs to no subscription.
void saySubscription(
  BuildContext context,
  SpendWiseViewModel model,
  TransactionViewData entry,
) {
  final key = subscriptionKeyToSay(model, entry);
  if (key == null) return;
  final messenger = ScaffoldMessenger.of(context);
  answerFor(model, key, true);
  final made = subscriptionsOf(model)
      .where((item) => item.charges.any((c) => c.id == entry.id))
      .firstOrNull;
  if (made == null) answerFor(model, key, true, undo: true);
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(
      made == null
          ? const SnackBar(
              content: Text('This payment could not be told from the others.'),
            )
          : changeReceipt(
              '${made.name} is a subscription.',
              onUndo: () => answerFor(model, key, true, undo: true),
            ),
    );
}

/// The key to answer for [entry], or null where there is nothing to say: it is
/// not spending, it is known already, or nobody can tell who was paid.
String? subscriptionKeyToSay(
  SpendWiseViewModel model,
  TransactionViewData entry,
) {
  if (entry.kind != TransactionKind.expense || entry.debtId != null) {
    return null;
  }
  final item = subscriptionsOf(model)
      .where((item) => item.charges.any((c) => c.id == entry.id))
      .firstOrNull;
  if (item != null) return item.sure ? null : item.key;
  final key = model.subscriptionKeyOf(entry);
  return key.isEmpty ? null : key;
}
