import 'subscription.dart';

/// Finds the subscriptions in [charges]. [answers] is what the owner has said
/// about a subscription's key: true, it is one; false, it is not.
List<Subscription> findSubscriptions(
  List<SubscriptionCharge> charges, {
  required DateTime now,
  Map<String, bool> answers = const {},
}) => const [];
