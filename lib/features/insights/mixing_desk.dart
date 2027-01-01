import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../app/category_tones.dart';
import '../../app/motion.dart';
import '../../app/theme.dart';
import '../../widgets/entry_mark.dart';
import '../../widgets/shape_kit.dart';
import '../shell/spendwise_view_model.dart';
import 'category_ranking.dart';
import 'spending_analytics.dart';

/// Where the money went, drawn as a fader for each category, with the ranked
/// rows underneath.
///
/// Over each fader stands the icon the Ledger knows its category by, and the
/// same icon heads the row below that names it.
///
/// A fader's place comes from [CategoryTones], which is keyed to the app's
/// stable, all-time category list, and never from this period's ranking. So
/// the one that is third today is third next month.
///
/// [selected] never changes what is measured: the heights come from
/// [categories] alone, which the screen computes unfiltered on purpose. It only
/// changes which of them dim.
class MixingDesk extends StatefulWidget {
  const MixingDesk({
    super.key,
    required this.categories,
    required this.tones,
    required this.selected,
    required this.onSelect,
    required this.currency,
    this.marked,
    this.listed = true,
  });

  final List<CategoryAnalytics> categories;
  final CategoryTones tones;
  final String? selected;
  final ValueChanged<String?> onSelect;
  final String currency;

  /// The currency, where it does not go without saying.
  final String? marked;

  /// Whether the rows are drawn too. A small preview has no room for them.
  final bool listed;

  @override
  State<MixingDesk> createState() => _MixingDeskState();
}

class _MixingDeskState extends State<MixingDesk>
    with SingleTickerProviderStateMixin {
  /// One-shot entrance cascade, kept alive for the widget's whole life. It is
  /// never rebuilt when [MixingDesk.selected] changes -- if it were, a filter
  /// tap would replay the entire entrance for no reason, and the dial this
  /// desk was designed alongside makes the same promise for the same reason.
  late final AnimationController _entry = AnimationController(
    duration: Motion.hero,
    vsync: this,
  );

  /// Guards the cascade so it starts exactly once. `didChangeDependencies`
  /// can run again later (a theme or locale change, say), and a second
  /// `forward()` from it would restart an entrance that already finished.
  bool _armed = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_armed) return;
    _armed = true;
    // A raw AnimationController gets none of the help Flutter gives the
    // Animated* widgets, so reduced motion has to be honoured by hand here,
    // exactly as AnimatedMinor does.
    if (MediaQuery.disableAnimationsOf(context)) {
      _entry.value = 1;
    } else {
      _entry.forward();
    }
  }

  @override
  void dispose() {
    _entry.dispose();
    super.dispose();
  }

  void _select(String name) =>
      widget.onSelect(widget.selected == name ? null : name);

  @override
  Widget build(BuildContext context) {
    // Floor rule: at exactly one active category, don't draw the desk at
    // all. A single fader has nothing to be compared against, which is the
    // one thing a fader bank exists to let a reader do.
    if (widget.categories.length == 1) {
      final only = widget.categories.single;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _SoloModule(
            category: only,
            currency: widget.currency,
            color: widget.tones.of(only.category),
            entry: _entry,
          ),
        ],
      );
    }

    if (widget.categories.isEmpty) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Categorised spending will appear here.',
            style: SpendWiseType.body,
          ),
        ],
      );
    }

    final layout = _layout(widget.categories, widget.tones);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 8),
        _ChannelStrip(
          channels: layout.channels,
          maxFraction: layout.maxFraction,
          mini: layout.mini,
          selected: widget.selected,
          entry: _entry,
          tones: widget.tones,
          onSelectChannel: _select,
        ),
        if (widget.listed) ...[
          const SizedBox(height: 16),
          CategoryRanking(
            categories: widget.categories,
            tones: widget.tones,
            selected: widget.selected,
            onSelect: widget.onSelect,
            marked: widget.marked,
            icons: true,
          ),
        ],
      ],
    );
  }
}

/// One fader's facts: which category it is, where it stands among the others,
/// and its share of what was spent.
@immutable
class _Channel {
  const _Channel({
    required this.category,
    required this.no,
    required this.fraction,
    required this.amountMinor,
    this.isAux = false,
    this.auxCount = 0,
    this.auxFolded = const [],
  });

  final String category;
  final int no;
  final double fraction;
  final int amountMinor;

  /// True for the one that stands for all that did not get a fader of their own.
  /// It is no category, so it has no colour and cannot be picked; the rows below
  /// name everything in it.
  final bool isAux;
  final int auxCount;
  final List<_Channel> auxFolded;
}

