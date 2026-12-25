import 'package:flutter/material.dart';

import '../../app/theme.dart';
import '../../widgets/glaze_kit.dart';
import '../shell/spendwise_view_model.dart';
import 'looks.dart';

/// Steps through the looks of the screen it floats over. The name in the
/// middle plays the entrance again.
class LookSwitcher extends StatelessWidget {
  const LookSwitcher({
    super.key,
    required this.viewModel,
    required this.screen,
    required this.onReplay,
  });

  final SpendWiseViewModel viewModel;
  final String screen;
  final VoidCallback onReplay;

  @override
  Widget build(BuildContext context) {
    final look = Look.of(viewModel, screen)!;
    void step(int by) => viewModel.uiSetViewPreference(
      'look_$screen',
      Look.values[(look.index + by) % Look.values.length].name,
    );
    return Material(
      color: SpendWiseColors.fg,
      shape: const StadiumBorder(),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _arrow(Icons.chevron_left_rounded, 'Previous look', () => step(-1)),
          Pressable(
            onTap: onReplay,
            child: SizedBox(
              width: 116,
              height: 40,
              child: Center(
                child: Text(
                  '${look.label}  ${look.index + 1}/${Look.values.length}',
                  textScaler: TextScaler.noScaling,
                  style: SpendWiseType.rowStrong.copyWith(
                    fontSize: 13,
                    color: SpendWiseColors.bg,
                  ),
                ),
              ),
            ),
          ),
          _arrow(Icons.chevron_right_rounded, 'Next look', () => step(1)),
        ],
      ),
    );
  }

  Widget _arrow(IconData icon, String tooltip, VoidCallback onTap) =>
      IconButton(
        onPressed: onTap,
        tooltip: tooltip,
        icon: Icon(icon, size: 22, color: SpendWiseColors.bg),
      );
}
