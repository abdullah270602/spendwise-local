import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../app/currencies.dart';
import '../../app/failure_text.dart';
import '../../app/motion.dart';
import '../../app/theme.dart';
import '../../app/money_words.dart';
import '../../core/money.dart';
import '../../widgets/currency_kit.dart';
import '../../widgets/shape_kit.dart';
import '../settings/backup_screen.dart' show RestoreLink;
import '../settings/source_selection_screen.dart';
import '../shell/spendwise_view_model.dart';
import '../transactions/entry_parts.dart' show Reveal;
import 'alert_demo.dart';
import 'onboarding_figures.dart';

/// First run: six cards, and every one of them changes something.
///
/// The earlier version was nine pages and six hundred words, three of which
/// explained the app without advancing anything. The measured advice is
/// unanimous that those pages buy nothing -- people read about a fifth of the
/// words on a screen, and a controlled study of mobile tutorials found
/// readers no more successful than skippers and rather more likely to call
/// the task hard. So the explaining moved to the guide in Settings, and what
/// is left is the shortest path to the only moment that matters: an alert you
/// did not type becoming a line in your ledger.
///
/// That needs exactly three things -- notification access, at least one app
/// to watch, and somewhere for entries to land. Your name, a PIN, more
/// accounts and everything else are reachable later and are not on the path.
///
/// Cutting the words is not the same as leaving the screen empty. One set of
/// discs stands above all six cards and rearranges into what each is about,
/// so moving between them is one thing changing rather than five posters.
class OnboardingScreen extends StatefulWidget {
  const OnboardingScreen({super.key, required this.viewModel, this.onDone});

  final SpendWiseViewModel viewModel;

