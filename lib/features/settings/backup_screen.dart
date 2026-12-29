import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:path/path.dart' as p;

import '../../app/failure_text.dart';
import '../../app/theme.dart';
import '../../main.dart';
import '../../widgets/glaze_kit.dart';
import '../../widgets/shape_kit.dart';
import '../shell/spendwise_view_model.dart';
import '../transactions/entry_parts.dart' show Reveal;
import 'source_selection_screen.dart';

/// When everything was last saved, for the row that leads here.
String backupState(SpendWiseViewModel viewModel) {
  final at = DateTime.tryParse(viewModel.uiViewPreference(backupSavedAt) ?? '');
  if (at == null) return 'Everything, in one locked file';
  final since = viewModel.transactions
      .where((item) => item.occurredAt.isAfter(at))
      .length;
  return 'Last saved ${_day(at)}, ${switch (since) {
    0 => 'nothing new since',
    1 => '1 entry ago',
    _ => '${NumberFormat.decimalPattern().format(since)} entries ago',
  }}';
}

String _day(DateTime at) {
  final local = at.toLocal();
  final year = local.year == DateTime.now().year ? '' : ' yyyy';
  return DateFormat('d MMM$year').format(local);
}

String _reason(String action, Object error) => error is BackupException
    ? error.problem.sentence
    : failureText(action, error);

class _Page extends StatelessWidget {
  const _Page({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    padding: EdgeInsets.fromLTRB(
      SpendWiseTheme.gutter,
      8,
      SpendWiseTheme.gutter,
      32 + MediaQuery.viewPaddingOf(context).bottom,
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: children,
    ),
  );
}

/// Saving the whole ledger to a file only its password opens.
class BackupScreen extends StatefulWidget {
  const BackupScreen({super.key, required this.viewModel});

  final SpendWiseViewModel viewModel;

  @override
  State<BackupScreen> createState() => _BackupScreenState();
}

class _BackupScreenState extends State<BackupScreen> {
  final _password = TextEditingController();
  final _again = TextEditingController();
  String? _short, _differs;
  bool _busy = false;

  @override
  void dispose() {
    _password.dispose();
    _again.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    setState(() {
      _short = _password.text.length < backupPasswordLength
          ? BackupProblem.shortPassword.sentence
          : null;
      _differs = _short == null && _password.text != _again.text
          ? 'The two are not the same.'
          : null;
    });
    if (_short != null || _differs != null) return;
    FocusScope.of(context).unfocus();
    setState(() => _busy = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      final saved = await (widget.viewModel as BackupKeeper).saveBackup(
        _password.text,
      );
      if (!mounted) return;
      setState(() => _busy = false);
      if (saved == null) return;
      Navigator.pop(context);
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            'Backup saved and checked. '
            '${_counted(saved.entries, 'entry', 'entries')} in it.',
          ),
        ),
      );
    } catch (error) {
      if (!mounted) return;
      setState(() => _busy = false);
      messenger.showSnackBar(
        SnackBar(content: Text(_reason('Could not save the backup', error))),
      );
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_busy,
    child: Scaffold(
      appBar: AppBar(title: const Text('Backup')),
      body: _Page(
        children: [
          const Text(
            'Everything, in one locked file',
            style: SpendWiseType.statement,
          ),
          const SizedBox(height: 12),
          Text(
            'Your entries, accounts and loans, the alerts behind them, and '
            'what you taught SpendWise. Not your PIN.',
            style: SpendWiseType.body,
          ),
          const SizedBox(height: 24),
          _PasswordField(
            controller: _password,
            label: 'Password',
            error: _short,
            enabled: !_busy,
            action: TextInputAction.next,
          ),
          const SizedBox(height: 12),
          _PasswordField(
            controller: _again,
            label: 'Password again',
            error: _differs,
            enabled: !_busy,
            onDone: _save,
          ),
          const SizedBox(height: 16),
          Text(
            'Write it down. If you forget it, nobody can open the file, and '
            'neither can SpendWise.',
            style: SpendWiseType.body.copyWith(color: SpendWiseColors.fg),
          ),
          const SizedBox(height: 24),
          PrimaryAction(
            label: 'Save the backup',
            busy: _busy,
            onPressed: _save,
          ),
          if ((widget.viewModel as BackupKeeper).canRestore) ...[
            const SizedBox(height: 8),
            RestoreLink(viewModel: widget.viewModel, enabled: !_busy),
          ],
        ],
      ),
    ),
  );
}

