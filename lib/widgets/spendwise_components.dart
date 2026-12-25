import 'package:flutter/material.dart';

import '../app/motion.dart';
import '../app/theme.dart';
import '../features/shell/spendwise_view_model.dart';
import 'glaze_kit.dart';
import 'shape_kit.dart';

String formatMoney(MoneyViewData money, {bool signed = false}) {
  final value = money.majorUnits.abs();
  final fixed = value.toStringAsFixed(2);
  final pieces = fixed.split('.');
  final whole = pieces.first;
  final grouped = whole.replaceAllMapped(
    RegExp(r'\B(?=(\d{3})+(?!\d))'),
    (m) => ',',
  );
  final decimals = pieces.last == '00' ? '' : '.${pieces.last}';
  final prefix = signed
      ? (money.minorUnits < 0 ? '−' : '+')
      : (money.minorUnits < 0 ? '−' : '');
  return '$prefix${money.currency} $grouped$decimals';
}

String titleCase(String value) {
  if (value.isEmpty) return value;
  return '${value[0].toUpperCase()}${value.substring(1)}';
}

/// The mark: four discs on their way from everything that arrived to what is
/// still yours. It is Home's form with the days left out.
class SpendWiseMark extends StatelessWidget {
  const SpendWiseMark({super.key, this.size = 36});

  final double size;

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'SpendWise',
    image: true,
    child: SizedBox.square(
      dimension: size,
      child: CustomPaint(painter: _MarkPainter()),
    ),
  );
}

class _MarkPainter extends CustomPainter with GroundAware {
  static const _radii = [.5, .4, .33, .3];

  @override
  void paint(Canvas canvas, Size size) {
    for (var i = 0; i < _radii.length; i++) {
      paintDisc(
        canvas,
        center: Offset(size.width * (.2 + .2 * i), size.height / 2),
        radius: size.height * _radii[i],
        tilt: .34,
        thickness: size.width * .05,
        color: Color.lerp(
          SpendWiseColors.bg,
          SpendWiseColors.keep,
          .4 + .2 * i,
        )!,
      );
    }
  }

  @override
  bool shouldRepaint(_MarkPainter old) => groundMoved(old);
}

class SectionHeading extends StatelessWidget {
  const SectionHeading(this.title, {super.key});

  final String title;

  @override
  Widget build(BuildContext context) =>
      Semantics(header: true, child: Eyebrow(title));
}

/// One card of rows, and what they have in common said above it.
///
/// The settings family is built from nothing else, so the space around a
/// group is decided here once. Rows are told apart by their own height: a
/// rule between them would only repeat what the icons already do.
class SettingsGroup extends StatelessWidget {
  const SettingsGroup({super.key, this.title, required this.children});

  final String? title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 26),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (title case final title?) ...[
          Padding(
            padding: const EdgeInsets.only(left: 16),
            child: SectionHeading(title),
          ),
          const SizedBox(height: 8),
        ],
        Card(
          clipBehavior: Clip.antiAlias,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Column(children: children),
          ),
        ),
      ],
    ),
  );
}

/// A row that leads somewhere. [detail] is what is set behind it now, or the
/// one thing the title cannot say; never the title again.
class SettingsRow extends StatelessWidget {
  const SettingsRow({
    super.key,
    required this.icon,
    required this.title,
    required this.onTap,
    this.detail,
    this.trailing = Icons.chevron_right_rounded,
  });

  final IconData icon;
  final String title;
  final String? detail;
  final IconData trailing;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => ListTile(
    leading: Icon(icon, size: 22),
    title: Text(title),
    subtitle: detail == null ? null : Text(detail!),
    trailing: Icon(trailing, size: 20),
    onTap: onTap,
  );
}

/// One of several answers in a card, ticked when it is the one in force.
class PickRow extends StatelessWidget {
  const PickRow({
    super.key,
    required this.title,
    required this.selected,
    required this.onTap,
    this.icon,
    this.detail,
  });

  final IconData? icon;
  final String title;
  final String? detail;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    selected: selected,
    child: ListTile(
      leading: icon == null ? null : Icon(icon, size: 22),
      title: Text(title),
      subtitle: detail == null ? null : Text(detail!),
      trailing: AnimatedScale(
        scale: selected ? 1 : 0,
        duration: Motion.of(context, Motion.base),
        curve: Motion.curve,
        child: Icon(Icons.check_rounded, size: 20, color: SpendWiseColors.keep),
      ),
      onTap: onTap,
    ),
  );
}

/// One answer out of a loose handful, for lists too short or too uneven to be
/// rows.
class PickChip extends StatelessWidget {
  const PickChip({
    super.key,
    required this.label,
    required this.selected,
    required this.onSelected,
  });

  final String label;
  final bool selected;
  final ValueChanged<bool> onSelected;

  @override
  Widget build(BuildContext context) => FilterChip(
    label: Text(
      label,
      style: SpendWiseType.eyebrow.copyWith(
        color: selected ? SpendWiseColors.bg : SpendWiseColors.fg,
      ),
    ),
    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 9),
    showCheckmark: false,
    selected: selected,
    onSelected: onSelected,
  );
}

/// The one promise the whole app is built on, said once and quietly.
class PrivacyNote extends StatelessWidget {
  const PrivacyNote({super.key});

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 16),
    child: Text(
      'Encrypted on this phone. No account, no cloud, and no permission to '
      'use the internet.',
      style: SpendWiseType.meta,
    ),
  );
}
