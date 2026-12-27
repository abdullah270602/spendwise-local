import 'package:flutter/material.dart';

import '../../app/brightness_choice.dart';
import '../../app/currencies.dart';
import '../../app/theme.dart';
import '../../widgets/spendwise_components.dart';
import '../accounts/wallet/leather.dart';
import '../dashboard/home_categories.dart';
import '../dashboard/home_savings.dart';
import '../insights/insights_layout.dart';
import '../insights/insights_sections_screen.dart';
import '../insights/spending_analytics.dart';
import '../shell/spendwise_view_model.dart';
import 'brightness_screen.dart';
import 'home_categories_screen.dart';
import 'home_period_screen.dart';
import 'home_savings_screen.dart';
import 'palette_screen.dart';
import 'wallet_colour_screen.dart';

/// One door back to every question about how a screen is drawn.
///
/// These choices belong on the screens they change — you should be able to
/// decide how Insights draws its categories while standing on Insights,
/// watching it change, rather than in front of a picture of it. But a control
/// that only exists on its own screen is a control most people never find, and
/// Settings had grown a section per screen besides, which does not scale past
/// the second screen that wants an option.
///
/// So both: the controls live where they act, and this is the way in for
/// anyone who came looking in Settings, which is where people look.
class AppearanceScreen extends StatefulWidget {
  const AppearanceScreen({super.key, required this.viewModel});

  final SpendWiseViewModel viewModel;

  @override
  State<AppearanceScreen> createState() => _AppearanceScreenState();
}

class _AppearanceScreenState extends State<AppearanceScreen> {
  SpendWiseViewModel get viewModel => widget.viewModel;

  Future<void> _open(Widget screen) async {
    await Navigator.push(
      context,
      MaterialPageRoute<void>(builder: (_) => screen),
    );
    if (mounted) setState(() {});
  }

  /// The three answers in one line, so the tile says what is on without
  /// making anyone open it to find out.
  String get _insightsSummary {
    final parts = <String>[
      if (InsightsOverTime.fromId(
        viewModel.uiViewPreference(InsightsPreference.overTime),
      ).isOn)
        'Over time',
      if (InsightsShare.fromId(
            viewModel.uiViewPreference(InsightsPreference.share),
          )
          case final share when share.isOn)
        share.title,
      if (InsightsChange.fromId(
            viewModel.uiViewPreference(InsightsPreference.change),
          )
          case final change when change.isOn)
        change.title,
    ];
    return parts.isEmpty ? 'Nothing but the figures' : parts.join(' · ');
  }

  String get _savingsSummary {
    final style = HomeSavingsStyle.fromId(
      viewModel.uiViewPreference('home_savings'),
    );
    final extra = HomeSavingsExtra.resolve(
      viewModel.uiViewPreference('home_savings_extra'),
      viewModel.uiViewPreference('home_savings'),
      legacyOn: viewModel.uiShowSavingsOnHome,
    );
    if (extra == HomeSavingsExtra.none) return style.title;
    return '${style.title} · ${extra.title}';
  }

  @override
  Widget build(BuildContext context) {
    Leather.wear(viewModel);
    return Scaffold(
      appBar: AppBar(title: const Text('Appearance')),
      body: ListView(
        padding: EdgeInsets.fromLTRB(
          SpendWiseTheme.gutter,
          10,
          SpendWiseTheme.gutter,
          14 + MediaQuery.viewPaddingOf(context).bottom,
        ),
        children: [
          SettingsGroup(
            title: 'Home',
            children: [
              SettingsRow(
                icon: Icons.date_range_outlined,
                title: 'How much time Home shows',
                detail: viewModel.uiHomePeriod.title,
                onTap: () => _open(HomePeriodScreen(viewModel: viewModel)),
              ),
              if (viewModel.keepsManyCurrencies)
                SwitchListTile(
                  secondary: const Icon(Icons.payments_outlined, size: 22),
                  title: const Text('All currencies'),
                  subtitle: Text('Off shows ${viewModel.homeCurrency} alone'),
                  value: viewModel.homeShowsAllCurrencies,
                  onChanged: (all) =>
                      setState(() => viewModel.setHomeShowsAllCurrencies(all)),
                ),
              SettingsRow(
                icon: Icons.savings_outlined,
                title: 'Savings on Home',
                detail: _savingsSummary,
                onTap: () => _open(HomeSavingsScreen(viewModel: viewModel)),
              ),
              SettingsRow(
                icon: Icons.donut_small_outlined,
                title: 'Categories on Home',
                detail: HomeCategories.fromId(
                  viewModel.uiViewPreference('home_categories'),
                ).title,
                onTap: () => _open(HomeCategoriesScreen(viewModel: viewModel)),
              ),
            ],
          ),
          SettingsGroup(
            title: 'Insights',
            children: [
              SettingsRow(
                icon: Icons.insights_rounded,
                title: 'What Insights shows',
                detail: _insightsSummary,
                onTap: () => _open(
                  InsightsSectionsScreen(
                    viewModel: viewModel,
                    // Settings has no period and no currency of its own to
                    // offer, so the previews are drawn for what Insights itself
                    // opens on.
                    currency: viewModel.homeCurrency,
                    resolution: AnalyticsResolution.thisMonth,
                  ),
                ),
              ),
            ],
          ),
          SettingsGroup(
            title: 'Accounts',
            children: [
              SettingsRow(
                icon: Icons.account_balance_wallet_outlined,
                title: 'Everyday wallet',
                detail: Leather.everyday.title,
                onTap: () => _open(
                  WalletColourScreen(viewModel: viewModel, savings: false),
                ),
              ),
              SettingsRow(
                icon: Icons.wallet_outlined,
                title: 'Savings wallet',
                detail: Leather.savings.title,
                onTap: () => _open(
                  WalletColourScreen(viewModel: viewModel, savings: true),
                ),
              ),
            ],
          ),
          // Not under Home: both of these repaint every screen in the app.
          SettingsGroup(
            title: 'Everywhere',
            children: [
              SettingsRow(
                icon: Icons.contrast_rounded,
                title: 'Light or dark',
                detail: brightnessChoice.value.title,
                onTap: () => _open(BrightnessScreen(viewModel: viewModel)),
              ),
              SettingsRow(
                icon: Icons.palette_outlined,
                title: 'Colour',
                detail: SpendWiseColors.palette.name,
                onTap: () => _open(PaletteScreen(viewModel: viewModel)),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
