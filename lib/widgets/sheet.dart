import 'package:flutter/material.dart';

import '../app/motion.dart';

/// Raises a sheet that asks one question. Every sheet in the app comes up
/// through this, so that one after another they move as one.
Future<T?> showEntrySheet<T>(BuildContext context, WidgetBuilder builder) =>
    showModalBottomSheet<T>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      useSafeArea: true,
      sheetAnimationStyle: AnimationStyle(
        duration: Motion.of(context, Motion.slow),
        reverseDuration: Motion.of(context, Motion.base),
        curve: Motion.curve,
      ),
      builder: builder,
    );
