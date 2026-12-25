import 'package:flutter/widgets.dart';

import '../accounts/accounts_screen.dart';
import '../shell/spendwise_view_model.dart';
import 'kiln/accounts_kiln.dart';
import 'kiln/home_kiln.dart';
import 'orbit/accounts_orbit.dart';
import 'orbit/home_orbit.dart';
import 'deck/accounts_deck.dart';
import 'deck/home_deck.dart';
import 'pool/accounts_pool.dart';
import 'pool/home_pool.dart';
import 'month_view.dart';

/// Whether this build carries the switcher that compares looks.
///
/// `flutter build apk --dart-define=LAB=true`. Off everywhere else, so a
/// shipped build draws the first look and holds no way to another.
const looksLab = bool.fromEnvironment('LAB');

/// One way of drawing Home and Accounts, being compared with the others.
enum Look {
  turned('Turned'),
  kiln('Kiln'),
  orbit('Orbit'),
  deck('Deck'),
  pool('Pool');

  const Look(this.label);

  final String label;

  static Look of(SpendWiseViewModel viewModel, String screen) =>
      values.asNameMap()[viewModel.uiViewPreference('look_$screen')] ?? turned;

  /// Null for the look Home itself draws.
  Widget? home(MonthView view) => switch (this) {
    turned => null,
    kiln => HomeKiln(view: view),
    orbit => HomeOrbit(view: view),
    deck => HomeDeck(view: view),
    pool => HomePool(view: view),
  };

  Widget accounts(SpendWiseViewModel viewModel) => switch (this) {
    turned => AccountsScreen(viewModel: viewModel),
    kiln => AccountsKiln(viewModel: viewModel),
    orbit => AccountsOrbit(viewModel: viewModel),
    deck => AccountsDeck(viewModel: viewModel),
    pool => AccountsPool(viewModel: viewModel),
  };
}
