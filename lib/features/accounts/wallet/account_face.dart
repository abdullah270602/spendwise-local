import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../../app/currencies.dart';
import '../../../app/money_words.dart';
import '../../../app/motion.dart';
import '../../../app/theme.dart';
import '../../shell/spendwise_view_model.dart';
import '../account_mark.dart';
import '../account_sheets.dart';
import 'banknote.dart';
import 'card_tint.dart';
import 'wallet_kit.dart';

/// "Wallet ··9012": what an account is and which one.
String accountDetail(AccountViewData account) => [
  accountTypeLabel(account.type),
  if (account.suffix.isNotEmpty) '··${account.suffix}',
].join(' ');

/// What a balance says on a card. Nearly every account keeps the [home]
/// currency; one that does not has to say so, in the card's own ink because
/// the grey of the page was never mixed for it.
TextSpan faceBalance(
  AccountViewData account,
  int minor,
  String home, {
  required TextStyle style,
}) => account.currency == home
    ? TextSpan(text: formatBalance(minor), style: style)
    : TextSpan(
        style: style,
        children: [
          if (minor < 0) const TextSpan(text: '−'),
          TextSpan(
            text: '${account.currency}\u00A0',
            style: TextStyle(
              fontFamily: SpendWiseType.sans,
              fontSize: style.fontSize! * .7,
              fontWeight: FontWeight.w500,
              letterSpacing: 0,
              color: style.color!.withValues(alpha: .72),
            ),
          ),
          TextSpan(
            text: formatAmount(
              MoneyViewData(minor, currency: account.currency),
            ),
          ),
        ],
      );

/// Whether the type is too large for a name and a balance on one line.
bool faceStacks(BuildContext context) =>
    MediaQuery.textScalerOf(context).scale(16) > 21;

/// The least that names a card.
double faceStrip(BuildContext context) => faceStacks(context)
    ? MediaQuery.textScalerOf(context).scale(41) + 20
    : math.max(50, MediaQuery.textScalerOf(context).scale(38));

double faceHeight(BuildContext context, double width) => math.max(
  width * .56,
  faceStrip(context) + MediaQuery.textScalerOf(context).scale(56) + 34,
);

/// An account as the thing it is in a wallet: a card in its bank's colour, or
/// banknotes. Its top strip names it; the rest shows once it is out.
class AccountFace extends StatefulWidget {
  const AccountFace({
    super.key,
    required this.viewModel,
    required this.account,
    required this.strip,
    this.out = const AlwaysStoppedAnimation(1),
    this.up = const AlwaysStoppedAnimation(1),
    this.light,
    this.glint,
    this.step = 0,
    this.alike = false,
    this.whole = false,
    this.behind = false,
  });

  final SpendWiseViewModel viewModel;
  final AccountViewData account;
  final double strip;

  /// 0 while only the strip shows, 1 for the whole face.
  final ValueListenable<double> out;

  /// 0 while it is down in a closed wallet, and nothing is said on it.
  final ValueListenable<double> up;

  /// Where along the face the light falls, asked again whenever [light] says.
  final Listenable? light;
  final double Function()? glint;

  /// How far forward it stands, 0..1.
  final double step;

  /// Another card has the same name, so this one gives its digits too.
  final bool alike;

  /// It is never seen by its strip alone.
  final bool whole;

  /// A note with other notes further back in the pack: its own sheets keep in
  /// behind it until it is out, or their edges would run across its strip.
  final bool behind;

  @override
  State<AccountFace> createState() => _AccountFaceState();
}

class _AccountFaceState extends State<AccountFace> {
  static const _side = 16.0;
  static const _large = 30.0, _small = 17.5;
  static const _corner = BorderRadius.all(Radius.circular(16));

  Color? _tint;
  SourceViewData? _app;

  @override
  void initState() {
    super.initState();
    _read();
  }

  @override
  void didUpdateWidget(AccountFace oldWidget) {
    super.didUpdateWidget(oldWidget);
    _read();
  }

  void _read() {
    final app = _app = accountApp(widget.viewModel, widget.account);
    _tint = app == null ? null : knownTint(app);
    if (app == null || _tint != null) return;
    readTint(app).then((tint) {
      if (mounted && tint != null) setState(() => _tint = tint);
    });
  }

  @override
  Widget build(BuildContext context) =>
      LayoutBuilder(builder: (context, space) => _face(context, space.biggest));

