import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../app/currencies.dart';
import '../../app/money_words.dart';
import '../../app/theme.dart';
import '../../widgets/entry_mark.dart';
import '../../widgets/money_figure.dart';
import '../accounts/account_mark.dart';
import '../shell/spendwise_view_model.dart';
import 'review_rules.dart';

/// What a question is shown with: the alert as it arrived, or, for an entry
/// that never came from one, what the entry says.
class AlertSample {
  AlertSample({
    required this.source,
    required this.title,
    required String body,
    this.at,
    this.package,
    this.entry,
  }) : body = _after(title.trim(), body.trim());

  /// An alert is kept with its title run into its words. The card sets the
  /// title on a line of its own, so it is not said again under it.
  static String _after(String title, String body) {
    if (title.isEmpty || !body.startsWith(title)) return body;
    final rest = body.substring(title.length);
    return rest.isEmpty || rest.startsWith(RegExp(r'\s'))
        ? rest.trimLeft()
        : body;
  }

  AlertSample.ofAlert(AlertViewData alert)
    : this(
        source: alert.sourceLabel,
        title: alert.title,
        body: alert.body,
        at: alert.observedAt,
        package: alert.packageName,
      );

  final String source;
  final String title;
  final String body;
  final DateTime? at;
  final String? package;

  /// What was made of it, when anything was.
  final TransactionViewData? entry;

  /// The alert [rule] turns on: the one it quotes, if it can be found.
  static AlertSample of(ReviewRule rule, SpendWiseViewModel viewModel) {
    if (rule.opensAlertReader) {
      final alerts = viewModel.uiAlerts(packageName: rule.alertPackage);
      if (alerts.isNotEmpty) return AlertSample.ofAlert(alerts.first);
    }
    final ids = rule.primary.decision.transactionIds.toSet();
    final entries = viewModel.transactions.where((e) => ids.contains(e.id));
    AlertSample? first;
    for (final entry in entries) {
      for (final proof in entry.evidence) {
        if (proof.body.trim().isEmpty) continue;
        final sample = AlertSample(
          source: proof.sourceLabel,
          title: proof.title,
          body: proof.body,
          at: proof.observedAt,
          package: proof.packageName,
          entry: entry,
        );
        if (rule.highlights.isEmpty ||
            rule.highlights.any(proof.body.toLowerCase().contains)) {
          return sample;
        }
        first ??= sample;
      }
    }
    final entry = entries.firstOrNull;
    return first ??
        AlertSample(
          source: entry?.accountName ?? '',
          title: entry?.title ?? '',
          body: entry == null ? rule.evidence ?? '' : entry.category,
          at: entry?.occurredAt,
          entry: entry,
        );
  }
}

/// An alert, drawn the way the phone drew it: whose it is, when, and every
/// word it said.
class AlertCard extends StatelessWidget {
  const AlertCard({
    super.key,
    required this.sample,
    required this.viewModel,
    this.highlights = const [],
    this.note,
    this.maxLines,
  });

  final AlertSample sample;
  final SpendWiseViewModel viewModel;

  /// Phrases a decision turned on, set in full strength.
  final List<String> highlights;

  /// What became of it, under its words.
  final String? note;
  final int? maxLines;

  @override
  Widget build(BuildContext context) {
    final entry = sample.entry;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: SpendWiseColors.surfaceRaised,
        borderRadius: SpendWiseRadius.panel,
        border: Border.all(color: SpendWiseColors.line),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 18, 18),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _face(),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    [
                      if (sample.source.isNotEmpty) sample.source,
                      if (sample.at case final at?)
                        DateFormat('d MMM, HH:mm').format(at.toLocal()),
                    ].join(' · '),
                    style: SpendWiseType.metaTight,
                  ),
                  if (sample.title.trim().isNotEmpty) ...[
                    const SizedBox(height: 3),
                    Text(sample.title.trim(), style: SpendWiseType.rowStrong),
                  ],
                  if (sample.body.trim().isNotEmpty) ...[
                    const SizedBox(height: 3),
                    Text.rich(
                      TextSpan(children: _words()),
                      style: SpendWiseType.body,
                      maxLines: maxLines,
                      overflow: maxLines == null ? null : TextOverflow.ellipsis,
                    ),
                  ],
                  if (note case final note?) ...[
                    const SizedBox(height: 8),
                    Text(note, style: SpendWiseType.meta),
                  ],
                  if (entry != null) ...[
                    const SizedBox(height: 12),
                    _figure(entry),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _figure(TransactionViewData entry) {
    final (:lead, :state, beside: _, rate: _, asks: _, accountId: _) = viewModel
        .moneyOf(entry);
    final own = entry.kind == TransactionKind.transfer;
    final waiting = state == CostState.waiting;
    final money = own ? lead.absolute : lead;
    final figure = waiting
        ? formatMoney(money, signed: !own)
        : viewModel.wordsFor(money, signed: !own);
    return Text.rich(
      figureSpan(
        figure,
        style: SpendWiseType.amount.copyWith(
          color: waiting
              ? SpendWiseColors.dim
              : switch (entry.kind) {
                  TransactionKind.income => SpendWiseColors.keep,
                  TransactionKind.expense => SpendWiseColors.spend,
                  TransactionKind.transfer => SpendWiseColors.mine,
                },
        ),
      ),
      semanticsLabel: spoken(figure),
    );
  }

  static const _size = 40.0;

  /// The app that sent it, or failing that the account it was about.
  Widget _face() {
    for (final app in viewModel.sources) {
      if (app.packageName == sample.package && app.iconPng != null) {
        return AppIcon(app, size: _size);
      }
    }
    final entry = sample.entry;
    if (entry != null) {
      for (final account in viewModel.accounts) {
        if (account.id == entry.accountId) {
          return AccountMark(
            viewModel: viewModel,
            account: account,
            size: _size,
          );
        }
      }
      return CategoryMark(entry.category, tone: SpendWiseColors.dim);
    }
    return SizedBox.square(
      dimension: _size,
      child: Icon(
        Icons.notifications_outlined,
        size: 26,
        color: SpendWiseColors.dim,
      ),
    );
  }

  List<TextSpan> _words() {
    final text = sample.body.trim();
    if (highlights.isEmpty) return [TextSpan(text: text)];
    final strong = TextStyle(
      color: SpendWiseColors.fg,
      fontWeight: FontWeight.w600,
    );
    final spans = <TextSpan>[];
    text.splitMapJoin(
      RegExp(highlights.map(RegExp.escape).join('|'), caseSensitive: false),
      onMatch: (match) {
        spans.add(TextSpan(text: match[0], style: strong));
        return '';
      },
      onNonMatch: (rest) {
        spans.add(TextSpan(text: rest));
        return '';
      },
    );
    return spans;
  }
}
