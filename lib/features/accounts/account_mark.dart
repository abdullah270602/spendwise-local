import 'package:flutter/material.dart';

import '../../app/theme.dart';
import '../../widgets/glaze_kit.dart';
import '../shell/spendwise_view_model.dart';
import 'account_plates.dart';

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

/// An account's face: its bank's own icon, or its first letter glazed in the
/// account's colour when the phone has no such app.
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

/// An account with no app on the phone: its first letter, in its own tone.
class AccountLetter extends StatelessWidget {
  const AccountLetter(this.account, {super.key, required this.size});

  final AccountViewData account;
  final double size;

  @override
  Widget build(BuildContext context) {
    final tone = accountTone(account);
    final name = account.name.trim();
    return ExcludeSemantics(
      child: Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: Color.lerp(SpendWiseColors.bg, tone, .24),
          shape: BoxShape.circle,
        ),
        child: Text(
          name.isEmpty ? '' : name.characters.first.toUpperCase(),
          textScaler: TextScaler.noScaling,
          style: SpendWiseType.rowStrong.copyWith(
            fontSize: size * .44,
            height: 1,
            color: tone,
          ),
        ),
      ),
    );
  }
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
    builder: (context) => _IconSheet(apps: apps, current: current),
  );
  if (picked != null) {
    viewModel.uiSetViewPreference('account_icon_${account.id}', picked);
  }
}

class _IconSheet extends StatefulWidget {
  const _IconSheet({required this.apps, required this.current});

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
              child: _row('No icon, use its letter', null, 'none'),
            ),
          SliverList.builder(
            itemCount: apps.length,
            itemBuilder: (context, i) => _row(
              apps[i].label,
              Image.memory(apps[i].iconPng!, gaplessPlayback: true),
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

  Widget _row(String label, Widget? icon, String value) {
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
              SizedBox.square(
                dimension: 36,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child:
                      icon ??
                      ColoredBox(
                        color: SpendWiseColors.fg.withValues(alpha: .08),
                      ),
                ),
              ),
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