  /// What the last button does. Unset on first run, where finishing means
  /// marking onboarding complete; set when the flow is replayed from the
  /// guide, where it just closes.
  final VoidCallback? onDone;

  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends State<OnboardingScreen> {
  final controller = PageController();

  /// Held here rather than in the card, because the button that leaves the
  /// card has to know whether anything was typed: it says "Skip for now"
  /// when the field is empty, which is how the card admits it is optional
  /// without spending words saying so.
  final names = TextEditingController();
  int page = 0;

  /// Both already answered, so going on is enough. Written when the card is
  /// left, as the name is.
  late String home = viewModel.homeCurrency;
  late bool all = viewModel.homeShowsAllCurrencies;

  /// Where the pager is between cards, which is what the discs follow.
  double get _at =>
      controller.hasClients && controller.position.hasContentDimensions
      ? controller.page ?? 0
      : page.toDouble();

  bool finishing = false;

  static const _cards = 6;

  /// Which card asks for the name. Named because two places need it and a
  /// bare 3 in a switch is the kind of thing that survives a reorder.
  static const _nameCard = 3;
  static const _currencyCard = 4;

  SpendWiseViewModel get viewModel => widget.viewModel;

  @override
  void initState() {
    super.initState();
    names.text = viewModel.uiOwnNames.join(', ');
  }

  @override
  void dispose() {
    controller.dispose();
    names.dispose();
    super.dispose();
  }

  /// Written when the card is left and again when setup finishes, rather than
  /// on every keystroke, which would be a database write per letter.
  Future<void> _saveNames() async {
    final typed = names.text
        .split(',')
        .map((name) => name.trim())
        .where((name) => name.isNotEmpty)
        .toList();
    if (typed.join('\u0000') == viewModel.uiOwnNames.join('\u0000')) return;
    await viewModel.uiSetOwnNames(typed);
  }

  void _saveCurrency() => viewModel
    ..setHomeCurrency(home)
    ..setHomeShowsAllCurrencies(all);

  void _go(int next) {
    if (next < 0 || next >= _cards) return;
    FocusScope.of(context).unfocus();
    if (Motion.reduced(context)) return controller.jumpToPage(next);
    controller.animateToPage(
      next,
      // Longer than a screen takes to arrive, because this one is seven
      // things changing places and each has to be followed.
      duration: Motion.slow * 1.5,
      curve: Curves.easeInOutCubic,
    );
  }

  Future<void> _finish() async {
    if (widget.onDone case final done?) return done();
    setState(() => finishing = true);
    try {
      await _saveNames();
      await viewModel.completeOnboarding();
    } catch (error) {
      if (mounted) {
        setState(() => finishing = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(failureText('Could not finish setup', error))),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final pages = <Widget>[
      const _ShowIt(),
      _Access(viewModel: viewModel),
      _Sources(viewModel: viewModel),
      _Name(controller: names, onChanged: () => setState(() {})),
      _Currency(
        home: home,
        all: all,
        onHome: (code) => setState(() => home = code),
        onAll: (every) => setState(() => all = every),
      ),
      _Landing(
        viewModel: viewModel,
        home: home,
        onFinish: _finish,
        finishing: finishing,
      ),
    ];

    return Scaffold(
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, space) => Column(
            children: [
              AnimatedBuilder(
                animation: controller,
                builder: (context, _) =>
                    DiscStage(page: _at, height: _stageHeight(space.maxHeight)),
              ),
              Expanded(
                child: PageView(
                  controller: controller,
                  onPageChanged: (value) {
                    // Leaving the card is what commits it, in either
                    // direction: someone who types a name and swipes back has
                    // still answered the question.
                    if (page == _nameCard && value != _nameCard) _saveNames();
                    if (page == _currencyCard && value != _currencyCard) {
                      _saveCurrency();
                    }
                    setState(() => page = value);
                  },
                  children: [
                    for (var index = 0; index < pages.length; index++)
                      SingleChildScrollView(
                        padding: const EdgeInsets.fromLTRB(
                          SpendWiseTheme.gutter,
                          24,
                          SpendWiseTheme.gutter,
                          16,
                        ),
                        // The words clear out of the way sooner than they
                        // slide, so it is the discs that carry the change.
                        child: AnimatedBuilder(
                          animation: controller,
                          builder: (context, card) => Opacity(
                            opacity: (1 - (_at - index).abs() * 1.8).clamp(
                              0.0,
                              1.0,
                            ),
                            child: card,
                          ),
                          child: pages[index],
                        ),
                      ),
                  ],
                ),
              ),
              _Foot(
                page: page,
                count: _cards,
                below: page == 0 && _canRestore
                    ? RestoreLink(viewModel: viewModel)
                    : null,
                // The last card finishes from inside itself, because its
                // button has a form to save first.
                action: page == _cards - 1
                    ? null
                    : _forward(
                        skips:
                            page == 1 && !viewModel.notificationAccessGranted ||
                            page == _nameCard && names.text.trim().isEmpty,
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Somebody replaying this from the guide has a ledger already.
  bool get _canRestore {
    final model = viewModel;
    return widget.onDone == null && model is BackupKeeper
        ? (model as BackupKeeper).canRestore
        : false;
  }

  /// The discs give way to the work: a card with a form in it needs the room
  /// more than it needs the picture, and with the keyboard up there is none
  /// to give.
  double _stageHeight(double available) {
    if (MediaQuery.viewInsetsOf(context).bottom > 0) return 0;
    // Larger words need the room the same way.
    final words = MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 2.0);
    final full = (available * .27).clamp(72.0, 230.0) / words;
    final spare = available - 640 * words;
    // Under this the pile is a speck, and a speck looks like a mistake.
    final last = spare < 48 ? 0.0 : math.min(spare, 110.0);
    // Both of the last two have a form's worth to show.
    final toLast = (_at - _nameCard).clamp(0.0, 1.0);
    final height = full + (last - full) * toLast;
    return height + math.min(12, height);
  }

  /// Skipping is allowed and says so, but it is not what the card is for, so
  /// it does not get the filled button.
  Widget _forward({required bool skips}) {
    const key = ValueKey('onboarding-next');
    void go() => _go(page + 1);
    return skips
        ? SizedBox(
            width: double.infinity,
            child: TextButton(
              key: key,
              onPressed: go,
              style: TextButton.styleFrom(
                foregroundColor: SpendWiseColors.dim,
                minimumSize: const Size(48, 56),
              ),
              child: const Text('Skip for now'),
            ),
          )
        : PrimaryAction(
            key: key,
            label: page == 0 ? 'Set it up' : 'Next',
            onPressed: go,
          );
  }
}

/// How far through, and the way on.
class _Foot extends StatelessWidget {
  const _Foot({
    required this.page,
    required this.count,
    required this.action,
    this.below,
  });

  final int page;
  final int count;
  final Widget? action, below;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(
      SpendWiseTheme.gutter,
      8,
      SpendWiseTheme.gutter,
      14,
    ),
    child: Column(
      children: [
        Semantics(
          label: 'Step ${page + 1} of $count',
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              for (var index = 0; index < count; index++)
                AnimatedContainer(
                  duration: Motion.of(context, Motion.base),
                  curve: Motion.curve,
                  margin: const EdgeInsets.symmetric(horizontal: 3),
                  width: index == page ? 18 : 6,
                  height: 6,
                  decoration: ShapeDecoration(
                    color: index == page
                        ? SpendWiseColors.fg
                        : SpendWiseColors.edge,
                    shape: const StadiumBorder(),
                  ),
                ),
            ],
          ),
        ),
        Reveal(
          child: action == null
              ? null
              : Padding(padding: const EdgeInsets.only(top: 14), child: action),
        ),
        Reveal(child: below),
      ],
    ),
  );
}

/// A headline and, at most, one short line under it.
class _Say extends StatelessWidget {
  const _Say(this.headline, {this.detail, this.gap = 22});

  final String headline;
  final String? detail;

  /// To whatever it is about.
  final double gap;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(headline, style: SpendWiseType.statement),
      if (detail case final text?) ...[
        const SizedBox(height: 10),
        Text(text, style: SpendWiseType.body),
      ],
      SizedBox(height: gap),
    ],
  );
}

// ---- 1. Show it ----------------------------------------------------------

/// No welcome and no mission statement: the thing the app does, done once.
class _ShowIt extends StatelessWidget {
  const _ShowIt();

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      const _Say('Your bank already tells you everything.'),
      AlertDemo(example: AlertExample.purchase, compact: true),
    ],
  );
}