class _DeskLayout {
  const _DeskLayout({
    required this.channels,
    required this.maxFraction,
    required this.mini,
  });

  final List<_Channel> channels;
  final double maxFraction;
  final bool mini;
}

/// The one AUX threshold: past fourteen active categories in a period, the
/// strip folds. Fourteen is also the source design's own hero count -- the
/// most that fits at 21px a channel before flex-shrink starts compressing
/// caps below a legible width.
const _foldAt = 14;

/// Below this many total slots (real channels plus one AUX, if it exists),
/// the strip reads as a small desk rather than a large one with most of its
/// channels torn out, and switches to the centred, fixed-width layout.
const _miniMax = 6;

_DeskLayout _layout(List<CategoryAnalytics> categories, CategoryTones tones) {
  final withNo = [
    for (final item in categories)
      _Channel(
        category: item.category,
        no: tones.channelOf(item.category),
        fraction: item.fraction,
        amountMinor: item.amountMinor,
      ),
  ];
  final maxFraction = withNo.fold<double>(
    0,
    (best, channel) => math.max(best, channel.fraction),
  );

  List<_Channel> real;
  _Channel? aux;
  if (withNo.length > _foldAt) {
    // Which categories earn a dedicated slot this period is unavoidably a
    // rank question, even though where they sit once they earn one isn't --
    // so the split is by amount, and only the display order that follows it
    // is put back into stable channel order.
    final byAmount = [...withNo]
      ..sort((a, b) => b.amountMinor.compareTo(a.amountMinor));
    real = byAmount.sublist(0, _foldAt - 1)
      ..sort((a, b) => a.no.compareTo(b.no));
    final folded = byAmount.sublist(_foldAt - 1)
      ..sort((a, b) => a.no.compareTo(b.no));
    final auxFraction = folded.fold<double>(
      0,
      (sum, channel) => sum + channel.fraction,
    );
    final auxAmount = folded.fold<int>(
      0,
      (sum, channel) => sum + channel.amountMinor,
    );
    aux = _Channel(
      category: '',
      no: 0,
      fraction: auxFraction,
      amountMinor: auxAmount,
      isAux: true,
      auxCount: folded.length,
      auxFolded: folded,
    );
  } else {
    real = [...withNo]..sort((a, b) => a.no.compareTo(b.no));
  }

  final channels = [...real, ?aux];
  return _DeskLayout(
    channels: channels,
    // A month where every category sits at 0% would otherwise divide by
    // zero; there is nothing honest to draw then anyway, so the floor
    // keeps the maths finite rather than describing that case specially.
    maxFraction: maxFraction <= 0 ? 1 : maxFraction,
    mini: channels.length <= _miniMax,
  );
}

/// The channel strip: a whole-height, whole-width row of faders, hit-tested
/// as one surface rather than as N separate 21px targets.
class _ChannelStrip extends StatelessWidget {
  const _ChannelStrip({
    required this.channels,
    required this.maxFraction,
    required this.mini,
    required this.selected,
    required this.entry,
    required this.tones,
    required this.onSelectChannel,
  });

  final List<_Channel> channels;
  final double maxFraction;
  final bool mini;
  final String? selected;
  final AnimationController entry;
  final CategoryTones tones;
  final ValueChanged<String> onSelectChannel;

  static const _trackHeight = 140.0;
  static const _minCap = 6.0;
  static const _headroom = 10.0;
  static const _range = _trackHeight - _minCap - _headroom;

  static const _miniChannelWidth = 26.0;
  static const _miniGap = 16.0;
  static const _cheek = 10.0;

  /// A channel's fully-risen height, in pixels. The additive floor is why
  /// even a category at a fraction of a percent still reads as a sliver
  /// rather than nothing -- and why it is a floor, not a proportional line
  /// through zero: the honest cost is that the bottom of the scale is
  /// compressed, which the share in the row below
  /// makes up for.
  double _levelFor(_Channel channel) {
    if (channel.fraction <= 0) return 0;
    return _minCap + (channel.fraction / maxFraction) * _range;
  }

