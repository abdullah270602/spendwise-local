import 'package:flutter/material.dart';
import 'package:intl/intl.dart' show DateFormat;

import '../../app/failure_text.dart';
import '../../app/theme.dart';
import '../../widgets/shape_kit.dart';
import '../../widgets/spendwise_components.dart';
import '../shell/spendwise_view_model.dart';

class ExportScreen extends StatefulWidget {
  const ExportScreen({super.key, required this.viewModel});
  final SpendWiseViewModel viewModel;
  @override
  State<ExportScreen> createState() => _ExportScreenState();
}

class _ExportScreenState extends State<ExportScreen> {
  ExportFormat format = ExportFormat.csv;
  DateTimeRange? range;
  final accountIds = <String>{};
  final kinds = <TransactionKind>{};
  final categories = <String>{};
  bool evidence = false, busy = false;
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Export data')),
    body: SafeArea(
      top: false,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(
          SpendWiseTheme.gutter,
          10,
          SpendWiseTheme.gutter,
          48,
        ),
        children: [
          SettingsGroup(
            title: 'Format',
            children: [
              PickRow(
                icon: Icons.table_view_outlined,
                title: 'CSV',
                detail: 'Opens in any spreadsheet',
                selected: format == ExportFormat.csv,
                onTap: () => setState(() => format = ExportFormat.csv),
              ),
              PickRow(
                icon: Icons.data_object_rounded,
                title: 'JSON',
                detail: 'For another program to read',
                selected: format == ExportFormat.json,
                onTap: () => setState(() => format = ExportFormat.json),
              ),
            ],
          ),
          SettingsGroup(
            title: 'What goes in',
            children: [
              ListTile(
                leading: const Icon(Icons.date_range_outlined, size: 22),
                title: const Text('Dates'),
                subtitle: Text(
                  range == null
                      ? 'All of them'
                      : '${_date(range!.start)} to ${_date(range!.end)}',
                ),
                trailing: range == null
                    ? const Icon(Icons.chevron_right_rounded, size: 20)
                    : IconButton(
                        tooltip: 'Clear dates',
                        onPressed: () => setState(() => range = null),
                        icon: const Icon(Icons.close_rounded, size: 20),
                      ),
                onTap: _pickDates,
              ),
              SwitchListTile(
                secondary: const Icon(Icons.format_quote_rounded, size: 22),
                title: const Text('Original alerts'),
                subtitle: const Text(
                  'Word for word, and how each one was read',
                ),
                value: evidence,
                onChanged: (v) => setState(() => evidence = v),
              ),
            ],
          ),
          _filter('Only these accounts', {
            for (final a in widget.viewModel.accounts) a.id: a.name,
          }, accountIds),
          _filter('Only these kinds', {
            for (final kind in TransactionKind.values)
              kind: titleCase(kind.name),
          }, kinds),
          _filter('Only these categories', {
            for (final t in widget.viewModel.transactions)
              t.category: t.category,
          }, categories),
          PrimaryAction(label: 'Create export', busy: busy, onPressed: _export),
          const SizedBox(height: 14),
          Text(
            'The file is not encrypted. Anyone who has it can read it.',
            textAlign: TextAlign.center,
            style: SpendWiseType.meta,
          ),
        ],
      ),
    ),
  );

  /// Nothing chosen means nothing is left out, which is why these say "only".
  Widget _filter<T>(String title, Map<T, String> options, Set<T> chosen) =>
      options.isEmpty
      ? const SizedBox.shrink()
      : Padding(
          padding: const EdgeInsets.only(bottom: 26),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SectionHeading(title),
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                children: [
                  for (final MapEntry(:key, :value) in options.entries)
                    PickChip(
                      label: value,
                      selected: chosen.contains(key),
                      onSelected: (on) => setState(
                        () => on ? chosen.add(key) : chosen.remove(key),
                      ),
                    ),
                ],
              ),
            ],
          ),
        );

  Future<void> _pickDates() async {
    final result = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2000),
      lastDate: DateTime.now(),
      initialDateRange: range,
    );
    if (result != null && mounted) setState(() => range = result);
  }

  Future<void> _export() async {
    setState(() => busy = true);
    try {
      await widget.viewModel.uiExportLedger(
        ExportRequest(
          format: format,
          from: range?.start,
          to: range?.end,
          accountIds: accountIds,
          kinds: kinds,
          categories: categories,
          includeEvidence: evidence,
        ),
      );
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('Export saved')));
      }
    } on ExportCancelledException {
      // The Android document picker was closed without creating a file.
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(failureText('Could not create export', error)),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  static String _date(DateTime d) => DateFormat('d MMM y').format(d);
}
