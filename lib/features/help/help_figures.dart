import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app/motion.dart';
import '../../app/theme.dart';
import '../../widgets/entry_mark.dart';
import '../../widgets/glaze_kit.dart';
import '../../widgets/shape_kit.dart';
import '../dashboard/month_form.dart';
import '../dashboard/month_trail.dart';
import '../shell/spendwise_view_model.dart';

/// Home's own form, on an invented month, with the drag switched on.
///
/// Dragging along it has no visible handle on Home, which makes it worth
/// teaching, and doing it once teaches it better than a sentence would.
class MonthDemo extends StatefulWidget {
  const MonthDemo({super.key});

  @override
  State<MonthDemo> createState() => _MonthDemoState();
}

class _MonthDemoState extends State<MonthDemo> {
  static final _trail = _month();
  int? day;

  /// Paid on the 3rd, with rent on the 5th. Whole units, in minor.
  static List<DayClose> _month() {
    const spent = [
      1200, 800, 2600, 1900, 38000, 0, 2450, 5200, 900, 1400, //
      3100, 6800, 0, 1250, 2700, 900, 4300, 1100, 7400, 600,
    ];
    var kept = 0;
    return [
      for (final (i, out) in spent.indexed)
        () {
          final received = switch (i) {
            0 => 9000,
            2 => 140000,
            _ => 0,
          };
          kept += received - out;
          return DayClose(
            day: DateTime(2026, 9, i + 1),
            kept: kept * 100,
            saved: 0,
            received: received * 100,
            spent: out * 100,
          );
        }(),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final at = day == null ? null : _trail[day!.clamp(0, _trail.length - 1)];
    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Eyebrow(
            at == null ? 'Still yours' : 'Still yours, ${at.day.day} September',
          ),
          Text(
            formatMinor((at ?? _trail.last).kept, cents: false),
            style: SpendWiseType.figure,
          ),
          const SizedBox(height: 14),
          MonthForm(
            trail: _trail,
            days: 30,
            height: 130,
            onDay: (value) => setState(() => day = value),
          ),
        ],
      ),
    );
  }
}

/// The swipe gestures, as a thing you do rather than a thing you read.
///
/// People who watch a gesture demonstrated do well at once and then forget
/// it, because watching encodes almost nothing. So this is a real row, with
/// the real gesture, that really answers.
class SwipeDemo extends StatefulWidget {
  const SwipeDemo({super.key});

  @override
  State<SwipeDemo> createState() => _SwipeDemoState();
}

class _SwipeDemoState extends State<SwipeDemo> {
  /// Bumped to bring the row back, since a dismissed Dismissible is gone.
  int generation = 0;
  DismissDirection? outcome;

  @override
  Widget build(BuildContext context) => Panel(
    child: AnimatedSize(
      duration: Motion.of(context, Motion.base),
      curve: Motion.curve,
      child: outcome == null
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Eyebrow('Try it. Swipe the row.'),
                const SizedBox(height: 6),
                Dismissible(
                  key: ValueKey(generation),
                  background: _Hint(
                    label: 'Confirm',
                    tone: SpendWiseColors.keep,
                    alignment: Alignment.centerLeft,
                  ),
                  secondaryBackground: _Hint(
                    label: 'Delete',
                    tone: SpendWiseColors.spend,
                    alignment: Alignment.centerRight,
                  ),
                  onDismissed: (direction) =>
                      setState(() => outcome = direction),
                  child: RegisterRow(
                    name: 'Valley Mart',
                    meta: 'Groceries',
                    amount: '−2,450.00',
                    amountColor: SpendWiseColors.fg,
                    mark: CategoryMark(
                      'Groceries',
                      tone: SpendWiseColors.spend,
                    ),
                  ),
                ),
              ],
            )
          : _Outcome(
              direction: outcome!,
              onReset: () => setState(() {
                outcome = null;
                generation++;
              }),
            ),
    ),
  );
}

class _Hint extends StatelessWidget {
  const _Hint({
    required this.label,
    required this.tone,
    required this.alignment,
  });

  final String label;
  final Color tone;
  final Alignment alignment;

  @override
  Widget build(BuildContext context) => Align(
    alignment: alignment,
    child: Text(label, style: SpendWiseType.rowStrong.copyWith(color: tone)),
  );
}

class _Outcome extends StatelessWidget {
  const _Outcome({required this.direction, required this.onReset});

