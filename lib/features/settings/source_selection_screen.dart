import 'package:flutter/material.dart';
import 'package:intl/intl.dart' show DateFormat;

import '../../app/theme.dart';
import '../../widgets/shape_kit.dart';
import '../../widgets/spendwise_components.dart';
import '../shell/spendwise_view_model.dart';

class SourceSelectionScreen extends StatefulWidget {
  const SourceSelectionScreen({super.key, required this.viewModel});
  final SpendWiseViewModel viewModel;

  @override
  State<SourceSelectionScreen> createState() => _SourceSelectionScreenState();
}

class _SourceSelectionScreenState extends State<SourceSelectionScreen> {
  final _search = TextEditingController();
  final _pending = <String>{};
  final _optimistic = <String, bool>{};

  @override
  void initState() {
    super.initState();
    widget.viewModel.addListener(_modelChanged);
  }

  @override
  void didUpdateWidget(covariant SourceSelectionScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.viewModel != widget.viewModel) {
      oldWidget.viewModel.removeListener(_modelChanged);
      widget.viewModel.addListener(_modelChanged);
    }
  }

  @override
  void dispose() {
    widget.viewModel.removeListener(_modelChanged);
    _search.dispose();
    super.dispose();
  }

  void _modelChanged() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final query = _search.text.trim().toLowerCase();
    final all = widget.viewModel.sources;
    final matching = all.where((source) {
      if (query.isEmpty) return true;
      return source.label.toLowerCase().contains(query) ||
          source.packageName.toLowerCase().contains(query);
    }).toList();
    // What you already trust comes first. The device lists a hundred apps and
    // the handful you enabled are the ones you came back to check.
    final on = matching.where(_isEnabled).toList();
    final off = matching.where((source) => !_isEnabled(source)).toList();
    final enabledCount = all.where(_isEnabled).length;

    return Scaffold(
      appBar: AppBar(title: const Text('Notification sources')),
      body: CustomScrollView(
        slivers: [
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(
              SpendWiseTheme.gutter,
              8,
              SpendWiseTheme.gutter,
              14,
            ),
            sliver: SliverList.list(
              children: [
                Text(
                  'Only the apps you switch on are read. SpendWise never sees '
                  'the rest.',
                  style: SpendWiseType.body,
                ),
                if (!widget.viewModel.notificationAccessGranted) ...[
                  const SizedBox(height: 16),
                  Card(
                    child: ListTile(
                      leading: const Icon(
                        Icons.notifications_off_outlined,
                        size: 22,
                      ),
                      title: const Text('Notification access is off'),
                      subtitle: const Text('Reading starts once it is on.'),
                      trailing: TextButton(
                        onPressed: widget.viewModel.requestNotificationAccess,
                        child: const Text('Turn on'),
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: 16),
                TextField(
                  controller: _search,
                  textInputAction: TextInputAction.search,
                  decoration: InputDecoration(
                    hintText: 'Search apps',
                    prefixIcon: Icon(
                      Icons.search_rounded,
                      size: 20,
                      color: SpendWiseColors.dim,
                    ),
                    suffixIcon: _search.text.isEmpty
                        ? null
                        : IconButton(
                            tooltip: 'Clear search',
                            onPressed: _clearSearch,
                            icon: const Icon(Icons.close_rounded, size: 20),
                          ),
                  ),
                  onChanged: (_) => setState(() {}),
                ),
              ],
            ),
          ),
          if (all.isEmpty)
            const SliverToBoxAdapter(
              child: RestState(
                headline: 'No apps found.',
                detail:
                    'Install a banking, wallet or messaging app, then come '
                    'back.',
              ),
            )
          else if (matching.isEmpty)
            SliverToBoxAdapter(
              child: RestState(
                headline: 'No app by that name.',
                detail: 'A package name works too.',
                action: OutlinedButton(
                  onPressed: _clearSearch,
                  child: const Text('Clear search'),
                ),
              ),
            )
          else ...[
            // What you already trust comes first. The device lists a hundred
            // apps and the handful you enabled are the ones you came back to
            // check.
            if (on.isNotEmpty)
              ..._group(
                query.isEmpty ? '$enabledCount switched on' : 'Switched on',
                on,
              ),
            if (off.isNotEmpty)
              ..._group(on.isEmpty ? 'On this phone' : 'Everything else', off),
          ],
          SliverToBoxAdapter(
            child: SizedBox(
              height: 32 + MediaQuery.viewPaddingOf(context).bottom,
            ),
          ),
        ],
      ),
    );
  }

  void _clearSearch() {
    _search.clear();
    setState(() {});
  }

  /// The same card the rest of Settings is made of, built row by row because
  /// a phone can have two hundred apps on it.
  List<Widget> _group(String title, List<SourceViewData> sources) => [
    SliverToBoxAdapter(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          SpendWiseTheme.gutter + 16,
          22,
          SpendWiseTheme.gutter,
          8,
        ),
        child: SectionHeading(title),
      ),
    ),
    SliverPadding(
      padding: const EdgeInsets.symmetric(horizontal: SpendWiseTheme.gutter),
      sliver: DecoratedSliver(
        decoration: BoxDecoration(
          color: SpendWiseColors.surfaceRaised,
          borderRadius: SpendWiseRadius.panel,
        ),
        sliver: SliverPadding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          sliver: SliverList.builder(
            itemCount: sources.length,
            itemBuilder: (context, index) => Material(
              key: ValueKey(sources[index].packageName),
              type: MaterialType.transparency,
              child: _sourceTile(sources[index]),
            ),
          ),
        ),
      ),
    ),
  ];

  Widget _sourceTile(SourceViewData source) {
    final waiting = _pending.contains(source.packageName);
    return Semantics(
      toggled: _isEnabled(source),
      label: '${source.label} notification source',
      child: SwitchListTile(
        secondary: _SourceIcon(source: source),
        title: Text(source.label, maxLines: 2, overflow: TextOverflow.ellipsis),
        subtitle: _isEnabled(source)
            ? Text(
                _status(source),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              )
            : null,
        value: _isEnabled(source),
        onChanged: waiting ? null : (enabled) => _toggle(source, enabled),
      ),
    );
  }

  bool _isEnabled(SourceViewData source) =>
      _optimistic[source.packageName] ?? source.enabled;

  Future<void> _toggle(SourceViewData source, bool enabled) async {
    setState(() {
      _pending.add(source.packageName);
      _optimistic[source.packageName] = enabled;
    });
    try {
      await widget.viewModel.setSourceEnabled(source.packageName, enabled);
      if (!mounted) return;
      setState(() {
        _pending.remove(source.packageName);
        _optimistic.remove(source.packageName);
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _pending.remove(source.packageName);
        _optimistic.remove(source.packageName);
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Could not ${enabled ? 'enable' : 'disable'} ${source.label}. Try again.',
          ),
          action: SnackBarAction(
            label: 'Retry',
            onPressed: () => _toggle(source, enabled),
          ),
        ),
      );
    }
  }

  static String _status(SourceViewData source) {
    final health = switch (source.health) {
      SourceHealth.healthy => 'Being read',
      SourceHealth.idle => 'Nothing from it yet',
      SourceHealth.stale => 'Quiet lately',
      SourceHealth.permissionRequired => 'Waiting for notification access',
      SourceHealth.error => 'Needs attention',
    };
    final last = source.lastSeenAt == null
        ? ''
        : ', last on ${DateFormat('d MMM').format(source.lastSeenAt!)}';
    final detail = source.statusDetail.isEmpty
        ? ''
        : ' · ${source.statusDetail}';
    return '$health$last$detail';
  }
}

class _SourceIcon extends StatelessWidget {
  const _SourceIcon({required this.source});
  final SourceViewData source;

  @override
  Widget build(BuildContext context) => Container(
    width: 40,
    height: 40,
    clipBehavior: Clip.antiAlias,
    decoration: BoxDecoration(
      color: SpendWiseColors.bg,
      borderRadius: BorderRadius.circular(12),
    ),
    child: source.iconPng == null
        ? _fallback
        : Image.memory(
            source.iconPng!,
            fit: BoxFit.cover,
            errorBuilder: (_, _, _) => _fallback,
          ),
  );

  Widget get _fallback =>
      Icon(_fallbackIcon(source), color: SpendWiseColors.dim, size: 20);

  static IconData _fallbackIcon(SourceViewData source) {
    final package = source.packageName.toLowerCase();
    if (package.contains('messag')) return Icons.sms_outlined;
    if (package.contains('bank')) return Icons.account_balance_outlined;
    return Icons.notifications_outlined;
  }
}