  Widget _face(BuildContext context, Size size) {
    final AccountFace(:account, :strip) = widget;
    final note = account.isCash;
    final stacked = faceStacks(context);
    final minor = account.balance.minorUnits;
    final home = widget.viewModel.homeCurrency;
    final ink = note ? noteInk(account.currency) : walletInk;
    final quiet = note
        ? noteInkDim(account.currency)
        : walletInk.withValues(alpha: .76);
    final money = SpendWiseType.figure.copyWith(
      fontSize: _large,
      letterSpacing: -.9,
      color: minor < 0
          ? (note ? noteGone : Color.lerp(walletGone, Colors.white, .35))
          : minor == 0
          ? quiet
          : ink,
    );
    final mark = stacked ? 38.0 : 30.0;
    const left = _side, gap = 11.0;

    // The figure is laid out once at its full size and only scaled after.
    final ruler = TextPainter(
      text: faceBalance(account, minor, home, style: money),
      textDirection: TextDirection.ltr,
      textScaler: MediaQuery.textScalerOf(context),
    )..layout();
    final figure = ruler.width;
    ruler.dispose();
    final room = stacked
        ? size.width - left - mark - gap - 16
        : (size.width - left - mark) * .52;
    final small = math.min(_small / _large, room / figure);

    final name = Text.rich(
      TextSpan(
        text: account.name,
        children: [
          if (widget.alike && account.suffix.isNotEmpty)
            TextSpan(
              text: '  ··${account.suffix}',
              style: TextStyle(color: quiet),
            ),
        ],
      ),
      maxLines: stacked ? 1 : 2,
      overflow: TextOverflow.ellipsis,
      style: SpendWiseType.rowStrong.copyWith(color: ink, height: 1.2),
    );
    final detail = [
      if (accountDetail(account) case final kind when kind != account.name)
        kind,
      if (account.institution.isNotEmpty && account.institution != account.name)
        account.institution,
    ].join(' · ');

    final face = Stack(
      clipBehavior: Clip.none,
      children: [
        if (!note) _Ghost(account: account, app: _app, size: size),
        Positioned.fill(
          child: RepaintBoundary(
            child: CustomPaint(
              painter: _Sheen(widget.light, widget.glint, paper: note),
            ),
          ),
        ),
        Positioned(
          left: left,
          right: stacked || widget.whole ? 16 : 16 + figure * small + 12,
          top: 0,
          height: strip,
          child: ValueListenableBuilder(
            valueListenable: widget.up,
            builder: (_, up, child) =>
                Opacity(opacity: _said(up), child: child),
            child: Row(
              children: [
                AccountMark(
                  viewModel: widget.viewModel,
                  account: account,
                  size: mark,
                ),
                const SizedBox(width: gap),
                Expanded(
                  child: stacked
                      // Over its figure, until that has gone to the foot.
                      ? ValueListenableBuilder(
                          valueListenable: widget.out,
                          builder: (_, out, child) => Align(
                            alignment: Alignment(-1, -.52 * (1 - out)),
                            child: child,
                          ),
                          child: FittedBox(fit: BoxFit.scaleDown, child: name),
                        )
                      : name,
                ),
              ],
            ),
          ),
        ),
        Positioned.fill(
          child: Flow(
            clipBehavior: Clip.none,
            delegate: _Landing(
              widget.out,
              widget.up,
              strip: strip,
              small: small,
              left: stacked ? left + mark + gap : null,
            ),
            children: [
              TweenAnimationBuilder<int>(
                tween: IntTween(end: minor),
                duration: Motion.of(context, Motion.slow),
                curve: Motion.curve,
                builder: (_, value, _) => Text.rich(
                  faceBalance(account, value, home, style: money),
                  style: money,
                  semanticsLabel: account.currency == home
                      ? null
                      : spoken(formatMoney(account.balance)),
                ),
              ),
              Text(
                detail,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: SpendWiseType.metaTight.copyWith(color: quiet),
              ),
            ],
          ),
        ),
      ],
    );
    if (note) {
      return CustomPaint(
        painter: NotePainter(
          MediaQuery.devicePixelRatioOf(context),
          currency: account.currency,
          empty: minor <= 0,
          fan: widget.behind ? widget.out : widget.up,
        ),
        child: face,
      );
    }
    final color = cardColor(_tint ?? accountTint(account), step: widget.step);
    return AnimatedContainer(
      duration: Motion.of(context, Motion.base),
      decoration: BoxDecoration(
        borderRadius: _corner,
        gradient: LinearGradient(
          begin: const Alignment(-.8, -1),
          end: const Alignment(.7, 1),
          colors: [
            Color.lerp(color, Colors.white, .13)!,
            color,
            color.darker(.2),
          ],
          stops: const [0, .42, 1],
        ),
        boxShadow: const [
          BoxShadow(
            color: Color(0x73000000),
            blurRadius: 9,
            offset: Offset(0, -1),
          ),
        ],
      ),
      foregroundDecoration: const _Rim(),
      child: face,
    );
  }
}

/// How plainly a card says anything on its way out of a closed wallet. It is
/// all there before the card is clear of the leather.
double _said(double up) => (up * 5).clamp(0.0, 1.0);

/// The figure on its way between the end of the strip and the foot of the
/// face.
class _Landing extends FlowDelegate {
  _Landing(
    this.out,
    this.up, {
    required this.strip,
    required this.small,
    required this.left,
  }) : super(repaint: Listenable.merge([out, up]));