// ---- 2. The permission ---------------------------------------------------

/// The scary one, primed.
///
/// Android's own screen warns that this app could read every notification,
/// and it is right to. Saying so before it appears is what the evidence
/// shows converts; narrowing the scope converts better still than promising
/// to behave, which is why the figure ends in a wall and the next card is
/// the allowlist.
class _Access extends StatelessWidget {
  const _Access({required this.viewModel});

  final SpendWiseViewModel viewModel;

  @override
  Widget build(BuildContext context) {
    final granted = viewModel.notificationAccessGranted;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _Say(
          granted
              ? 'Done. It can see your alerts.'
              : 'Android is about to warn you.',
          detail: granted
              ? null
              : 'It will say SpendWise can read every notification. It reads '
                    'only the apps you pick next.',
        ),
        const _Line(
          'Nothing leaves the phone',
          icon: Icons.lock_outline_rounded,
        ),
        if (granted)
          const _Line('Notification access on', icon: Icons.check_rounded)
        else ...[
          const SizedBox(height: 12),
          PrimaryAction(
            label: 'Open the setting',
            onPressed: viewModel.requestNotificationAccess,
          ),
          const SizedBox(height: 16),
          Text(
            'Toggle greyed out? App info, then the menu, then Allow '
            'restricted settings.',
            style: SpendWiseType.meta,
          ),
        ],
      ],
    );
  }
}

/// A fact with a mark in front of it, for the two places a tick is the news.
class _Line extends StatelessWidget {
  const _Line(this.text, {required this.icon, this.detail});

  final String text;
  final String? detail;
  final IconData icon;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 20, color: SpendWiseColors.keep),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(text, style: SpendWiseType.row),
              if (detail case final detail?)
                Text(detail, style: SpendWiseType.meta),
            ],
          ),
        ),
      ],
    ),
  );
}

// ---- 3. Which apps -------------------------------------------------------

/// The allowlist, which is the trust argument rather than a page about trust.
class _Sources extends StatelessWidget {
  const _Sources({required this.viewModel});

  final SpendWiseViewModel viewModel;

