import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app/motion.dart';

/// The four tabs side by side, turned by a finger or by the bar.
///
/// Only what is on the screen exists: the page beside this one is built as it
/// comes into view and let go of once it has left.
class TabPages extends StatefulWidget {
  const TabPages({
    super.key,
    required this.index,
    required this.count,
    required this.page,
    required this.swipe,
    required this.onTurned,
  });

  final int index;
  final int count;
  final Widget Function(int index) page;

  /// Where a finger has the pages, between two whole numbers while it is
  /// between two of them. Null when nobody is swiping.
  final ValueNotifier<double?> swipe;

  /// A swipe has gone past half way to another page.
  final ValueChanged<int> onTurned;

  @override
  State<TabPages> createState() => _TabPagesState();
}

class _TabPagesState extends State<TabPages> {
  late final _pages = PageController(
    initialPage: widget.index,
    keepPage: false,
  );
  late final _keys = [for (var i = 0; i < widget.count; i++) GlobalKey()];

  /// Counts moves the bar asked for, so one cut short by the next does not
  /// tidy up after it.
  int _sent = 0;
  bool _sending = false;

  /// The page being left stands beside the one asked for, so that going from
  /// the first to the last is one step and not a run past everything between.
  ({int slot, int shows})? _stand;

  /// The page the last swipe arrived at: the bar already knows.
  int? _turned;

  @override
  void didUpdateWidget(TabPages oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.index == oldWidget.index) return;
    if (widget.index == _turned) {
      _turned = null;
      return;
    }
    _send(_stand?.shows ?? oldWidget.index, widget.index);
  }

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  Future<void> _send(int from, int to) async {
    if (!_pages.hasClients) return;
    _turned = null;
    final turn = ++_sent;
    _sending = true;
    if (Motion.reduced(context)) {
      _stand = null;
      _pages.jumpToPage(to);
    } else {
      final beside = to > from ? to - 1 : to + 1;
      if ((to - from).abs() > 1) {
        _stand = (slot: beside, shows: from);
        _pages.jumpToPage(beside);
      }
      await _pages.animateToPage(
        to,
        duration: Motion.slow,
        curve: Motion.curve,
      );
    }
    if (!mounted || turn != _sent) return;
    _sending = false;
    if (_stand != null) setState(() => _stand = null);
  }

  bool _scrolled(ScrollNotification scroll) {
    if (scroll.depth != 0 || scroll.metrics.axis != Axis.horizontal) {
      return false;
    }
    if (scroll is ScrollStartNotification && scroll.dragDetails != null) {
      _sent++;
      _sending = false;
      FocusManager.instance.primaryFocus?.unfocus();
    }
    if (_sending) return false;
    if (scroll is ScrollEndNotification) {
      widget.swipe.value = null;
    } else if (scroll is ScrollUpdateNotification) {
      widget.swipe.value = _pages.page;
    }
    return false;
  }

  void _pageChanged(int page) {
    if (_sending || page == widget.index) return;
    _turned = page;
    HapticFeedback.selectionClick();
    widget.onTurned(page);
  }

  @override
  Widget build(BuildContext context) => NotificationListener(
    onNotification: _scrolled,
    // A page standing out of its place must not be taken hold of there.
    child: IgnorePointer(
      ignoring: _stand != null,
      child: PageView.builder(
        controller: _pages,
        physics: const _Turn(),
        scrollBehavior: const ScrollBehavior().copyWith(
          overscroll: false,
          scrollbars: false,
        ),
        onPageChanged: _pageChanged,
        itemCount: widget.count,
        itemBuilder: (context, slot) {
          final stand = _stand;
          if (stand != null && slot == stand.shows) return const SizedBox();
          final shows = stand?.slot == slot ? stand!.shows : slot;
          return KeyedSubtree(key: _keys[shows], child: widget.page(shows));
        },
      ),
    ),
  );
}

/// Lands without ringing, and a little sooner than the platform's own.
class _Turn extends PageScrollPhysics {
  const _Turn() : super(parent: const ClampingScrollPhysics());

  @override
  _Turn applyTo(ScrollPhysics? ancestor) => const _Turn();

  @override
  SpringDescription get spring =>
      SpringDescription.withDampingRatio(mass: .5, stiffness: 170, ratio: 1.05);
}