  final ValueListenable<double> out;
  final ValueListenable<double> up;
  final double strip;

  /// Its scale in the strip.
  final double small;

  /// Where it starts under the name, or null at the end of the line.
  final double? left;

  @override
  BoxConstraints getConstraintsForChild(int i, BoxConstraints constraints) =>
      i == 0
      ? const BoxConstraints()
      : BoxConstraints(maxWidth: math.max(0, constraints.maxWidth - 32));

  @override
  void paintChildren(FlowPaintingContext context) {
    final Size(:width, :height) = context.size;
    final figure = context.getChildSize(0)!;
    final large = math.min(1.0, (width - 32) / figure.width);
    final from = left == null
        ? Offset(
            width - 16 - figure.width * small,
            (strip - figure.height * small) / 2,
          )
        : Offset(left!, strip * .74 - figure.height * small / 2);
    final to = Offset(
      _AccountFaceState._side,
      height - 14 - figure.height * large,
    );
    final t = Curves.easeInOut.transform(out.value.clamp(0.0, 1.0));
    final at = Offset.lerp(from, to, t)!;
    final scale = ui.lerpDouble(small, large, t)!;
    context.paintChild(
      0,
      transform: Matrix4.translationValues(at.dx, at.dy, 0)
        ..scaleByDouble(scale, scale, 1, 1),
      opacity: _said(up.value),
    );
    // What it is and which one, once the figure has landed under it.
    final told = ((out.value - .65) / .35).clamp(0.0, 1.0);
    if (told > 0) {
      context.paintChild(
        1,
        transform: Matrix4.translationValues(
          to.dx,
          to.dy - context.getChildSize(1)!.height - 2,
          0,
        ),
        opacity: told,
      );
    }
  }

  @override
  bool shouldRepaint(_Landing old) =>
      old.out != out ||
      old.up != up ||
      old.strip != strip ||
      old.small != small ||
      old.left != left;
}

/// The bank's own mark, pressed large into the card under its strip.
class _Ghost extends StatelessWidget {
  const _Ghost({required this.account, required this.app, required this.size});

  final AccountViewData account;
  final SourceViewData? app;
  final Size size;

  @override
  Widget build(BuildContext context) {
    final across = size.height * .78;
    final name = account.name.trim();
    return Positioned.fill(
      child: ExcludeSemantics(
        child: ClipRRect(
          borderRadius: _AccountFaceState._corner,
          child: Stack(
            children: [
              Positioned(
                right: -across * .2,
                bottom: -across * .16,
                width: across,
                height: across,
                child: switch (app) {
                  final app? => ClipOval(
                    child: Image.memory(
                      app.iconPng!,
                      fit: BoxFit.cover,
                      gaplessPlayback: true,
                      opacity: const AlwaysStoppedAnimation(.13),
                      errorBuilder: (_, _, _) => const SizedBox.shrink(),
                    ),
                  ),
                  null => Center(
                    child: Text(
                      name.isEmpty ? '' : name.characters.first.toUpperCase(),
                      textScaler: TextScaler.noScaling,
                      style: SpendWiseType.title.copyWith(
                        fontSize: across * 1.05,
                        height: 1,
                        color: Colors.white.withValues(alpha: .07),
                      ),
                    ),
                  ),
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A band of light across the face. It moves as the face does, which is what
/// makes it a surface.
class _Sheen extends CustomPainter with GroundAware {
  _Sheen(Listenable? light, this.glint, {required this.paper})
    : super(repaint: light);

  final double Function()? glint;
  final bool paper;

  @override
  void paint(Canvas canvas, Size size) {
    final at = size.width * (1.5 * (glint?.call() ?? .55) - .25);
    final strength = paper ? .2 : .11;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Offset.zero & size,
        Radius.circular(paper ? 5 : 16),
      ),
      Paint()
        ..shader = ui.Gradient.linear(
          Offset(at - 80, 0),
          Offset(at + 80, 56),
          [
            const Color(0x00FFFFFF),
            Colors.white.withValues(alpha: strength),
            const Color(0x00FFFFFF),
          ],
          const [0, .5, 1],
        ),
    );
  }

  @override
  bool shouldRepaint(_Sheen old) => groundMoved(old) || old.paper != paper;
}

/// The light along a card's edge: bright above, gone below.
class _Rim extends Decoration {
  const _Rim();

  @override
  BoxPainter createBoxPainter([VoidCallback? onChanged]) => _RimPainter();
}

class _RimPainter extends BoxPainter {
  @override
  void paint(Canvas canvas, Offset offset, ImageConfiguration configuration) {
    final box = (offset & configuration.size!).deflate(.6);
    canvas.drawRRect(
      RRect.fromRectAndRadius(box, const Radius.circular(15.4)),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2
        ..shader = ui.Gradient.linear(
          box.topCenter,
          box.topCenter + const Offset(0, 60),
          const [Color(0x57FFFFFF), Color(0x1AFFFFFF)],
        ),
    );
  }
}
