import 'package:flutter/widgets.dart';

import '../../../app/theme.dart';
import '../../shell/spendwise_view_model.dart';

class AccountsOrbit extends StatelessWidget {
  const AccountsOrbit({super.key, required this.viewModel});

  final SpendWiseViewModel viewModel;

  @override
  Widget build(BuildContext context) =>
      const Text('Orbit', style: SpendWiseType.title);
}
