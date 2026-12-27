import 'package:flutter/material.dart';

import '../../widgets/chooser_kit.dart';
import '../../widgets/glaze_kit.dart';
import '../accounts/wallet/leather.dart';
import '../shell/spendwise_view_model.dart';

/// Choosing the leather of one wallet, with the other beside it: they are only
/// ever seen together.
class WalletColourScreen extends StatefulWidget {
  const WalletColourScreen({
    super.key,
    required this.viewModel,
    required this.savings,
  });

  final SpendWiseViewModel viewModel;
  final bool savings;

  @override
  State<WalletColourScreen> createState() => _WalletColourScreenState();
}

class _WalletColourScreenState extends State<WalletColourScreen> {
  void _choose(Leather leather) => setState(
    () => widget.viewModel.uiSetViewPreference(
      Leather.key(savings: widget.savings),
      leather.name,
    ),
  );

  @override
  Widget build(BuildContext context) {
    Leather.wear(widget.viewModel);
    final worn = widget.savings ? Leather.savings : Leather.everyday;
    return ChooserScreen(
      title: widget.savings ? 'Savings wallet' : 'Everyday wallet',
      preview: ExcludeSemantics(
        child: Row(
          children: [
            Expanded(child: _Wallet(savings: false, leather: Leather.everyday)),
            const SizedBox(width: 16),
            Expanded(child: _Wallet(savings: true, leather: Leather.savings)),
          ],
        ),
      ),
      children: [
        for (final leather in Leather.values)
          ChoiceRow(
            title: leather.title,
            selected: leather == worn,
            leading: Disc(color: leather.color, size: 32),
            onTap: () => _choose(leather),
          ),
      ],
    );
  }
}

/// A closed wallet as Accounts draws it, at its own size and then made small.
class _Wallet extends StatelessWidget {
  const _Wallet({required this.savings, required this.leather});

  final bool savings;

  /// What it is drawn with, so that another choice draws it again.
  final Leather leather;

  @override
  Widget build(BuildContext context) {
    const cut = WalletCut(330);
    final ratio = MediaQuery.devicePixelRatioOf(context) * .6;
    return FittedBox(
      child: Padding(
        padding: const EdgeInsets.only(bottom: 24),
        child: SizedBox(
          width: cut.width,
          height: cut.rim + cut.front.height,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Positioned(
                left: 0,
                right: 0,
                height: cut.front.height * .5,
                child: CustomPaint(
                  painter: WalletBack(ratio, savings: savings),
                ),
              ),
              Positioned.fill(
                top: cut.rim,
                child: CustomPaint(
                  painter: WalletFront(
                    ratio,
                    savings: savings,
                    words: savings ? 'SAVINGS' : 'EVERYDAY',
                    type: 14,
                  ),
                  foregroundPainter: WalletStrap(
                    ratio,
                    savings: savings,
                    turn: () => 0,
                    sunk: () => 0,
                    moves: kAlwaysDismissedAnimation,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
