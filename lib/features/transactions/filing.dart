import 'package:flutter/foundation.dart' show mergeSort;
import 'package:flutter/material.dart';

import '../../app/category_tones.dart';
import '../../app/currencies.dart';
import '../../app/failure_text.dart';
import '../../app/money_words.dart';
import '../../app/theme.dart';
import '../../widgets/category_picker.dart';
import '../../widgets/entry_mark.dart';
import '../../widgets/glaze_kit.dart';
import '../shell/spendwise_view_model.dart';
import 'entry_sheets.dart';

/// Why [entry] has no category to choose, or null when it has.
String? whyNotFiled(TransactionViewData entry) => entry.canBeFiled
    ? null
    : entry.isLoanMovement
    ? 'This is part of a loan. The loan decides its category.'
    : entry.kind == TransactionKind.transfer
    ? 'A move between your accounts has no category.'
    : 'A balance correction has no category to choose.';

/// Asks where [entries] belong, files them there and leaves an Undo.
///
/// The one way into this from a held row and from a handful that were chosen.
/// True once they are filed; false when nothing was picked or it failed. With
/// [onMore] the sheet also offers to choose others beside these.
Future<bool> askAndFile(
  BuildContext context,
  SpendWiseViewModel viewModel,
  List<TransactionViewData> entries, {
  VoidCallback? onMore,
}) async {
  final messenger = ScaffoldMessenger.of(context);
  final first = entries.where((entry) => entry.canBeFiled).firstOrNull;
  if (first == null) {
    if (entries.firstOrNull case final entry?) {
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(whyNotFiled(entry)!)));
    }
    return false;
  }
  bool goes(TransactionViewData entry) =>
      entry.canBeFiled && entry.kind == first.kind;
  final free = entries.where(goes).toList();
  final name = _oneName(free);
  final alike = name == null
      ? free
      : [
          for (final entry in viewModel.transactions)
            if (entry.title == name && goes(entry)) entry,
        ];
  final files = name != null && viewModel.uiFilesItself(name);
  final current = free.every((it) => it.category == first.category)
      ? first.category
      : null;

  final answer = await showEntrySheet<_Answer>(
    context,
    (_) => _FileSheet(
      viewModel: viewModel,
      entries: free,
      left: entries.length - free.length,
      current: current,
      before: _newestFirst(
        alike.where((it) => it.category != current && !free.contains(it)),
      ).firstOrNull?.category,
      name: name,
      alike: alike.length,
      files: files,
      more: onMore != null,
    ),
  );
  if (answer == null) return false;
  if (answer.more) {
    onMore!();
    return false;
  }
  var category = answer.category;
  if (category == null) {
    if (!context.mounted) return false;
    category = await pickCategory(
      context,
      viewModel: viewModel,
      kind: first.kind,
      current: current,
    );
    if (category == null) return false;
  }
  // They are there already.
  if (category == current && !answer.all) return true;
  return fileUnder(
    messenger,
    viewModel,
    answer.all ? alike : free,
    category,
    // A payee that files itself follows the one that is moved, as it does on
    // the entry's own page.
    learn: answer.all || files,
  );
}

/// The payee, when [entries] all have the one.
String? _oneName(List<TransactionViewData> entries) =>
    entries.every((it) => it.title == entries.first.title) &&
        _isNamed(entries.first)
    ? entries.first.title
    : null;

/// Files [entries] without asking anything more, as one touch in the sheet
/// would have: a payee that files itself follows the one that is moved.
Future<void> fileAtOnce(
  ScaffoldMessengerState messenger,
  SpendWiseViewModel viewModel,
  List<TransactionViewData> entries,
  String category,
) async {
  if (entries.every((it) => it.category == category)) return;
  final name = _oneName(entries);
  await fileUnder(
    messenger,
    viewModel,
    entries,
    category,
    learn: name != null && viewModel.uiFilesItself(name),
  );
}

/// Whether it goes by a name of its own, and not by what such an entry is
/// called when its alert gave none.
bool _isNamed(TransactionViewData entry) =>
    entry.title != 'Payment' && entry.title != 'Money received';

