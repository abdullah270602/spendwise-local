import 'package:flutter/widgets.dart';

import '../../../app/theme.dart';
import '../../shell/spendwise_view_model.dart';

class AccountsDeck extends StatelessWidget {
  const AccountsDeck({super.key, required this.viewModel});

  final SpendWiseViewModel viewModel;

  @override
  Widget build(BuildContext context) =>
      const Text('Deck', style: SpendWiseType.title);
}