  /// Resolves a tap's x-offset to the channel it landed nearest, using the
  /// exact geometry the row below was built with -- the same discipline
  /// `_buildFlowGeometry`/`branchAt` use in `shape_kit.dart`, just width
  /// division here instead of `Path.contains`, because there is no curve.
  int _hitIndex(double dx, double width) {
    final n = channels.length;
    if (!mini) {
      // Equal, contiguous slices spanning the whole strip -- there is no
      // dead zone between channels, so a tap that lands in what would be a
      // channel's visual margin still resolves to a real, adjacent channel.
      final slice = width / n;
      return (dx / slice).floor().clamp(0, n - 1);
    }
    // The mini layout is centred and fixed-width, not an equal division, so
    // the nearest channel is found by comparing distances to each channel's
    // known centre instead.
    final content = 2 * _cheek + n * _miniChannelWidth + (n - 1) * _miniGap;
    final left = math.max(0.0, (width - content) / 2) + _cheek;
    var best = 0;
    var bestDistance = double.infinity;
    for (var i = 0; i < n; i++) {
      final center =
          left + i * (_miniChannelWidth + _miniGap) + _miniChannelWidth / 2;
      final distance = (dx - center).abs();
      if (distance < bestDistance) {
        bestDistance = distance;
        best = i;
      }
    }
    return best;
  }

  void _handleTap(_Channel channel) {
    if (!channel.isAux) onSelectChannel(channel.category);
  }

  /// A channel's current, animated height at the controller's present value.
  /// Built fresh per frame from an `Interval` rather than from N persistent
  /// `CurvedAnimation`s, so N channels never means N long-lived listeners --
  /// the maths is identical either way.
  double _currentLevel(int index, int n, double finalLevel) {
    if (finalLevel <= 0) return 0;
    final start = n <= 1 ? 0.0 : (index / (n - 1)) * (550 / 1300);
    final end = math.min(1.0, start + 750 / 1300);
    final progress = Interval(
      start,
      end,
      curve: Motion.curve,
    ).transform(entry.value.clamp(0.0, 1.0));
    return finalLevel * progress;
  }