/// The second half of [askAndFile], for a category that is already known.
Future<bool> fileUnder(
  ScaffoldMessengerState messenger,
  SpendWiseViewModel viewModel,
  List<TransactionViewData> entries,
  String category, {
  bool learn = false,
}) async {
  void failed(String what, Object error) =>
      messenger.showSnackBar(SnackBar(content: Text(failureText(what, error))));
  try {
    final (:filed, :undo) = await viewModel.uiFileEntries(
      [for (final entry in entries) entry.id],
      category,
      learn: learn,
    );
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        _filedReceipt(
          category,
          viewModel.tonesFor(const []).of(category),
          '${filed == 1 ? 'Filed' : '$filed filed'} under $category.'
          '${learn ? ' New ones from ${entries.first.title} too.' : ''}',
          onUndo: () => undo().catchError(
            (Object error) => failed('Could not undo that', error),
          ),
        ),
      );
    return true;
  } catch (error) {
    failed('Could not file that', error);
    return false;
  }
}

/// What filing leaves behind. The row has shown it already, so this is small
/// and quiet: where it went, and the way back.
SnackBar _filedReceipt(
  String category,
  Color tone,
  String said, {
  required VoidCallback onUndo,
}) => SnackBar(
  duration: const Duration(seconds: 6),
  persist: false,
  backgroundColor: Colors.transparent,
  elevation: 0,
  padding: EdgeInsets.zero,
  content: Center(
    heightFactor: 1,
    child: Material(
      color: SpendWiseColors.surfaceRaised,
      shape: RoundedRectangleBorder(
        borderRadius: const BorderRadius.all(Radius.circular(26)),
        side: BorderSide(color: SpendWiseColors.line),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(10, 2, 6, 2),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            DecoratedBox(
              decoration: BoxDecoration(shape: BoxShape.circle, color: tone),
              child: CategoryMark(category, tone: SpendWiseColors.bg, size: 30),
            ),
            const SizedBox(width: 10),
            Flexible(child: Text(said, style: SpendWiseType.row)),
            Builder(
              builder: (context) => TextButton(
                onPressed: () {
                  ScaffoldMessenger.of(context)
                      .hideCurrentSnackBar(reason: SnackBarClosedReason.action);
                  onUndo();
                },
                style: TextButton.styleFrom(
                  foregroundColor: SpendWiseColors.keep,
                  minimumSize: const Size.square(kMinInteractiveDimension),
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                ),
                child: const Text('Undo'),
              ),
            ),
          ],
        ),
      ),
    ),
  ),
);

List<TransactionViewData> _newestFirst(Iterable<TransactionViewData> entries) =>
    [...entries]..sort((a, b) => b.occurredAt.compareTo(a.occurredAt));

/// The categories [entries] are filed under most, for one that goes [kind]'s
/// way, by id. Where there are too few, the usual ones make up the number.
///
/// They come in the order of [categories] and not of how much each is used, so
/// that one overtaking another moves nothing.
List<String> mostUsedCategories(
  Iterable<TransactionViewData> entries,
  List<CategoryViewData> categories,
  TransactionKind kind, {
  int most = 6,
}) {
  final used = <String, int>{};
  final own = entries.where((it) => it.kind == kind && it.canBeFiled);
  for (final entry in _newestFirst(own).take(_recent)) {
    used.update(entry.category, (it) => it + 1, ifAbsent: () => 1);
  }
  int usual(CategoryViewData it) {
    final at = _usual.indexOf(it.id);
    return at < 0 ? _usual.length : at;
  }

  final offered = [
    for (final it in categories)
      if (it.suits(kind) && !_never.contains(it.id)) it,
  ];
  final ranked = [...offered];
  mergeSort(
    ranked,
    compare: (a, b) {
      final by = (used[b.name] ?? 0) - (used[a.name] ?? 0);
      return by != 0 ? by : usual(a) - usual(b);
    },
  );
  final chosen = ranked.take(most).toSet();
  return [
    for (final it in offered)
      if (chosen.contains(it)) it.id,
  ];
}