  final DismissDirection direction;
  final VoidCallback onReset;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(
        child: Text(
          direction == DismissDirection.startToEnd
              ? 'Confirmed, and it stays that way.'
              : 'Deleted. It was never a transaction.',
          style: SpendWiseType.row,
        ),
      ),
      TextButton(onPressed: onReset, child: const Text('Again')),
    ],
  );
}

/// The privacy claim, checked against the installed package.
///
/// Every other way of putting this is the app asserting something about
/// itself. This asks Android what the app is actually allowed to do and
/// prints the answer, INTERNET conspicuously not among it.
class PermissionsFigure extends StatefulWidget {
  const PermissionsFigure({super.key, required this.viewModel});

  final SpendWiseViewModel viewModel;

  @override
  State<PermissionsFigure> createState() => _PermissionsFigureState();
}

class _PermissionsFigureState extends State<PermissionsFigure> {
  late final Future<List<String>> permissions = widget.viewModel
      .uiDeclaredPermissions();

  @override
  Widget build(BuildContext context) => FutureBuilder<List<String>>(
    future: permissions,
    builder: (context, snapshot) {
      final granted = snapshot.data;
      final online = granted?.any((name) => name.endsWith('INTERNET')) ?? false;
      return Panel(
        child: SizedBox(
          width: double.infinity,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Eyebrow('What this app may do, per Android'),
              const SizedBox(height: 10),
              if (granted == null)
                Text('Reading…', style: SpendWiseType.body)
              else ...[
                for (final name in granted)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Text(
                      name.replaceFirst('android.permission.', ''),
                      style: SpendWiseType.meta,
                    ),
                  ),
                const SizedBox(height: 8),
                Text(
                  online
                      // Only reachable if a dependency ever slipped one in,
                      // which is exactly why this is read and not typed.
                      ? 'INTERNET is present. That should not be possible.'
                      : 'No INTERNET. There is nowhere to send anything.',
                  style: SpendWiseType.row.copyWith(
                    color: online ? SpendWiseColors.spend : null,
                  ),
                ),
              ],
            ],
          ),
        ),
      );
    },
  );
}

/// Copies a ready-made prompt about one part of the guide.
///
/// The app cannot answer questions -- it has no network and never will -- so
/// the useful thing it can do is hand you a well-formed question to ask
/// somewhere that can, with enough context that the answer is about
/// SpendWise rather than about budgeting apps in general.
class CopyPromptButton extends StatelessWidget {
  const CopyPromptButton({
    super.key,
    required this.title,
    required this.brief,
    this.dense = false,
  });

  final String title;
  final String brief;

  /// The icon-only form for an app bar.
  final bool dense;

  static const _preamble =
      'I am using SpendWise, an offline Android app that turns bank SMS and '
      'notification alerts into a personal spending ledger. It has no '
      'internet permission at all, so everything happens on the phone: '
      'nothing syncs, uploads, or backs up, and the ledger is encrypted on '
      'the device.\n\n'
      'Here is the part of its guide I am asking about.';

  String get prompt => '$_preamble\n\n--- $title ---\n$brief\n\nMy question: ';

  Future<void> _copy(BuildContext context) async {
    await Clipboard.setData(ClipboardData(text: prompt));
    if (!context.mounted) return;
    HapticFeedback.selectionClick();
    // A dialog rather than a snackbar: nobody has met this idea before, so
    // the first time it happens it has to say what was copied and what to do
    // with it, not flash a line and vanish.
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Copied'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Paste it into ChatGPT, Claude, Gemini or any other assistant, '
              'and put your question at the end. It carries what SpendWise is '
              'and this whole section: $title.',
              style: SpendWiseType.body,
            ),
            const SizedBox(height: 14),
            Text(
              'Nothing was sent anywhere. SpendWise only put text on your '
              'clipboard.',
              style: SpendWiseType.meta,
            ),
          ],
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Got it'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => dense
      ? IconButton(
          onPressed: () => _copy(context),
          tooltip: 'Copy a prompt about this',
          icon: const Icon(Icons.content_copy_rounded, size: 20),
        )
      : Pressable(
          onTap: () => _copy(context),
          borderRadius: SpendWiseRadius.panel,
          child: Panel(
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Ask an AI about this',
                        style: SpendWiseType.row,
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Copies this section, ready to paste into any chatbot',
                        style: SpendWiseType.meta,
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 14),
                Icon(
                  Icons.content_copy_rounded,
                  size: 20,
                  color: SpendWiseColors.dim,
                ),
              ],
            ),
          ),
        );
}
