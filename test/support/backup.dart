import 'package:flutter/material.dart';
import 'package:spendwise/features/shell/spendwise_view_model.dart';

/// A phone with a backup to bring back, without the file or the wait.
class FakeKeeper extends ChangeNotifier
    implements SpendWiseViewModel, BackupKeeper {
  FakeKeeper({this.empty = true, this.accounts = const []});

  final bool empty;
  final asked = <String>[];
  Object? refusal;
  String? file = '/cache/spendwise-12-dec-2026.backup';
  bool restored = false, keeps = true;

  static final contents = (
    savedAt: DateTime(2026, 12, 12, 9),
    entries: 1012,
    accounts: 6,
    openLoans: 3,
    shops: 140,
  );

  @override
  final List<AccountViewData> accounts;
  @override
  List<TransactionViewData> get transactions => const [];
  @override
  List<SourceViewData> get sources => const [];
  @override
  bool get notificationAccessGranted => false;
  @override
  bool get canRestore => empty;

  Future<T> _or<T>(T answer) async => refusal == null ? answer : throw refusal!;

  @override
  Future<BackupContents?> saveBackup(String password) {
    asked.add(password);
    return _or(keeps ? contents : null);
  }

  @override
  Future<String?> pickBackup() => _or(file);

  @override
  Future<BackupContents> lookInto(String file, String password) {
    asked.add(password);
    return _or(contents);
  }

  @override
  Future<void> restoreBackup(String file, String password) async {
    await _or(null);
    restored = true;
    notifyListeners();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
