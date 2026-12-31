import 'package:flutter/material.dart';

import '../../app/failure_text.dart';
import '../../widgets/category_picker.dart';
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
/// True once they are filed; false when nothing was picked or it failed.
Future<bool> askAndFile(
  BuildContext context,
  SpendWiseViewModel viewModel,
  List<TransactionViewData> entries,
) async {
  final messenger = ScaffoldMessenger.of(context);
  final free = [
    for (final entry in entries)
      if (entry.canBeFiled) entry,
  ];
  if (free.isEmpty) return false;
  final category = await pickCategory(
    context,
    viewModel: viewModel,
    kind: free.first.kind,
    current: free.every((it) => it.category == free.first.category)
        ? free.first.category
        : null,
  );
  if (category == null) return false;
  return fileUnder(messenger, viewModel, free, category);
}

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
        changeReceipt(
          filed == 1
              ? 'Filed under $category.'
              : '$filed filed under $category.',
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
