import 'package:flutter/widgets.dart';

import '../../../app/theme.dart';
import '../month_view.dart';

class HomeDeck extends StatelessWidget {
  const HomeDeck({super.key, required this.view});

  final MonthView view;

  @override
  Widget build(BuildContext context) =>
      const Text('Deck', style: SpendWiseType.title);
}