  @override
  Widget build(BuildContext context) {
    final chosen = viewModel.sources.where((item) => item.enabled).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const _Say(
          'Which apps talk about money?',
          detail: 'Everything else stays invisible.',
        ),
        if (chosen.isNotEmpty) ...[
          SourceGrid(sources: chosen),
          const SizedBox(height: 24),
        ],
        OutlinedButton(
          onPressed: () => Navigator.push(
            context,
            MaterialPageRoute<void>(
              builder: (_) => SourceSelectionScreen(viewModel: viewModel),
            ),
          ),
          child: Text(chosen.isEmpty ? 'Choose apps' : 'Change the list'),
        ),
      ],
    );
  }
}

// ---- 4. Who you are, in their words --------------------------------------

/// The one thing the app cannot read off a notification: which name in it is
/// yours.
///
/// Banks name the account holder when money moves between that person's own
/// accounts. Knowing the name lets the reconciler pair those two legs into
/// one transfer instead of filing a spend and an income that never happened.
///
/// Asked here rather than left to Settings because the answer is worth most
/// before any alert arrives. Reconciliation runs on ingest and skips anything
/// already resolved by hand, so a transfer misfiled while this was blank and
/// then corrected manually can never be re-derived correctly, whatever is
/// typed later.
///
/// Optional, and visibly so: the button below says "Skip for now" until
/// something is typed. This app's argument is that it needs no account and no
/// signup, and a first-run screen demanding a name is the most signup-shaped
/// thing it could do.
class _Name extends StatelessWidget {
  const _Name({required this.controller, required this.onChanged});

  final TextEditingController controller;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      const _Say(
        'What name is on your alerts?',
        detail: 'Only to spot money you send yourself.',
      ),
      TextField(
        controller: controller,
        textCapitalization: TextCapitalization.words,
        autocorrect: false,
        onChanged: (_) => onChanged(),
        decoration: InputDecoration(
          labelText: 'Your name(s)',
          // The example shows how banks shout, and shows the comma
          // convention -- but showing a convention is not stating it, and
          // anyone with a second name variant has to be told, not hinted at.
          helperText: 'Several? Use commas.',
          helperMaxLines: 2,
          helperStyle: SpendWiseType.meta,
          hintText: 'AMINA R KHAN, A KHAN',
        ),
      ),
      const SizedBox(height: 26),
    ],
  );
}

// ---- 5. Which currency leads ---------------------------------------------

/// What everything is counted in, and whether Home shows the rest.
///
/// Asked of everyone, before the first account, because that account is opened
/// in it and because a total changing its currency later is a surprise. It
/// shows what the answers do rather than explaining them, and both are already
/// given, so somebody with one currency only has to go on.
class _Currency extends StatelessWidget {
  const _Currency({
    required this.home,
    required this.all,
    required this.onHome,
    required this.onAll,
  });

  final String home;
  final bool all;
  final ValueChanged<String> onHome;
  final ValueChanged<bool> onAll;

  @override
  Widget build(BuildContext context) {
    final stacked = typeStacks(context);
    final label = Eyebrow('On Home, show', color: SpendWiseColors.fg);
    final choice = ViewToggle(
      options: ['All currencies', 'Only $home'],
      spoken: ['All currencies', 'Only ${currencyName(home)}'],
      selected: all ? 0 : 1,
      onSelected: (i) => onAll(i == 0),
      snug: true,
      wide: stacked,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const _Say(
          'What is your home currency?',
          detail:
              'Your main number, everywhere. Other currencies stay separate '
              'and are never converted.',
          // The control keeps seven of its own above and below.
          gap: 11,
        ),
        CurrencyToggle(selected: home, onSelected: onHome, wide: true),
        const SizedBox(height: 5),
        HomeCurrencyFigure(home: home, all: all),
        const SizedBox(height: 12),
        if (stacked) ...[
          label,
          choice,
        ] else
          Row(
            children: [
              label,
              const SizedBox(width: 8),
              Expanded(
                child: Align(alignment: Alignment.centerRight, child: choice),
              ),
            ],
          ),
      ],
    );
  }
}

// ---- 6. Where it lands, and the first win --------------------------------

/// One account, then a look in the notification tray.
///
/// The last card has to end on something happening rather than on a list of
/// things still undone. SpendWise cannot manufacture a bank alert, but
/// Android is still holding whatever sits in the shade, and often enough
/// that is a real transaction the app can file straight away.
class _Landing extends StatefulWidget {
  const _Landing({
    required this.viewModel,
    required this.home,
    required this.onFinish,
    required this.finishing,
  });

