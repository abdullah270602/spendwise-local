import 'package:flutter/material.dart';

import '../../app/palette.dart';
import '../../app/theme.dart';
import '../../main.dart';
import '../../widgets/chooser_kit.dart';
import '../../widgets/glaze_kit.dart';
import '../dashboard/home_preview.dart';
import '../dashboard/home_savings.dart';
import '../shell/spendwise_view_model.dart';

/// Choosing the three tones that carry meaning.
///
/// A row of swatches shows the colours; it does not show what they will feel
/// like carrying a real amount of money at the size Home draws it. So the
/// preview is Home itself, and tapping a palette repaints it -- the app is
/// already re-themed by the time your finger lifts, which is a truer preview
/// than any sample block.
class PaletteScreen extends StatefulWidget {
  const PaletteScreen({super.key, required this.viewModel});

  final SpendWiseViewModel viewModel;

  @override
  State<PaletteScreen> createState() => _PaletteScreenState();
}

class _PaletteScreenState extends State<PaletteScreen> {
  SpendWiseViewModel get viewModel => widget.viewModel;

  void _choose(SpendWisePalette palette) {
    if (palette.id == SpendWiseColors.palette.id) return;
    SpendWiseColors.apply(palette);
    viewModel.uiSetViewPreference('palette', palette.id);
    // Repaint from the root: ThemeData itself carries these colours.
    paletteRevision.value++;
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final figures = homeFigures(viewModel);
    return ChooserScreen(
      title: 'Colour',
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
        for (final palette in SpendWisePalette.all)
          ChoiceRow(
            title: palette.name,
            detail: palette.blurb,
            selected: palette.id == SpendWiseColors.palette.id,
            tone: SpendWiseColors.lit(palette).keep,
            leading: _Swatch(palette: palette),
            onTap: () => _choose(palette),
          ),
      ],
    );
  }
}

/// Kept, gone, and moved between your own accounts, overlapped the way discs
/// sit on Home.
class _Swatch extends StatelessWidget {
  const _Swatch({required this.palette});

  final SpendWisePalette palette;

  @override
  Widget build(BuildContext context) {
    // The swatch has to show the palette as this ground will actually draw
    // it. A row of pale dark-ground tones on paper is a picture of a
    // different app, and choosing by it means choosing blind.
    final drawn = SpendWiseColors.lit(palette);
    const size = 32.0, step = 11.0;
    return SizedBox(
      width: size / 2 + step * 2 + 4,
      height: size,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          for (final (i, tone) in [drawn.keep, drawn.spend, drawn.mine].indexed)
            Positioned(
              left: step * i - size / 4 + 3,
              child: Disc(color: tone, size: size),
            ),
        ],
      ),
    );
  }
}
