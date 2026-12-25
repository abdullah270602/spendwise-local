import 'package:flutter/material.dart';

import '../../app/brightness_choice.dart';
import '../../app/ground.dart';
import '../../app/theme.dart';
import '../../main.dart';
import '../../widgets/chooser_kit.dart';
import '../../widgets/glaze_kit.dart';
import '../dashboard/home_preview.dart';
import '../dashboard/home_savings.dart';
import '../shell/spendwise_view_model.dart';

/// Choosing the ground the app stands on.
///
/// Built from the same parts as the palette picker, and for the same reason:
/// a row of words cannot tell you what a ground feels like carrying a real
/// amount of money at the size Home draws it. Tapping a choice repaints the
/// app under your finger, so the preview is the thing itself.
class BrightnessScreen extends StatefulWidget {
  const BrightnessScreen({super.key, required this.viewModel});

  final SpendWiseViewModel viewModel;

  @override
  State<BrightnessScreen> createState() => _BrightnessScreenState();
}

class _BrightnessScreenState extends State<BrightnessScreen> {
  SpendWiseViewModel get viewModel => widget.viewModel;

  void _choose(BrightnessChoice choice) {
    if (choice == brightnessChoice.value) return;
    viewModel.uiSetViewPreference(BrightnessChoice.preferenceKey, choice.id);
    brightnessChoice.value = choice;
    // Repaint from the root, exactly as the palette does: `ThemeData` carries
    // these colours, and so do the widgets that read `SpendWiseColors`
    // directly. `BrightnessScope` already rebuilds off the notifier above,
    // but the revision is what forces the subtree under `MaterialApp` -- the
    // pushed route this screen is sitting in included.
    paletteRevision.value++;
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final figures = homeFigures(viewModel);
    return ChooserScreen(
      title: 'Light or dark',
      preview: HomePreview(
        viewModel: viewModel,
        figures: figures,
        style: HomeSavingsStyle.fromId(
          viewModel.uiViewPreference('home_savings'),
        ),
        extra: HomeSavingsExtra.resolve(
          viewModel.uiViewPreference('home_savings_extra'),
          viewModel.uiViewPreference('home_savings'),
          legacyOn: viewModel.uiShowSavingsOnHome,
        ),
      ),
      children: [
        for (final choice in BrightnessChoice.values)
          ChoiceRow(
            title: choice.title,
            selected: choice == brightnessChoice.value,
            leading: _GroundSwatch(choice: choice),
            onTap: () => _choose(choice),
          ),
      ],
    );
  }
}

/// Each ground with a disc standing on it, glazed the way that ground
/// glazes it. System shows both, because both are answers it might give.
class _GroundSwatch extends StatelessWidget {
  const _GroundSwatch({required this.choice});

  final BrightnessChoice choice;

  @override
  Widget build(BuildContext context) {
    final grounds = switch (choice) {
      BrightnessChoice.system => Ground.all,
      BrightnessChoice.light => const [Ground.paper],
      BrightnessChoice.dark => const [Ground.graphite],
    };
    final palette = SpendWiseColors.palette;
    return Container(
      width: 52,
      height: 34,
      clipBehavior: Clip.antiAlias,
      // The one ground this screen is already standing on has to stay
      // visible against itself.
      foregroundDecoration: BoxDecoration(
        border: Border.all(color: SpendWiseColors.edge),
        borderRadius: BorderRadius.circular(10),
      ),
      decoration: BoxDecoration(borderRadius: BorderRadius.circular(10)),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final ground in grounds)
            Expanded(
              child: ColoredBox(
                color: ground.bg,
                child: Center(
                  child: Disc(
                    size: 20,
                    color: (ground.isLight ? palette.onPaper : palette).keep,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
