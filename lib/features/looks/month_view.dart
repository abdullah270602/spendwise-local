import 'package:flutter/widgets.dart';

import '../dashboard/home_savings.dart';
import '../dashboard/month_trail.dart';
import '../shell/spendwise_view_model.dart';

/// Everything the top of Home has to say, for whichever look is drawing it.
@immutable
class MonthView {
  const MonthView({
    required this.viewModel,
    required this.figures,
    required this.trail,
    required this.days,
    required this.style,
    required this.height,
    required this.day,
    required this.onDay,
  });

  final SpendWiseViewModel viewModel;
  final HomeFigures figures;

  /// One evening per day so far; the last is [figures] itself.
  final List<DayClose> trail;

  /// Days the whole period has, including those still to come.
  final int days;
  final HomeSavingsStyle style;

  /// How tall the picture is asked to be. A look may take more.
  final double height;

  /// The day being held, or null for the period as it stands.
  final int? day;
  final ValueChanged<int?> onDay;

  DayClose? get held =>
      day == null || day! >= trail.length ? null : trail[day!];

  /// Received and spent up to the held day, or for the whole period.
  int get received => held == null
      ? figures.received
      : trail.take(day! + 1).fold(0, (sum, item) => sum + item.received);
  int get spent => held == null
      ? figures.spent
      : trail.take(day! + 1).fold(0, (sum, item) => sum + item.spent);
  int get kept => held?.kept ?? figures.kept;
  int get saved => held?.saved ?? figures.saved;

  /// Whether anything has come in. Asked of the period, never of the day.
  bool get hasShare => figures.received > 0;
}
