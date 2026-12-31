import 'package:flutter/material.dart';

import '../app/theme.dart';
import '../core/brands.dart';
import '../domain/categories/category_classifier.dart' show digitalServices;
import '../features/accounts/account_mark.dart';
import '../features/shell/spendwise_view_model.dart';

/// The app's own categories. One the owner added goes by its first letter.
const _glyphs = <String, IconData>{
  'Food & dining': Icons.restaurant_rounded,
  'Groceries': Icons.shopping_cart_rounded,
  'Shopping': Icons.shopping_bag_rounded,
  'Transport': Icons.directions_car_rounded,
  'Bills & utilities': Icons.bolt_rounded,
  'Entertainment': Icons.movie_rounded,
  digitalServices: Icons.cloud_rounded,
  'Dev': Icons.terminal_rounded,
  'Gaming': Icons.sports_esports_rounded,
  'Health & medical': Icons.medical_services_rounded,
  'Education': Icons.school_rounded,
  'Travel': Icons.flight_rounded,
  'Self care': Icons.spa_rounded,
  'Gym': Icons.fitness_center_rounded,
  'Family': Icons.family_restroom_rounded,
  'Lent out': Icons.call_made_rounded,
  'Borrowed': Icons.call_received_rounded,
  'Held for someone': Icons.back_hand_rounded,
  'Home': Icons.home_rounded,
  'Insurance': Icons.verified_user_rounded,
  'Gifts & charity': Icons.volunteer_activism_rounded,
  'Government & taxes': Icons.account_balance_rounded,
  'Cash withdrawal': Icons.payments_rounded,
  'Fines': Icons.gavel_rounded,
  'Fees': Icons.percent_rounded,
  'Income': Icons.south_west_rounded,
  'Transfer': Icons.swap_horiz_rounded,
  'Between your accounts': Icons.swap_horiz_rounded,
  'Balance adjustment': Icons.tune_rounded,
  'Other': Icons.category_rounded,
};

/// What a category looks like wherever one stands at the head of a row.
class CategoryMark extends StatelessWidget {
  const CategoryMark(
    this.category, {
    super.key,
    required this.tone,
    this.size = 40,
  });

  final String category;
  final Color tone;
  final double size;

  @override
  Widget build(BuildContext context) {
    final glyph = _glyphs[category];
    final name = category.trim();
    return ExcludeSemantics(
      child: SizedBox.square(
        dimension: size,
        child: Center(
          child: glyph != null
              ? Icon(glyph, size: size * .65, color: tone)
              : Text(
                  name.isEmpty ? '' : name.characters.first.toUpperCase(),
                  textScaler: TextScaler.noScaling,
                  style: SpendWiseType.title.copyWith(
                    fontSize: size * .55,
                    height: 1,
                    color: tone,
                  ),
                ),
        ),
      ),
    );
  }
}

/// The faces of ledger entries: what it was, and which account it touched.
///
/// Made once per list, because reading the phone's apps for every row is the
/// slow part.
class EntryMarks {
  EntryMarks(this._viewModel)
    : _apps = {
        for (final app in _viewModel.sources)
          if (app.iconPng != null && app.label.trim().length > 3)
            app.label.trim().toLowerCase(): app,
      },
      _accounts = {
        for (final account in _viewModel.accounts) account.id: account,
      };

  static const size = 40.0;

  final SpendWiseViewModel _viewModel;
  final Map<String, SourceViewData> _apps;
  final Map<String, AccountViewData> _accounts;
  final _banks = <String, SourceViewData?>{};

  SourceViewData? _bank(AccountViewData account) =>
      _banks.putIfAbsent(account.id, () => accountApp(_viewModel, account));

  /// The payee's own icon: one of the companies everybody knows, or an app on
  /// the phone that goes by exactly this name.
  ImageProvider? _company(TransactionViewData entry) {
    if (entry.kind == TransactionKind.transfer) return null;
    if (brandAsset(entry.title) case final asset?) return AssetImage(asset);
    final app = _apps[entry.title.trim().toLowerCase()];
    return app == null ? null : MemoryImage(app.iconPng!);
  }

  Widget of(TransactionViewData entry, Color tone) {
    final from = _accounts[entry.accountId];
    final to = _accounts[entry.toAccountId];
    // A move between two accounts is drawn as the two of them.
    if (entry.kind == TransactionKind.transfer && from != null && to != null) {
      return SizedBox.square(
        dimension: size,
        child: Stack(
          children: [
            _face(from, 25),
            Positioned(right: 0, bottom: 0, child: _ringed(_face(to, 25))),
          ],
        ),
      );
    }
    final company = _company(entry);
    final bank = from == null ? null : _bank(from);
    return SizedBox.square(
      dimension: size,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          company == null
              ? CategoryMark(entry.category, tone: tone, size: size)
              : IconFace(company, size: size),
          if (bank != null)
            Positioned(
              right: -5,
              bottom: -5,
              child: _ringed(AppIcon(bank, size: 16)),
            ),
        ],
      ),
    );
  }

  Widget _face(AccountViewData account, double size) =>
      switch (_bank(account)) {
        final app? => AppIcon(app, size: size),
        null => AccountLetter(account, size: size),
      };

  /// Cut out of what it overlaps by a line of the page's own colour.
  Widget _ringed(Widget child) => DecoratedBox(
    decoration: BoxDecoration(
      color: SpendWiseColors.bg,
      shape: BoxShape.circle,
    ),
    child: Padding(padding: const EdgeInsets.all(2), child: child),
  );
}