  @override
  Widget build(BuildContext context) {
    final n = channels.length;
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        return GestureDetector(
          key: const Key('mixing-desk-strip'),
          behavior: HitTestBehavior.opaque,
          // The tap target for a screen-reader user never depends on this
          // gesture layer -- each channel below carries its own Semantics
          // node with its own `onTap`, which is what a screen reader actually
          // drives, so this detector stays out of the semantics tree rather
          // than describing the same action twice.
          excludeFromSemantics: true,
          onTapUp: (details) {
            if (n == 0) return;
            _handleTap(channels[_hitIndex(details.localPosition.dx, width)]);
          },
          child: AnimatedBuilder(
            animation: entry,
            builder: (context, _) => Row(
              mainAxisAlignment: mini
                  ? MainAxisAlignment.center
                  : MainAxisAlignment.start,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                if (mini) const SizedBox(width: _cheek),
                for (var i = 0; i < n; i++)
                  mini
                      ? Padding(
                          padding: EdgeInsets.only(left: i == 0 ? 0 : _miniGap),
                          child: SizedBox(
                            width: _miniChannelWidth,
                            child: _ChannelColumn(
                              channel: channels[i],
                              selected: selected,
                              currentLevel: _currentLevel(
                                i,
                                n,
                                _levelFor(channels[i]),
                              ),
                              tones: tones,
                              onTap: () => _handleTap(channels[i]),
                            ),
                          ),
                        )
                      : Expanded(
                          child: _ChannelColumn(
                            channel: channels[i],
                            selected: selected,
                            currentLevel: _currentLevel(
                              i,
                              n,
                              _levelFor(channels[i]),
                            ),
                            tones: tones,
                            onTap: () => _handleTap(channels[i]),
                          ),
                        ),
                if (mini) const SizedBox(width: _cheek),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// One fader under the icon of its category.
class _ChannelColumn extends StatelessWidget {
  const _ChannelColumn({
    required this.channel,
    required this.selected,
    required this.currentLevel,
    required this.tones,
    required this.onTap,
  });

  final _Channel channel;
  final String? selected;
  final double currentLevel;
  final CategoryTones tones;

  /// Fires the same effect the strip's own hit-testing does -- a screen
  /// reader drives this action directly, off the semantics tree, rather than
  /// through pointer coordinates, so its precision never depends on how
  /// narrow this channel's visual column got squeezed to.
  final VoidCallback onTap;

  /// The narrowest column, of fourteen on a small phone, is less than this
  /// wide, and the glyph is two thirds of it.
  static const _icon = 28.0;
  static const _capHeight = 10.0;
  static const _trackHeight = 140.0;

  /// A folded category can be the one thing the screen is filtered to even
  /// though it has no fader of its own this period -- so the last one reads as
  /// selected too, rather than dimming while quietly holding the very
  /// category a reader just picked.
  bool get _isSelected => channel.isAux
      ? channel.auxFolded.any((item) => item.category == selected)
      : channel.category == selected;

  @override
  Widget build(BuildContext context) {
    final reduce = MediaQuery.disableAnimationsOf(context);
    final duration = reduce ? Duration.zero : Motion.quick;
    final isDim = selected != null && !_isSelected;
    final percent = '${(channel.fraction * 100).toStringAsFixed(1)} percent';

    return Semantics(
      key: ValueKey(
        channel.isAux ? 'channel-aux' : 'channel-${channel.category}',
      ),
      // The fader names itself: an icon says nothing to a screen reader.
      button: !channel.isAux,
      selected: channel.isAux ? null : _isSelected,
      label: channel.isAux
          ? 'The other ${channel.auxCount} categories, $percent'
          : '${channel.category}, $percent',
      onTap: channel.isAux ? null : onTap,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          AnimatedOpacity(
            duration: duration,
            curve: Motion.curve,
            opacity: isDim ? .38 : 1,
            child: channel.isAux
                ? Icon(
                    Icons.more_horiz_rounded,
                    size: _icon,
                    color: SpendWiseColors.dim,
                  )
                : CategoryMark(
                    channel.category,
                    tone: tones.of(channel.category),
                    size: _icon,
                  ),
          ),
          const SizedBox(height: 6),
          SizedBox(
            width: double.infinity,
            height: _trackHeight,
            child: Stack(
              alignment: Alignment.bottomCenter,
              children: [
                Container(
                  width: 3,
                  height: _trackHeight,
                  decoration: ShapeDecoration(
                    color: SpendWiseColors.line,
                    shape: const StadiumBorder(),
                  ),
                ),
                AnimatedOpacity(
                  duration: duration,
                  curve: Motion.curve,
                  opacity: isDim ? 0.28 : 1,
                  child: Padding(
                    padding: EdgeInsets.only(bottom: currentLevel),
                    child: _Cap(
                      color: channel.isAux
                          ? SpendWiseColors.dim
                          : tones.of(channel.category),
                      height: _capHeight,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// A fader's cap, lit from above like everything else that is glazed.
class _Cap extends StatelessWidget {
  const _Cap({required this.color, required this.height});

  final Color color;
  final double height;

  @override
  Widget build(BuildContext context) => Container(
    height: height,
    margin: const EdgeInsets.symmetric(horizontal: 2),
    decoration: ShapeDecoration(
      shape: const StadiumBorder(),
      gradient: LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          Color.lerp(color, Colors.white, .24)!,
          color,
          Color.lerp(color, Colors.black, .22)!,
        ],
      ),
    ),
  );
}

/// The N=1 case: a single fader has nothing to be compared against, so the
/// strip does not draw at all. This is its own module -- the category named
/// in full, one wide fader reading 100%, the same track-groove relief the
/// strip uses -- so it still reads as the same instrument, not a fallback
/// screen bolted on.
class _SoloModule extends StatelessWidget {
  const _SoloModule({
    required this.category,
    required this.currency,
    required this.color,
    required this.entry,
  });

  final CategoryAnalytics category;
  final String currency;
  final Color color;
  final AnimationController entry;

  static const _level = 140.0;

  @override
  Widget build(BuildContext context) {
    final reduce = MediaQuery.disableAnimationsOf(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            category.category,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: SpendWiseType.lead,
          ),
          const SizedBox(height: 2),
          Text(
            'Nothing to compare against yet — one category is the whole '
            'period.',
            style: SpendWiseType.meta,
          ),
          const SizedBox(height: 16),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              SizedBox(
                width: 40,
                height: _level + 10,
                child: Stack(
                  alignment: Alignment.bottomCenter,
                  children: [
                    Container(
                      width: 4,
                      height: _level + 10,
                      decoration: ShapeDecoration(
                        color: SpendWiseColors.line,
                        shape: const StadiumBorder(),
                      ),
                    ),
                    AnimatedBuilder(
                      animation: entry,
                      builder: (context, _) {
                        final t = reduce
                            ? 1.0
                            : Motion.curve.transform(entry.value);
                        return Padding(
                          padding: EdgeInsets.only(bottom: _level * t),
                          child: _Cap(color: color, height: 12),
                        );
                      },
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 18),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '100%',
                      style: SpendWiseType.figure.copyWith(fontSize: 30),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '${formatAmount(MoneyViewData(category.amountMinor, currency: currency))} '
                      '· every expense this period',
                      style: SpendWiseType.metaTight,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
