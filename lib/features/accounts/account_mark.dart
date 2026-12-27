import 'package:flutter/material.dart';

import '../../app/ground.dart';
import '../../app/theme.dart';
import '../../widgets/glaze_kit.dart';
import '../shell/spendwise_view_model.dart';
import 'wallet/banknote.dart';
import 'wallet/card_tint.dart';

/// The app whose icon stands for an account, or null when none does.
///
/// The icon is the one the phone already has, read from the installed app, so
/// it is the bank's own and current, and no bank's artwork ships in SpendWise.
/// What the owner picked wins; then the app its alerts come from; then an
/// installed app that goes by the same name.
SourceViewData? accountApp(
  SpendWiseViewModel viewModel,
  AccountViewData account,
) {
  final apps = [
    for (final app in viewModel.sources)
      if (app.iconPng != null) app,
  ];
  if (apps.isEmpty) return null;
  SourceViewData? named(bool Function(SourceViewData app) test) =>
      apps.where(test).firstOrNull;

  final picked = viewModel.uiViewPreference('account_icon_${account.id}');
  if (picked == 'none') return null;
  if (picked != null) {
    if (named((app) => app.packageName == picked) case final app?) return app;
  }
  for (final source in account.sources) {
    // A text message is from everyone; its app says nothing about the bank.
    if (viewModel.uiIsSharedSource(source.packageName)) continue;
    if (named((app) => app.packageName == source.packageName) case final app?) {
      return app;
    }
  }
  // The first word of either is the brand: "Meezan Current", "SadaPay".
  if (account.isCash) return null;
  final brands = {
    for (final words in [account.institution, account.name])
      if (_plain(words.trim().split(RegExp(r'\s+')).first) case final brand
          when brand.length >= 3 && !_generic.contains(brand))
        brand,
  };
  return named((app) {
    final label = _plain(app.label);
    return brands.any(label.startsWith);
  });
}

const _generic = {
  'bank', 'cash', 'card', 'credit', 'savings', 'saving', 'current', 'wallet',
  'everyday', 'emergency', 'main', 'account', 'the', 'new', 'old', 'home', //
};

String _plain(String text) =>
    text.toLowerCase().replaceAll(RegExp('[^a-z0-9]'), '');

/// An account's face: its bank's own icon, or what
/// [AccountLetter] draws when the phone has no such app.
class AccountMark extends StatelessWidget {
  const AccountMark({
    super.key,
    required this.viewModel,
    required this.account,
    this.size = 40,
  });

  final SpendWiseViewModel viewModel;
  final AccountViewData account;
  final double size;

  @override
  Widget build(BuildContext context) =>
      switch (accountApp(viewModel, account)) {
        final app? => AppIcon(app, size: size),
        null => AccountLetter(account, size: size),
      };
}

/// A company's own icon, always a circle whatever shape it came in.
class IconFace extends StatelessWidget {
  const IconFace(this.image, {super.key, required this.size});

  final ImageProvider image;
  final double size;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: Container(
      width: size,
      height: size,
      clipBehavior: Clip.antiAlias,
      decoration: const BoxDecoration(shape: BoxShape.circle),
      // A white icon on a white page still needs an edge.
      foregroundDecoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(color: SpendWiseColors.fg.withValues(alpha: .08)),
      ),
      child: Image(
        image: image,
        fit: BoxFit.cover,
        gaplessPlayback: true,
        filterQuality: FilterQuality.medium,
        errorBuilder: (_, _, _) => const SizedBox.shrink(),
      ),
    ),
  );
}

/// An installed app's own icon.
class AppIcon extends StatelessWidget {
  const AppIcon(this.app, {super.key, required this.size});

  final SourceViewData app;
  final double size;

  @override
  Widget build(BuildContext context) =>
      IconFace(MemoryImage(app.iconPng!), size: size);
}

/// An account with no app on the phone: banknotes if it is cash, otherwise its
/// first letter on a disc of its card's colour.
class AccountLetter extends StatelessWidget {
  const AccountLetter(this.account, {super.key, required this.size});

  final AccountViewData account;
  final double size;

  @override
  Widget build(BuildContext context) {
    if (account.isCash) {
      return ExcludeSemantics(
        child: CustomPaint(
          size: Size.square(size),
          painter: _CashPainter(account.currency),
        ),
      );
    }
    final name = account.name.trim();
    final color = cardColor(accountTint(account), depth: .17);
    return ExcludeSemantics(
      child: Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              Color.lerp(color, Colors.white, .1)!,
              Color.lerp(color, Colors.black, .1)!,
            ],
          ),
          border: Border.all(color: Colors.white.withValues(alpha: .16)),
        ),
        child: Text(
          name.isEmpty ? '' : name.characters.first.toUpperCase(),
          textScaler: TextScaler.noScaling,
          style: SpendWiseType.rowStrong.copyWith(
            fontSize: size * .48,
            letterSpacing: 0,
            height: 1,
            color: Colors.white,
          ),
        ),
      ),
    );
  }
}

/// Cash: a banknote and a coin on a disc, solid like the app icons it stands
/// beside, in the colour of its currency's notes. Below a thumbnail's size the
/// second note goes, and the rest grows.
class _CashPainter extends CustomPainter with GroundAware {
  _CashPainter(this.currency);