String _counted(int count, String one, String many) =>
    '${NumberFormat.decimalPattern().format(count)} ${count == 1 ? one : many}';

/// The one quiet way in, on the first screen of a new phone.
class RestoreLink extends StatelessWidget {
  const RestoreLink({super.key, required this.viewModel, this.enabled = true});

  final SpendWiseViewModel viewModel;
  final bool enabled;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: double.infinity,
    child: TextButton(
      onPressed: enabled
          ? () => Navigator.push(
              context,
              MaterialPageRoute<void>(
                builder: (_) => RestoreScreen(viewModel: viewModel),
              ),
            )
          : null,
      style: TextButton.styleFrom(
        foregroundColor: SpendWiseColors.dim,
        minimumSize: const Size(48, 48),
      ),
      child: const Text('I have a backup'),
    ),
  );
}

/// Bringing a backup back: the file, its password, what is inside, and then
/// all of it.
class RestoreScreen extends StatefulWidget {
  const RestoreScreen({super.key, required this.viewModel});

  final SpendWiseViewModel viewModel;

  @override
  State<RestoreScreen> createState() => _RestoreScreenState();
}

class _RestoreScreenState extends State<RestoreScreen> {
  final _password = TextEditingController();
  String? _file, _wrong;
  BackupContents? _inside;
  bool _busy = false, _back = false;

  BackupKeeper get _keeper => widget.viewModel as BackupKeeper;

  @override
  void dispose() {
    _password.dispose();
    super.dispose();
  }

  /// [work], with whatever went wrong said where the owner is looking.
  Future<void> _try(String action, Future<void> Function() work) async {
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _wrong = null;
    });
    try {
      await work();
    } catch (error) {
      if (mounted) setState(() => _wrong = _reason(action, error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _choose() => _try('Could not open that file', () async {
    final file = await _keeper.pickBackup();
    if (file == null || !mounted) return;
    setState(() {
      _file = file;
      _inside = null;
      _password.clear();
    });
  });

  Future<void> _look() => _try('Could not open the backup', () async {
    final inside = await _keeper.lookInto(_file!, _password.text);
    if (mounted) setState(() => _inside = inside);
  });

  Future<void> _bring() => _try('Could not bring it back', () async {
    await _keeper.restoreBackup(_file!, _password.text);
    applyStoredLook(widget.viewModel);
    paletteRevision.value++;
    _password.clear();
    if (mounted) setState(() => _back = true);
  });

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_busy,
    child: Scaffold(
      appBar: AppBar(automaticallyImplyLeading: !_back),
      body: ListenableBuilder(
        listenable: widget.viewModel,
        builder: (context, _) => _Page(
          // The ending is read from its top.
          key: ValueKey(_back),
          children: _back ? _done(context) : _steps(context),
        ),
      ),
    ),
  );

  List<Widget> _steps(BuildContext context) {
    final file = _file;
    final inside = _inside;
    return [
      const Text('Bring everything back', style: SpendWiseType.statement),
      const SizedBox(height: 12),
      if (file == null)
        Text(
          'Choose the file SpendWise saved. Its name ends in .backup.',
          style: SpendWiseType.body,
        )
      else ...[
        const SizedBox(height: 8),
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(p.basename(file), style: SpendWiseType.row),
              const SizedBox(height: 2),
              Text(
                inside == null
                    ? 'From your files'
                    : 'Saved ${_day(inside.savedAt)}',
                style: SpendWiseType.meta,
              ),
              Reveal(
                child: inside != null
                    ? null
                    : Padding(
                        padding: const EdgeInsets.only(top: 14),
                        child: _PasswordField(
                          controller: _password,
                          label: 'Its password',
                          enabled: !_busy,
                          onDone: _look,
                          onChanged: () => setState(() => _wrong = null),
                        ),
                      ),
              ),
            ],
          ),
        ),
      ],
      Reveal(
        child: inside == null
            ? null
            : Padding(
                padding: const EdgeInsets.only(top: 18),
                child: Column(
                  children: [
                    for (final (name, count) in [
                      ('Entries', inside.entries),
                      ('Accounts', inside.accounts),
                      ('Loans still open', inside.openLoans),
                      ('Shops it knows', inside.shops),
                    ])
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 5),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(name, style: SpendWiseType.body),
                            ),
                            const SizedBox(width: 12),
                            Text(
                              NumberFormat.decimalPattern().format(count),
                              style: SpendWiseType.rowStrong,
                            ),
                          ],
                        ),
                      ),
                    // Cash is made by the app and is nobody's to lose.
                    if (widget.viewModel.accounts.any((it) => !it.isCash))
                      Padding(
                        padding: const EdgeInsets.only(top: 10),
                        child: Text(
                          'It takes the place of the accounts you have added '
                          'here.',
                          style: SpendWiseType.body,
                        ),
                      ),
                  ],
                ),
              ),
      ),
      Reveal(
        child: _wrong == null
            ? null
            : Padding(
                padding: const EdgeInsets.only(top: 16),
                child: Semantics(
                  liveRegion: true,
                  child: Text(
                    _wrong!,
                    style: SpendWiseType.body.copyWith(
                      color: SpendWiseColors.warning,
                    ),
                  ),
                ),
              ),
      ),
      const SizedBox(height: 24),
      if (file == null)
        PrimaryAction(label: 'Choose the file', busy: _busy, onPressed: _choose)
      else ...[
        PrimaryAction(
          label: inside == null ? 'See what is inside' : 'Bring it back',
          busy: _busy,
          onPressed: inside != null
              ? _bring
              : _password.text.isEmpty
              ? null
              : _look,
        ),
        const SizedBox(height: 8),
        TextButton(
          onPressed: _busy ? null : _choose,
          style: TextButton.styleFrom(
            foregroundColor: SpendWiseColors.dim,
            minimumSize: const Size(48, 48),
          ),
          child: const Text('Choose another file'),
        ),
      ],
    ];
  }

  /// Android does not let one phone's permissions be copied to another, so
  /// nothing new is read until both of these are done.
  List<Widget> _done(BuildContext context) {
    final granted = widget.viewModel.notificationAccessGranted;
    final apps = widget.viewModel.sources.where((it) => it.enabled).length;
    return [
      const Text('Everything is back.', style: SpendWiseType.statement),
      const SizedBox(height: 12),
      Text(
        'This phone is not reading your alerts yet. Two things have to be '
        'switched on again.',
        style: SpendWiseType.body,
      ),
      const SizedBox(height: 24),
      _again(
        'Notification access',
        granted ? 'On' : 'Off, so nothing is being read',
        widget.viewModel.requestNotificationAccess,
      ),
      _again(
        'Your bank apps',
        apps == 0 ? 'None switched on' : '$apps switched on',
        () => Navigator.push(
          context,
          MaterialPageRoute<void>(
            builder: (_) => SourceSelectionScreen(viewModel: widget.viewModel),
          ),
        ),
      ),
      const SizedBox(height: 24),
      PrimaryAction(
        label: 'Open SpendWise',
        onPressed: () => Navigator.popUntil(context, (route) => route.isFirst),
      ),
    ];
  }

  Widget _again(String name, String state, FutureOr<void> Function() onTap) =>
      Semantics(
        button: true,
        child: Pressable(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(name, style: SpendWiseType.row),
                      const SizedBox(height: 2),
                      Text(state, style: SpendWiseType.meta),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                Icon(
                  Icons.chevron_right_rounded,
                  size: 20,
                  color: SpendWiseColors.dim,
                ),
              ],
            ),
          ),
        ),
      );
}

