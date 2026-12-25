import 'package:flutter/material.dart';

import '../../app/category_tones.dart';
import '../../app/theme.dart';
import '../../core/brands.dart';
import '../../domain/subscriptions/subscription.dart';
import '../accounts/account_mark.dart';
import '../shell/spendwise_view_model.dart';

/// The faces of subscriptions: the company's own icon, or its first letter.
/// A letter rather than the category's glyph, because most of them share one
/// category and would share one picture.
///
/// Made once per screen, like `EntryMarks`.
class SubscriptionFaces {
  SubscriptionFaces(this._viewModel)
    : _apps = {
        for (final app in _viewModel.sources)
          if (app.iconPng != null && app.label.trim().length > 3)
            app.label.trim().toLowerCase(): app,
      };

  final SpendWiseViewModel _viewModel;
  final Map<String, SourceViewData> _apps;

  Widget of(Subscription item, {double size = 40}) {
    final asset = brandAsset(item.name) ?? brandAsset(item.charges.last.payee);
    if (asset != null) return IconFace(AssetImage(asset), size: size);
    if (_apps[item.name.trim().toLowerCase()] case final app?) {
      return AppIcon(app, size: size);
    }
    final category = item.charges.last.category;
    final tone = _viewModel.tonesFor([category]).of(category);
    final name = item.name.trim();
    return ExcludeSemantics(
      child: Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: Color.lerp(SpendWiseColors.bg, tone, .26),
          shape: BoxShape.circle,
        ),
        child: Text(
          name.isEmpty ? '' : name.characters.first.toUpperCase(),
          textScaler: TextScaler.noScaling,
          style: SpendWiseType.rowStrong.copyWith(
            fontSize: size * .46,
            height: 1,
            color: tone,
          ),
        ),
      ),
    );
  }

  AccountViewData? account(Subscription item) => _viewModel.accounts
      .where((account) => account.id == item.charges.last.accountId)
      .firstOrNull;

  /// With the bank that pays for it on the corner, as the ledger draws it.
  Widget withBank(Subscription item, {double size = 40}) {
    final bank = switch (account(item)) {
      final account? => accountApp(_viewModel, account),
      null => null,
    };
    return Stack(
      clipBehavior: Clip.none,
      children: [
        of(item, size: size),
        if (bank != null)
          Positioned(
            right: -5,
            bottom: -5,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: SpendWiseColors.bg,
                shape: BoxShape.circle,
              ),
              child: Padding(
                padding: const EdgeInsets.all(2),
                child: AppIcon(bank, size: size * .4),
              ),
            ),
          ),
      ],
    );
  }
}
