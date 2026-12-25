import 'package:flutter/widgets.dart';

import '../../../app/theme.dart';
import '../month_view.dart';

class HomeKiln extends StatelessWidget {
  const HomeKiln({super.key, required this.view});

  final MonthView view;

  @override
  Widget build(BuildContext context) =>
      const Text('Kiln', style: SpendWiseType.title);
}