  final SpendWiseViewModel viewModel;

  /// As just chosen, and so before it is written down: this card is on its way
  /// in while the one that asks is still leaving.
  final String home;
  final VoidCallback onFinish;
  final bool finishing;

  @override
  State<_Landing> createState() => _LandingState();
}

class _LandingState extends State<_Landing> with AutomaticKeepAliveClientMixin {
  final name = TextEditingController(text: 'Everyday');
  final suffix = TextEditingController();
  final balance = TextEditingController();
  final formKey = GlobalKey<FormState>();
  final attached = <String>{};
  String type = 'Bank';
  bool saving = false;
  bool scanning = false;

  /// Whether the form is open. It starts open when there is nothing yet and
  /// folds away after each save, so what you see is what exists.
  bool adding = false;
  int? found;

  static const types = ['Bank', 'Wallet', 'Cash', 'Credit card', 'Savings'];

  SpendWiseViewModel get viewModel => widget.viewModel;

  /// Going back to change the home currency must not lose what is typed here.
  @override
  bool get wantKeepAlive => true;

  /// The currency this account is opened in: the one that leads, even when
  /// that is changed by going back, until another is chosen for this one.
  String? _chosen;
  String get _openingCurrency => _chosen ?? widget.home;

  @override
  void dispose() {
    name.dispose();
    suffix.dispose();
    balance.dispose();
    super.dispose();
  }

  /// Whether the form is holding something a person typed.
  ///
  /// Mirrors `open` in [build]: the form stands open by itself when there is
  /// no account yet, and the name field arrives pre-filled, so on first run
  /// this is true before anything has been touched -- which is right, since
  /// adding the account is the whole job of the card.
  bool get _hasDraft =>
      (adding || viewModel.accounts.isEmpty) &&
      (name.text.trim().isNotEmpty ||
          suffix.text.trim().isNotEmpty ||
          balance.text.trim().isNotEmpty ||
          attached.isNotEmpty);

