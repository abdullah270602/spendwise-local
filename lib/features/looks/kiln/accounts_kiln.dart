import 'package:flutter/widgets.dart';

import '../../../app/theme.dart';
import '../../shell/spendwise_view_model.dart';

class AccountsKiln extends StatelessWidget {
  const AccountsKiln({super.key, required this.viewModel});

  final SpendWiseViewModel viewModel;

  @override
  Widget build(BuildContext context) =>
      const Text('Kiln', style: SpendWiseType.title);
}