/// About a season of entries: long enough to be a habit, short enough to
/// forget an old one.
const _recent = 200;

const _usual = [
  'food',
  'groceries',
  'transport',
  'shopping',
  'bills',
  'health',
  'income',
];

/// Said by a loan, a move or a correction, and Other, which says nothing.
const _never = {
  'other',
  'lent',
  'borrowed',
  'holding',
  'transfer',
  'balance-adjustment',
};

/// What was offered today. It is worked out once a day, because a thumb learns
/// where a category is and filing one must not move the next.
final _today =
    Expando<({DateTime day, Map<(TransactionKind, int), List<String>> ids})>();

/// The few categories one of [kind] probably goes to, in the same places all
/// day long.
List<CategoryViewData> offeredToday(
  SpendWiseViewModel viewModel,
  TransactionKind kind, {
  int most = 6,
}) {
  final now = DateTime.now();
  final day = DateTime(now.year, now.month, now.day);
  var today = _today[viewModel];
  if (today == null || today.day != day) {
    _today[viewModel] = today = (day: day, ids: {});
  }
  final known = {for (final it in viewModel.uiCategories) it.id: it};
  var ids = today.ids[(kind, most)];
  if (ids == null || !ids.every(known.containsKey)) {
    ids = today.ids[(kind, most)] = mostUsedCategories(
      viewModel.transactions,
      viewModel.uiCategories,
      kind,
      most: most,
    );
  }
  return [for (final id in ids) known[id]!];
}

/// The four round a held finger, none of them [current]: the next one stands
/// in its place, and the others stay where they are.
List<CategoryViewData> offeredAround(
  SpendWiseViewModel viewModel,
  TransactionKind kind,
  String? current,
) {
  final four = offeredToday(viewModel, kind, most: 4);
  final next = offeredToday(
    viewModel,
    kind,
    most: 5,
  ).where((it) => four.every((other) => other.id != it.id)).firstOrNull;
  return [
    for (final it in four)
      if (it.name != current) it else ?next,
  ];
}

/// With neither a category nor [more], all of them are wanted.
typedef _Answer = ({String? category, bool all, bool more});

/// What is held, and the few places it probably goes. One touch files it.
///
/// Whatever is not always there stands over the categories: the sheet rests on
/// the foot of the screen, so they are at the same height under the thumb
/// every time.
class _FileSheet extends StatefulWidget {
  const _FileSheet({
    required this.viewModel,
    required this.entries,
    required this.left,
    required this.current,
    required this.before,
    required this.name,
    required this.alike,
    required this.files,
    required this.more,
  });

  final SpendWiseViewModel viewModel;
  final List<TransactionViewData> entries;

  /// How many of what was asked about cannot be filed with these.
  final int left;
  final String? current;

  /// Where another from the same payee was filed last.
  final String? before;

  /// The payee, when they all have the one, how many entries it has, and
  /// whether it files itself.
  final String? name;
  final int alike;
  final bool files;
  final bool more;

  @override
  State<_FileSheet> createState() => _FileSheetState();
}

class _FileSheetState extends State<_FileSheet> {
  bool _all = false;

  void _answer({String? category, bool more = false}) =>
      Navigator.pop(context, (category: category, all: _all, more: more));

