import 'package:flutter/material.dart';

import '../app/theme.dart';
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
  'Subscriptions & digital services': Icons.autorenew_rounded,
  'Health & medical': Icons.medical_services_rounded,
  'Education': Icons.school_rounded,
  'Travel': Icons.flight_rounded,
  'Self care': Icons.spa_rounded,
  'Lent out': Icons.call_made_rounded,
  'Borrowed': Icons.call_received_rounded,
  'Held for someone': Icons.back_hand_rounded,
  'Home': Icons.home_rounded,
  'Insurance': Icons.verified_user_rounded,
  'Gifts & charity': Icons.volunteer_activism_rounded,
  'Government & taxes': Icons.account_balance_rounded,
  'Cash withdrawal': Icons.payments_rounded,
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
    // The deepest tones of the ramp sink into their own tint on dark.
    final ink = Color.lerp(tone, SpendWiseColors.fg, .3)!;
    final name = category.trim();
    return ExcludeSemantics(
      child: Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: Color.lerp(SpendWiseColors.bg, tone, .18),
          borderRadius: BorderRadius.circular(size * .28),
        ),
        child: glyph != null
            ? Icon(glyph, size: size * .5, color: ink)
            : Text(
                name.isEmpty ? '' : name.characters.first.toUpperCase(),
                textScaler: TextScaler.noScaling,
                style: SpendWiseType.rowStrong.copyWith(
                  fontSize: size * .42,
                  height: 1,
                  color: ink,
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

  /// The app a payee is, when the phone has it: Foodpanda, Netflix. Only by
  /// its whole name, so a person called Ali is never AliExpress.
  SourceViewData? _shop(TransactionViewData entry) {
    if (entry.kind != TransactionKind.expense) return null;
    final words = entry.title.toLowerCase().split(RegExp(r'\s+'));
    for (var n = words.length; n > 0; n--) {
      if (_apps[words.take(n).join(' ')] case final app?) return app;
    }
    return null;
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
            Positioned(right: 0, bottom: 0, child: _ringed(_face(to, 25), 25)),
          ],
        ),
      );
    }
    final shop = _shop(entry);
    final bank = from == null ? null : _bank(from);
    return SizedBox.square(
      dimension: size,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          shop == null
              ? CategoryMark(entry.category, tone: tone, size: size)
              : AppIcon(shop, size: size),
          if (bank != null)
            Positioned(
              right: -5,
              bottom: -5,
              child: _ringed(AppIcon(bank, size: 16), 16),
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
  Widget _ringed(Widget child, double size) => DecoratedBox(
    decoration: BoxDecoration(
      color: SpendWiseColors.bg,
      borderRadius: BorderRadius.circular(size * .28 + 2),
    ),
    child: Padding(padding: const EdgeInsets.all(2), child: child),
  );
}