  final String currency;

  @override
  void paint(Canvas canvas, Size size) {
    final small = size.width < 22;
    final tone = noteTone(currency);
    final disc = noteDisc(currency);
    final paper = Color.lerp(tone, Colors.white, .72)!;
    final gold = Color.lerp(SpendWiseColors.palette.mine, Colors.white, .12)!;
    // Drawn on a disc forty across.
    canvas
      ..save()
      ..scale(size.width / 40)
      ..drawCircle(
        const Offset(20, 20),
        20,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              Color.lerp(disc, Colors.white, .12)!,
              Color.lerp(disc, Colors.black, .12)!,
            ],
          ).createShader(const Rect.fromLTWH(0, 0, 40, 40)),
      )
      ..save()
      ..translate(19, small ? 18.5 : 18.8)
      ..rotate(-.17);
    final note = RRect.fromRectAndRadius(
      Rect.fromCenter(
        center: Offset.zero,
        width: small ? 27 : 25,
        height: small ? 16 : 14.2,
      ),
      const Radius.circular(2.4),
    );
    if (!small) {
      canvas
        ..drawRRect(
          note.shift(const Offset(0, -4.4)),
          Paint()..color = Color.lerp(disc, paper, .58)!,
        )
        ..drawRRect(note.inflate(1), Paint()..color = disc);
    }
    canvas
      ..drawRRect(note, Paint()..color = paper)
      ..drawCircle(
        Offset.zero,
        small ? 4.4 : 3.5,
        Paint()..color = Color.lerp(disc, Colors.black, .1)!,
      );
    if (!small) {
      for (final x in [-8.2, 8.2]) {
        canvas.drawCircle(Offset(x, 0), 1.1, Paint()..color = disc);
      }
    }
    const coin = Offset(28, 27.6);
    canvas
      ..restore()
      ..drawCircle(coin, small ? 8.6 : 7.4, Paint()..color = disc)
      ..drawCircle(coin, small ? 6.4 : 5.8, Paint()..color = gold);
    if (!small) {
      canvas.drawCircle(
        coin,
        3.6,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.1
          ..color = Color.lerp(gold, Ground.graphite.bg, .42)!,
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_CashPainter old) =>
      groundMoved(old) || old.currency != currency;
}

/// Picks which installed app's icon stands for [account].
Future<void> chooseAccountIcon(
  BuildContext context,
  SpendWiseViewModel viewModel,
  AccountViewData account,
) async {
  final current = accountApp(viewModel, account)?.packageName;
  final apps = [
    for (final app in viewModel.sources)
      if (app.iconPng != null) app,
  ];
  final picked = await showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    useSafeArea: true,
    builder: (context) =>
        _IconSheet(account: account, apps: apps, current: current),
  );
  if (picked != null) {
    viewModel.uiSetViewPreference('account_icon_${account.id}', picked);
  }
}

class _IconSheet extends StatefulWidget {
  const _IconSheet({
    required this.account,
    required this.apps,
    required this.current,
  });

  final AccountViewData account;

  final List<SourceViewData> apps;
  final String? current;

  @override
  State<_IconSheet> createState() => _IconSheetState();
}

class _IconSheetState extends State<_IconSheet> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final apps = [
      for (final app in widget.apps)
        if (app.label.toLowerCase().contains(_query.toLowerCase())) app,
    ];
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: .8,
      maxChildSize: .95,
      builder: (context, controller) => CustomScrollView(
        controller: controller,
        slivers: [
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 12),
            sliver: SliverList.list(
              children: [
                const Text('Icon', style: SpendWiseType.title),
                const SizedBox(height: 4),
                Text('From the apps on this phone.', style: SpendWiseType.body),
                const SizedBox(height: 16),
                TextField(
                  onChanged: (text) => setState(() => _query = text),
                  decoration: const InputDecoration(hintText: 'Search apps'),
                ),
              ],
            ),
          ),
          if (_query.isEmpty)
            SliverToBoxAdapter(
              child: _row(
                widget.account.isCash
                    ? 'No icon, draw banknotes'
                    : 'No icon, use its letter',
                AccountLetter(widget.account, size: 36),
                'none',
              ),
            ),
          SliverList.builder(
            itemCount: apps.length,
            itemBuilder: (context, i) => _row(
              apps[i].label,
              AppIcon(apps[i], size: 36),
              apps[i].packageName,
            ),
          ),
          SliverPadding(
            padding: EdgeInsets.only(
              bottom: 24 + MediaQuery.viewPaddingOf(context).bottom,
            ),
          ),
        ],
      ),
    );
  }

  Widget _row(String label, Widget icon, String value) {
    final chosen = value == (widget.current ?? 'none');
    return Semantics(
      selected: chosen,
      button: true,
      child: Pressable(
        onTap: () => Navigator.pop(context, value),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 8),
          child: Row(
            children: [
              icon,
              const SizedBox(width: 14),
              Expanded(child: Text(label, style: SpendWiseType.row)),
              if (chosen)
                Icon(
                  Icons.check_rounded,
                  size: 20,
                  color: SpendWiseColors.keep,
                ),
            ],
          ),
        ),
      ),
    );
  }
}