  @override
  Widget build(BuildContext context) {
    final model = widget.viewModel;
    final one = widget.entries.length == 1 ? widget.entries.single : null;
    final categories = offeredToday(model, widget.entries.first.kind);
    final before = model.uiCategories
        .where((it) => it.name == widget.before && !_never.contains(it.id))
        .firstOrNull;
    final tones = model.tonesFor([?widget.current]);
    // Words this large need the whole line.
    final wide = MediaQuery.textScalerOf(context).scale(1) > 1.3;
    final across = wide ? 1 : 3;

    Widget tile(CategoryViewData it, {bool line = false, String? says}) =>
        _Tile(
          category: it,
          tone: tones.of(it.name),
          selected: it.name == widget.current,
          line: line || wide,
          says: says,
          onTap: () => _answer(category: it.name),
        );

    return EntrySheet(
      title: one?.title ?? '${widget.entries.length} entries',
      detail: _detail(one),
      children: [
        if (widget.name case final name?
            when widget.alike > widget.entries.length)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: MergeSemantics(
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      'All ${widget.alike} from $name'
                      '${widget.files ? '' : ', and new ones'}',
                      style: SpendWiseType.eyebrow,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Switch(
                    value: _all,
                    onChanged: (all) => setState(() => _all = all),
                  ),
                ],
              ),
            ),
          ),
        if (before != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: tile(before, line: true, says: 'As before'),
          ),
        for (var at = 0; at < categories.length; at += across)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (var i = 0; i < across; i++) ...[
                    if (i > 0) const SizedBox(width: 8),
                    Expanded(
                      child: at + i < categories.length
                          ? tile(categories[at + i])
                          : const SizedBox(),
                    ),
                  ],
                ],
              ),
            ),
          ),
        SizedBox(
          width: double.infinity,
          child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            children: [
              _quiet('All categories', _answer),
              if (widget.more) _quiet('Choose more', () => _answer(more: true)),
            ],
          ),
        ),
      ],
    );
  }

  String? _detail(TransactionViewData? one) {
    final money = one == null
        ? null
        : formatMoney(widget.viewModel.moneyOf(one).lead, signed: true);
    final said = [
      if (one != null) '$money · ${one.category}',
      if (widget.left == 1)
        '1 more cannot go with these, and stays as it is.'
      else if (widget.left > 1)
        '${widget.left} more cannot go with these, and stay as they are.',
    ];
    return said.isEmpty ? null : said.join('\n');
  }

  Widget _quiet(String words, VoidCallback onTap) => TextButton(
    onPressed: onTap,
    style: TextButton.styleFrom(
      foregroundColor: SpendWiseColors.dim,
      padding: EdgeInsets.zero,
      minimumSize: const Size.square(kMinInteractiveDimension),
    ),
    child: Text(words),
  );
}

/// A category to be hit without aiming: its face over its name, or beside it
/// on a [line] of its own.
class _Tile extends StatelessWidget {
  const _Tile({
    required this.category,
    required this.tone,
    required this.selected,
    required this.line,
    required this.says,
    required this.onTap,
  });

  final CategoryViewData category;
  final Color tone;
  final bool selected;
  final bool line;
  final String? says;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final face = CategoryMark(category.name, tone: tone, size: 32);
    final words = Text(
      category.name,
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      textAlign: line ? null : TextAlign.center,
      style: (selected ? SpendWiseType.rowStrong : SpendWiseType.row).copyWith(
        fontSize: line ? null : 13,
        height: line ? null : 1.2,
      ),
    );
    final tick = Icon(
      Icons.check_rounded,
      size: line ? 20 : 16,
      color: SpendWiseColors.fg,
    );
    return Semantics(
      button: true,
      selected: selected,
      label: [category.name, ?says].join(', '),
      excludeSemantics: true,
      onTap: onTap,
      child: Pressable(
        onTap: onTap,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: SpendWiseColors.fg.withValues(alpha: selected ? .13 : .06),
            borderRadius: SpendWiseRadius.control,
          ),
          child: line
              ? Container(
                  constraints: const BoxConstraints(minHeight: 56),
                  padding: const EdgeInsets.fromLTRB(14, 8, 16, 8),
                  child: Row(
                    children: [
                      face,
                      const SizedBox(width: 12),
                      Expanded(child: words),
                      if (says case final says?)
                        Text(says, style: SpendWiseType.meta),
                      if (selected) tick,
                    ],
                  ),
                )
              : Stack(
                  children: [
                    Container(
                      constraints: const BoxConstraints(minHeight: 88),
                      width: double.infinity,
                      padding: const EdgeInsets.fromLTRB(6, 10, 6, 8),
                      child: Column(
                        children: [face, const SizedBox(height: 5), words],
                      ),
                    ),
                    if (selected) Positioned(top: 8, right: 8, child: tick),
                  ],
                ),
        ),
      ),
    );
  }
}
