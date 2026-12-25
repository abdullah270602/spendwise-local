import 'package:flutter/widgets.dart';

import '../../../app/theme.dart';
import '../month_view.dart';

class HomePool extends StatelessWidget {
  const HomePool({super.key, required this.view});

  final MonthView view;

  @override
  Widget build(BuildContext context) =>
      const Text('Pool', style: SpendWiseType.title);
}