  Future<bool> _add() async {
    if (!formKey.currentState!.validate()) return false;
    final opening = Money.tryParseTyped(
      balance.text.trim(),
      currency: _openingCurrency,
    );
    setState(() => saving = true);
    try {
      await viewModel.uiAddDetailedAccount(
        AccountCreationDraft(
          name: name.text.trim(),
          type: type,
          currency: _openingCurrency,
          openingBalance: MoneyViewData(
            opening?.minorUnits ?? 0,
            currency: _openingCurrency,
          ),
          suffix: suffix.text.trim(),
          sourcePackages: {...attached},
        ),
      );
      if (!mounted) return true;
      FocusScope.of(context).unfocus();
      setState(() {
        adding = false;
        name.text = '';
        suffix.clear();
        balance.clear();
        attached.clear();
        type = 'Bank';
        _chosen = null;
      });
      return true;
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(failureText('Could not add the account', error)),
          ),
        );
      }
      return false;
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  Future<void> _scanThenFinish() async {
    // Anything typed into the form is added before leaving.
    //
    // This button is full-bleed and filled and sits under a card headed
    // "Where should it all land?"; saving is an outlined button a third of
    // its width. Tapping the obvious one used to walk away with the account
    // in the form and say nothing, which is both a loss of work and the one
    // way to finish setup with the empty ledger Review then complains about.
    if (_hasDraft && !await _add()) return;
    setState(() => scanning = true);
    try {
      final scan = await viewModel.uiScanNotificationTray();
      if (mounted) setState(() => found = scan.queuedCount);
    } catch (_) {
      // An empty tray is the ordinary case, not a failure worth reporting.
    } finally {
      if (mounted) setState(() => scanning = false);
    }
    widget.onFinish();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final accounts = viewModel.accounts;
    final enabled = viewModel.sources.where((item) => item.enabled).toList();
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;
    final open = adding || accounts.isEmpty;

    return Form(
      key: formKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _Say(
            accounts.isEmpty
                ? 'Where should it all land?'
                : 'Add as many as you like.',
            detail: accounts.isEmpty
                ? 'Last digits match an alert to its account.'
                : null,
          ),
          if (accounts.isEmpty) ...[
            RoutingFigure(suffix: suffix.text.trim(), currency: widget.home),
            const SizedBox(height: 22),
          ],
          for (final account in accounts)
            _Line(
              account.suffix.isEmpty
                  ? account.name
                  : '${account.name} · ${account.suffix}',
              icon: Icons.check_rounded,
              detail: account.sources.isEmpty
                  ? 'No app attached yet'
                  : account.sources.map((item) => item.label).join(', '),
            ),
          if (accounts.isNotEmpty) const SizedBox(height: 8),
          if (open) ...[
            TextFormField(
              controller: name,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(labelText: 'Name'),
              validator: (value) =>
                  (value ?? '').trim().isEmpty ? 'Needs a name' : null,
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: DropdownButtonFormField<String>(
                    initialValue: type,
                    // Without this the button takes the width of its widest
                    // entry, which is wider than half a narrow phone.
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'Type'),
                    items: [
                      for (final option in types)
                        DropdownMenuItem(value: option, child: Text(option)),
                    ],
                    onChanged: (value) => setState(() => type = value ?? type),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: TextFormField(
                    controller: suffix,
                    keyboardType: TextInputType.number,
                    // The figure above quotes whatever is typed here, so the
                    // example is about this account within a keypress.
                    onChanged: (_) => setState(() {}),
                    decoration: const InputDecoration(
                      labelText: 'Last digits',
                      hintText: '4821',
                    ),
                    validator: (value) {
                      final text = (value ?? '').trim();
                      if (text.isEmpty) return null;
                      return RegExp(r'^\d{2,8}$').hasMatch(text)
                          ? null
                          : '2 to 8 digits';
                    },
                  ),
                ),
              ],
            ),
            CurrencyField(
              currency: _openingCurrency,
              onChanged: (code) => setState(() => _chosen = code),
            ),
            TextFormField(
              controller: balance,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: InputDecoration(
                labelText: 'Balance now',
                prefixText: '$_openingCurrency  ',
                prefixStyle: SpendWiseType.lead.copyWith(
                  color: SpendWiseColors.dim,
                ),
              ),
              validator: (value) {
                final text = (value ?? '').trim();
                if (text.isEmpty) return null;
                return Money.tryParseTyped(text, currency: _openingCurrency) ==
                        null
                    ? 'Not an amount'
                    : null;
              },
            ),
            const SizedBox(height: 20),
            // The half of setup that decides whether an alert ever finds its
            // way home. Leaving it for later is how an account ends up
            // watching nothing at all.
            const Text(
              'Which app tells you about it?',
              style: SpendWiseType.rowStrong,
            ),
            const SizedBox(height: 10),
            SourceChips(
              sources: enabled,
              selected: attached,
              isShared: viewModel.uiIsSharedSource,
              onToggle: (package) => setState(() {
                if (attached.contains(package)) {
                  attached.remove(package);
                } else {
                  attached.add(package);
                }
              }),
            ),
            const SizedBox(height: 20),
            Row(
              children: [
                OutlinedButton(
                  onPressed: saving ? null : _add,
                  child: Text(saving ? 'Adding…' : 'Add it'),
                ),
                if (accounts.isNotEmpty) ...[
                  const SizedBox(width: 10),
                  TextButton(
                    onPressed: () => setState(() => adding = false),
                    style: TextButton.styleFrom(
                      foregroundColor: SpendWiseColors.dim,
                    ),
                    child: const Text('Cancel'),
                  ),
                ],
              ],
            ),
          ] else
            OutlinedButton(
              onPressed: () => setState(() {
                adding = true;
                name.text = '';
              }),
              child: const Text('Add another account'),
            ),
          const SizedBox(height: 26),
          if (found case final count?)
            Padding(
              padding: const EdgeInsets.only(bottom: 14),
              child: Text(
                count > 0
                    ? '$count already waiting in your notifications.'
                    : 'Nothing waiting yet. The next alert lands on its own.',
                style: SpendWiseType.body,
              ),
            ),
          PrimaryAction(
            label: scanning ? 'Looking…' : 'Open SpendWise',
            busy: widget.finishing || scanning,
            onPressed: _scanThenFinish,
          ),
          SizedBox(height: keyboard > 0 ? keyboard + 12 : 0),
        ],
      ),
    );
  }
}
