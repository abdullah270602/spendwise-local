import 'package:flutter/material.dart';

import '../../../app/theme.dart';
import '../../../widgets/shape_kit.dart';
import '../../dashboard/dashboard_screen.dart';
import '../../dashboard/home_savings.dart';
import '../month_view.dart';
import 'corridor.dart';

/// Home as a corridor: every day a thick plate, as tall as what was still
/// yours that evening, today at the front and the first day at the far end.
class HomeDeck extends StatelessWidget {
  const HomeDeck({super.key, required this.view});

  final MonthView view;

  @override
  Widget build(BuildContext context) {
    final MonthView(:figures, :trail, :style, :held, :hasShare) = view;
    const side = EdgeInsets.symmetric(horizontal: SpendWiseTheme.gutter);
    final brisk = held != null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: side.copyWith(top: 22),
          child: hasShare
              ? MonthHeadline(
                  kept: view.kept,
                  savedMinor: view.saved,
                  setsSavingAside: style.setsSavingAside,
                  on: held == null ? null : dayName(held.day),
                  large: true,
                )
              : _Gone(
                  label: held == null
                      ? 'Gone so far'
                      : 'Gone by ${dayName(held.day)}',
                  minor: view.spent,
                  brisk: brisk,
                ),
        ),
        const SizedBox(height: 10),
        Semantics(
          container: true,
          label: hasShare
              ? 'Of ${formatMinor(figures.received)} received, '
                    '${formatMinor(figures.kept)} is still yours and '
                    '${formatMinor(figures.spent)} was spent.'
              : '${formatMinor(figures.spent)} has gone out and nothing has '
                    'come in.',
          child: Corridor(
            trail: trail,
            height: view.height * 1.24,
            setsSavingAside: style.setsSavingAside,
            showsSaving: style == HomeSavingsStyle.divided,
            onDay: view.onDay,
            describe: (i) =>
                '${dayName(trail[i].day)}, '
                '${formatMinor(trail[i].kept, signed: trail[i].kept < 0, cents: false)}'
                ' still yours',
          ),
        ),
        const SizedBox(height: 16),
        Padding(
          padding: side,
          child: hasShare
              ? MonthLegend(
                  received: view.received,
                  kept: view.kept,
                  spent: view.spent,
                  savedMinor: view.saved,
                  setsSavingAside: style.setsSavingAside,
                  namesTheSaving: style.namesTheSaving,
                  brisk: brisk,
                )
              : Text(
                  'Nothing has come in yet, so there is no share to show. '
                  'It appears once money arrives.',
                  style: SpendWiseType.body,
                ),
        ),
      ],
    );
  }
}

/// The headline before anything has come in: only what has left.
class _Gone extends StatelessWidget {
  const _Gone({required this.label, required this.minor, required this.brisk});

  final String label;
  final int minor;
  final bool brisk;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Eyebrow(label),
      const SizedBox(height: 4),
      FittedBox(
        fit: BoxFit.scaleDown,
        alignment: Alignment.centerLeft,
        child: AnimatedMinor(
          minor,
          cents: false,
          duration: Duration(milliseconds: brisk ? 160 : 800),
          style: SpendWiseType.hero.copyWith(color: SpendWiseColors.spend),
        ),
      ),
    ],
  );
}
