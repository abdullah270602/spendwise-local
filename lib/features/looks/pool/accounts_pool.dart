import 'package:flutter/widgets.dart';

import '../../../app/theme.dart';
import '../../shell/spendwise_view_model.dart';

class AccountsPool extends StatelessWidget {
  const AccountsPool({super.key, required this.viewModel});

  final SpendWiseViewModel viewModel;

  @override
  Widget build(BuildContext context) =>
      const Text('Pool', style: SpendWiseType.title);
}
