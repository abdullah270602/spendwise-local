import 'package:flutter/material.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../app/currencies.dart';
import '../../app/failure_text.dart';
import '../../app/money_words.dart';
import '../../app/theme.dart';
import '../../core/currency.dart';
import '../../security/app_lock.dart';
import '../../widgets/controller_scope.dart';
import '../../widgets/spendwise_components.dart';
import '../help/help_screen.dart';
import '../reports/report_screen.dart';
import '../review/review_inbox_screen.dart';
import '../review/review_rules.dart';
import '../shell/spendwise_view_model.dart';
import '../transactions/entry_sheets.dart';
import 'app_lock_screen.dart';
import 'appearance_screen.dart';
import 'backup_screen.dart';
import 'erase_screen.dart';
import 'export_screen.dart';
import 'parser_health_screen.dart';
import 'source_selection_screen.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key, required this.viewModel});
  final SpendWiseViewModel viewModel;
  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  static final Uri _repositoryUri = Uri.parse(
    'https://github.com/abdullah270602/spendwise-local',
  );

  bool changingDemoData = false;
  late final Future<PackageInfo> packageInfo = PackageInfo.fromPlatform();

  SpendWiseViewModel get viewModel => widget.viewModel;

  Future<void> _open(Widget screen) async {
    await Navigator.push(
      context,
      MaterialPageRoute<void>(builder: (_) => screen),
    );
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Settings & privacy')),
    // Access is granted in Android's own settings, so this screen has to
    // notice a change it did not make.
    body: ListenableBuilder(
      listenable: viewModel,
      builder: (context, _) => ListView(
        padding: EdgeInsets.fromLTRB(
          SpendWiseTheme.gutter,
          10,
          SpendWiseTheme.gutter,
          40 + MediaQuery.viewPaddingOf(context).bottom,
        ),
        children: [
          // First, above everything a person might come here to change: the
          // place that explains what any of it does.
          SettingsGroup(
            children: [
              SettingsRow(
                icon: Icons.menu_book_outlined,
                title: 'How SpendWise works',
                onTap: () => _open(HelpScreen(viewModel: viewModel)),
              ),
            ],
          ),
          SettingsGroup(title: 'Reading alerts', children: _capture()),
          SettingsGroup(
            title: 'You',
            children: [
              SettingsRow(
                icon: Icons.badge_outlined,
                title: 'Your name(s)',
                detail: viewModel.uiOwnNames.isEmpty
                    ? 'Recognises money you send yourself'
                    : viewModel.uiOwnNames.join(', '),
                onTap: _editOwnNames,
              ),
              SettingsRow(
                icon: Icons.payments_outlined,
                title: 'Home currency',
                detail: '${viewModel.homeCurrency}, your main number',
                onTap: _chooseHomeCurrency,
              ),
              _lockRow(),
              SettingsRow(
                icon: Icons.tune_rounded,
                title: 'Appearance',
                detail: 'Light or dark, colour, what Home shows',
                onTap: () => _open(AppearanceScreen(viewModel: viewModel)),
              ),
            ],
          ),
          SettingsGroup(
            title: 'Your data',
            children: [
              if (viewModel is BackupKeeper)
                SettingsRow(
                  icon: Icons.inventory_2_outlined,
                  title: 'Backup',
                  detail: backupState(viewModel),
                  onTap: () => _open(BackupScreen(viewModel: viewModel)),
                ),
              SettingsRow(
                icon: Icons.picture_as_pdf_outlined,
                title: 'Spending report',
                detail: 'A PDF of any period',
                onTap: () => _open(ReportScreen(viewModel: viewModel)),
              ),
              SettingsRow(
                icon: Icons.download_outlined,
                title: 'Export data',
                detail: 'CSV or JSON',
                onTap: () => _open(ExportScreen(viewModel: viewModel)),
              ),
              SwitchListTile(
                secondary: const Icon(Icons.science_outlined, size: 22),
                title: const Text('Demo transactions'),
                subtitle: const Text('Labelled samples, to look around with'),
                value: viewModel.uiDemoDataEnabled,
                onChanged: changingDemoData ? null : _setDemoDataEnabled,
              ),
            ],
          ),
          SettingsGroup(
            title: 'About',
            children: [
              FutureBuilder<PackageInfo>(
                future: packageInfo,
                builder: (context, snapshot) {
                  final info = snapshot.data;
                  return ListTile(
                    leading: const Icon(Icons.info_outline_rounded, size: 22),
                    title: const Text('App version'),
                    subtitle: Text(
                      info == null
                          ? 'Loading version…'
                          : 'v${info.version} (${info.buildNumber})',
                    ),
                  );
                },
              ),
              SettingsRow(
                icon: Icons.code_rounded,
                title: 'GitHub repository',
                detail: 'github.com/abdullah270602/spendwise-local',
                trailing: Icons.open_in_new_rounded,
                onTap: _openRepository,
              ),
            ],
          ),
          // By itself, and last: nothing a thumb is aiming for sits beside it.
          SettingsGroup(
            children: [
              ListTile(
                leading: Icon(
                  Icons.delete_outline_rounded,
                  size: 22,
                  color: SpendWiseColors.spend,
                ),
                title: Text(
                  'Erase all local data',
                  style: TextStyle(color: SpendWiseColors.spend),
                ),
                onTap: _erase,
              ),
            ],
          ),
          const PrivacyNote(),
        ],
      ),
    ),
  );

  List<Widget> _capture() {
    final granted = viewModel.notificationAccessGranted;
    final waiting = reviewRulesFor(viewModel).length;
    return [
      SettingsRow(
        icon: Icons.notifications_outlined,
        title: 'Notification access',
        detail: granted ? 'On' : 'Off, so nothing is being read',
        // Android's own screen, not one of ours.
        trailing: Icons.open_in_new_rounded,
        onTap: viewModel.requestNotificationAccess,
      ),
      SettingsRow(
        icon: Icons.apps_rounded,
        title: 'Notification sources',
        detail:
            '${viewModel.sources.where((s) => s.enabled).length} switched on',
        onTap: () => _open(SourceSelectionScreen(viewModel: viewModel)),
      ),
      SettingsRow(
        icon: Icons.question_answer_outlined,
        title: 'Review',
        detail: switch (waiting) {
          0 => 'Nothing waiting',
          1 => '1 question waiting',
          _ => '$waiting questions waiting',
        },
        onTap: () => _open(ReviewPage(viewModel: viewModel)),
      ),
      SettingsRow(
        icon: Icons.rule_rounded,
        title: 'Reading accuracy',
        detail: 'What was read, and what was not',
        onTap: () => _open(ParserHealthScreen(viewModel: viewModel)),
      ),
    ];
  }

  Widget _lockRow() {
    final lock = AppLockScope.maybeOf(context);
    return SettingsRow(
      icon: Icons.lock_outline_rounded,
      title: 'App lock',
      detail: lock == null
          ? 'Unavailable'
          : lock.enabled
          ? '${lock.biometricsEnabled ? 'PIN and fingerprint' : 'PIN'}'
                ', ${lock.delay.title.toLowerCase()}'
          : 'Off',
      onTap: lock == null ? null : () => _open(AppLockScreen(lock: lock)),
    );
  }

  Future<void> _erase() async {
    final messenger = ScaffoldMessenger.of(context);
    final erased = await Navigator.push<bool>(
      context,
      MaterialPageRoute<bool>(
        builder: (_) => EraseScreen(viewModel: viewModel),
      ),
    );
    if (!mounted) return;
    setState(() {});
    // Four gates, a countdown, and then the screen simply closed onto a
    // Settings list that looked untouched -- which is how a wipe reads as a
    // failed wipe. Smaller actions on this screen already say what they did.
    if (erased ?? false) {
      messenger.showSnackBar(
        const SnackBar(content: Text('Everything on this device was erased.')),
      );
    }
  }

  Future<void> _openRepository() async {
    try {
      final opened = await launchUrl(
        _repositoryUri,
        mode: LaunchMode.externalApplication,
      );
      if (!opened) throw StateError('No browser is available');
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not open the GitHub repository')),
      );
    }
  }

  Future<void> _setDemoDataEnabled(bool enabled) async {
    setState(() => changingDemoData = true);
    try {
      await viewModel.uiSetDemoDataEnabled(enabled);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(failureText('Could not update sample data', error)),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => changingDemoData = false);
    }
  }

  Future<void> _chooseHomeCurrency() async {
    final chosen = await showEntrySheet<String>(
      context,
      (sheet) => EntrySheet(
        title: 'Your home currency',
        detail:
            'Your main number, everywhere. Other currencies stay separate '
            'and are never converted.',
        children: [
          for (final code in ledgerCurrencies)
            ChoiceRow(
              title: currencyName(code, one: true),
              detail: code,
              selected: code == viewModel.homeCurrency,
              onTap: () => Navigator.pop(sheet, code),
            ),
        ],
      ),
    );
    if (chosen == null || !mounted) return;
    setState(() => viewModel.setHomeCurrency(chosen));
  }

  Future<void> _editOwnNames() async {
    final controller = TextEditingController(
      text: viewModel.uiOwnNames.join(', '),
    );
    final entered = await showDialog<String>(
      context: context,
      builder: (dialogContext) => ControllerScope(
        controllers: [controller],
        child: AlertDialog(
          title: const Text('Your name(s)'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'As your bank writes it in an alert. It is used only to '
                'recognise money moving between your own accounts. Separate '
                'several with commas.',
                style: Theme.of(dialogContext).textTheme.bodySmall,
              ),
              const SizedBox(height: 14),
              TextField(
                controller: controller,
                autofocus: true,
                decoration: const InputDecoration(
                  hintText: 'Your Name, Y. Name',
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Cancel'),
            ),
            FilledButton(
              // The text goes out with the pop. Reading it off the controller
              // after the await would mean reaching into a route that is on its
              // way out, which is the whole mistake this scope exists to stop.
              onPressed: () => Navigator.pop(dialogContext, controller.text),
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
    // The dialog is an async gap: by the time it closes this screen may be
    // gone, and the context that was good enough to open it is not
    // automatically good enough to use again.
    if (entered != null && mounted) {
      final names = entered.split(',').map((name) => name.trim()).toList();
      // Defer past the dialog's own pop transition -- calling a mutation
      // that notifies listeners in the same frame the dialog route is still
      // unwinding is what produced the Dismissible zombie-widget bug earlier
      // in Review; the same race applies to any dialog-then-notify sequence.
      // Grabbed before the gap: after an await, reading it off a context
      // that may have gone is exactly the bug the lint is pointing at.
      final messenger = ScaffoldMessenger.of(context);
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        try {
          await viewModel.uiSetOwnNames(names);
        } catch (error) {
          if (mounted) {
            messenger.showSnackBar(
              SnackBar(
                content: Text(
                  failureText('Could not save your name(s)', error),
                ),
              ),
            );
          }
        }
      });
    }
  }
}
