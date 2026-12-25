import 'package:flutter/widgets.dart';

import '../../../app/theme.dart';
import '../month_view.dart';

class HomeOrbit extends StatelessWidget {
  const HomeOrbit({super.key, required this.view});

  final MonthView view;

  @override
  Widget build(BuildContext context) =>
      const Text('Orbit', style: SpendWiseType.title);
}