class _PasswordField extends StatefulWidget {
  const _PasswordField({
    required this.controller,
    required this.label,
    required this.enabled,
    this.error,
    this.action = TextInputAction.done,
    this.onDone,
    this.onChanged,
  });

  final TextEditingController controller;
  final String label;
  final bool enabled;
  final String? error;
  final TextInputAction action;
  final VoidCallback? onDone, onChanged;

  @override
  State<_PasswordField> createState() => _PasswordFieldState();
}

class _PasswordFieldState extends State<_PasswordField> {
  bool _shown = false;

  @override
  Widget build(BuildContext context) => TextField(
    controller: widget.controller,
    enabled: widget.enabled,
    obscureText: !_shown,
    // So a keyboard does not learn it.
    enableSuggestions: false,
    autocorrect: false,
    enableIMEPersonalizedLearning: false,
    style: SpendWiseType.row,
    textInputAction: widget.action,
    decoration: InputDecoration(
      labelText: widget.label,
      errorText: widget.error,
      errorMaxLines: 3,
      suffixIcon: IconButton(
        tooltip: _shown ? 'Hide it' : 'Show it',
        onPressed: () => setState(() => _shown = !_shown),
        icon: Icon(
          _shown ? Icons.visibility_off_outlined : Icons.visibility_outlined,
          size: 20,
        ),
      ),
    ),
    onChanged: (_) => widget.onChanged?.call(),
    onSubmitted: (_) => widget.onDone?.call(),
  );
}
