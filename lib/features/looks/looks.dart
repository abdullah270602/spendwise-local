import 'package:flutter/widgets.dart';

import '../shell/spendwise_view_model.dart';
import 'coins/accounts_coins.dart';
import 'coins/home_coins.dart';
import 'flow/accounts_flow.dart';
import 'flow/home_flow.dart';
import 'month_view.dart';
import 'wallet/accounts_wallet.dart';
import 'wallet/home_wallet.dart';

/// Whether this build carries the switcher that compares looks.
///
/// `flutter build apk --dart-define=LAB=true`. Off everywhere else, so a
/// shipped build draws neither look nor a way to one.
const looksLab = bool.fromEnvironment('LAB');

/// One way of drawing Home and Accounts, being compared with the others.
enum Look {
  wallet('Wallet'),
  coins('Coins'),
  flow('Flow');

  const Look(this.label);

  final String label;

  /// Null outside a lab build, where the screens draw themselves.
  static Look? of(SpendWiseViewModel viewModel, String screen) =>
      values.asNameMap()[viewModel.uiViewPreference('look_$screen')] ??
      (looksLab ? wallet : null);

  Widget home(MonthView view) => switch (this) {
    wallet => HomeWallet(view: view),
    coins => HomeCoins(view: view),
    flow => HomeFlow(view: view),
  };

  Widget accounts(SpendWiseViewModel viewModel) => switch (this) {
    wallet => AccountsWallet(viewModel: viewModel),
    coins => AccountsCoins(viewModel: viewModel),
    flow => AccountsFlow(viewModel: viewModel),
  };
}
