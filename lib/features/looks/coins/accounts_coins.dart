import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../app/motion.dart';
import '../../../app/theme.dart';
import '../../../widgets/shape_kit.dart';
import '../../accounts/account_mark.dart';
import '../../accounts/account_plates.dart';
import '../../accounts/account_screen.dart';
import '../../accounts/account_sheets.dart';
import '../../accounts/accounts_shared.dart';
import '../../shell/spendwise_view_model.dart';
import 'coin_kit.dart';

/// Every account is a stack of the same coins, as tall as its balance, with
/// its bank's icon struck into the top one. Savings stand apart in their own
/// colour.
class AccountsCoins extends StatefulWidget {
  const AccountsCoins({super.key, required this.viewModel});

  final SpendWiseViewModel viewModel;

  @override
  State<AccountsCoins> createState() => AccountsCoinsState();
}

/// One account's coins. Heights are in coins.
class CoinStack {
  /// How far each has come, 0 in the air and 1 landed, and for how long it
  /// has lain there.
  final _at = <double>[];
  final _rested = <double>[];

  int _count = 0;

  /// The last coin is only as thick as what is left over.
  double _last = 1;
  double _hole = 0, _holeGoal = 0;

  /// Seconds before the first coin may fall.
  double _wait = 0;

  bool pressed = false;
  double _lift = 0, _liftSpeed = 0;

  /// The coins the largest balance is counted in.
  static const most = 12;

  /// What the picture claims, for the tests.
  double get height =>
      _holeGoal > 0 ? -_holeGoal : (_count == 0 ? 0 : _count - 1 + _last);

  void _set(double coins) {
    _holeGoal = math.max(0, -coins);
    final whole = math.max(0.0, coins).floor();
    final over = math.max(0.0, coins) - whole;
    // Too little to see on top of others is left off; alone, it is the least
    // a coin can be.
    if (over > .3 || (whole == 0 && over > 0)) {
      _count = whole + 1;
      _last = math.max(.3, over);
    } else {
      _count = whole;
      _last = 1;
    }
    while (_at.length < _count) {
      _at.add(0);
      _rested.add(9);
    }
  }

  void _settle() {
    _at.length = _rested.length = _count;
    _at.fillRange(0, _count, 1);
    _rested.fillRange(0, _count, 9);
    _hole = _holeGoal;
    _lift = pressed ? 1 : 0;
    _liftSpeed = 0;
    _wait = 0;
  }

  bool _step(double dt) {
    if (_wait > 0) {
      _wait -= dt;
      return true;
    }
    var moving = false;
    const start = .22, fall = .27;
    for (var i = 0; i < _at.length; i++) {
      if (_rested[i] < .5) {
        _rested[i] += dt;
        moving = true;
      }
      final aim = i < _count ? 1.0 : 0.0;
      if (_at[i] == aim) continue;
      moving = true;
      if (aim == 1 && i > 0 && _at[i - 1] < start) continue;
      if (aim == 0 && i + 1 < _at.length && _at[i + 1] > 1 - start) continue;
      _at[i] = (_at[i] + (aim == 1 ? dt : -dt) / fall).clamp(0.0, 1.0);
      if (_at[i] == 1) _rested[i] = 0;
    }
    while (_at.length > _count && _at.last == 0) {
      _at.removeLast();
      _rested.removeLast();
    }
    if (_hole != _holeGoal) {
      moving = true;
      _hole += (_holeGoal - _hole) * (1 - math.exp(-dt * 7));
      if ((_hole - _holeGoal).abs() < .005) _hole = _holeGoal;
    }
    final goal = pressed ? 1.0 : 0.0;
    if (_lift != goal || _liftSpeed != 0) {
      moving = true;
      _liftSpeed += (620 * (goal - _lift) - 32 * _liftSpeed) * dt;
      _lift += _liftSpeed * dt;
      // It cannot be put down through the coin beneath.
      if (_lift < 0) {
        _lift = 0;
        _liftSpeed *= -.35;
      }
      if ((_lift - goal).abs() < .003 && _liftSpeed.abs() < .08) {
        _lift = goal;
        _liftSpeed = 0;
      }
    }
    return moving;
  }

  /// Sets [coin] to the [i]th of the stack as it is now.
  void _place(int i, Coin coin, CoinStage stage, int seed) {
    final radius = stage.radius, thick = stage.thickness;
    final (x, z) = untidy(seed + i);
    final near = _at[i], top = i == _at.length - 1;
    coin
      ..lie()
      ..x = i == 0 ? 0 : x * radius * .03
      ..near = i == 0 ? 0 : z * radius * .03
      ..height = i * thick
      ..thick = i == _count - 1 ? _last : 1
      ..spin = x * 3
      ..dim = 1 - .22 * math.exp(-i * .9);
    if (near < 1) {
      coin
        ..lean(z * .18 * (1 - near), x * .18 * (1 - near))
        ..height += 34 * (1 - near * near)
        ..alpha = (near * 2).clamp(0.0, 1.0);
    } else if (_rested[i] < .5) {
      final t = _rested[i];
      final lean = .07 * math.exp(-t * 11) * (1 - 2 * t) * math.cos(t * 46);
      coin
        ..lean(lean * (x < 0 ? -1 : 1), lean * z)
        ..height += radius * lean.abs() * .8;
    }
    if (top && _lift != 0) {
      coin
        ..lean(0, .10 * _lift)
        ..height += radius * .2 * _lift;
    }
  }
}

class AccountsCoinsState extends State<AccountsCoins>
    with SingleTickerProviderStateMixin {
  late final _clock = CoinClock(this, _step);

  @visibleForTesting
  final stacks = <String, CoinStack>{};
  bool _started = false;

  SpendWiseViewModel get viewModel => widget.viewModel;

  @override
  void initState() {
    super.initState();
    CoinShaders.load();
    CoinShaders.ready.addListener(_begin);
    CoinShaders.failed.addListener(_begin);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _begin();
  }

  bool get _plain => Motion.reduced(context) || CoinShaders.failed.value;

  /// Drops the coins, once there is something to see it with.
  void _begin() {
    if (_started || !mounted) return;
    if (!_plain && CoinShaders.ready.value == null) return;
    _started = true;
    _go();
  }

  void _go() {
    if (!_started) return;
    if (!_plain) return _clock.wake();
    for (final stack in stacks.values) {
      stack._settle();
    }
    _clock.redraw();
  }

  bool _step(double dt) {
    var moving = false;
    for (final stack in stacks.values) {
      if (stack._step(dt)) moving = true;
    }
    return moving;
  }

  @override
  void dispose() {
    CoinShaders.ready.removeListener(_begin);
    CoinShaders.failed.removeListener(_begin);
    _clock.dispose();
    super.dispose();
  }

  void _count(List<AccountViewData> accounts) {
    final most = accounts.fold<int>(
      1,
      (most, account) => math.max(most, account.balance.minorUnits.abs()),
    );
    stacks.removeWhere((id, _) => accounts.every((item) => item.id != id));
    var changed = false;
    for (final (i, account) in accounts.indexed) {
      final fresh = !stacks.containsKey(account.id);
      final stack = stacks.putIfAbsent(account.id, CoinStack.new);
      final before = (stack._count, stack._last, stack._holeGoal);
      stack._set(account.balance.minorUnits / most * CoinStack.most);
      if (fresh && !_started) stack._wait = i * .05;
      changed |=
          fresh || before != (stack._count, stack._last, stack._holeGoal);
    }
    // Not from inside a build: the pictures under this one are listening.
    if (changed && _started) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _go();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final figures = AccountsFigures(viewModel);
    if (!figures.isEmpty) {
      _count(figures.accounts);
      if (_plain) {
        for (final stack in stacks.values) {
          stack._settle();
        }
      }
    }
    return SafeArea(
      bottom: false,
      child: ListView(
        padding: EdgeInsets.only(bottom: SpendWiseTheme.footer(context)),
        children: [
          if (figures.isEmpty)
            NoAccounts(viewModel: viewModel)
          else
            ..._groups(context, figures),
          if (figures.removed case final account?)
            RemovedAccount(viewModel: viewModel, account: account),
        ],
      ),
    );
  }

  List<Widget> _groups(BuildContext context, AccountsFigures figures) {
    final AccountsFigures(:everyday, :savings, :held) = figures;
    const side = EdgeInsets.symmetric(horizontal: SpendWiseTheme.gutter);
    final width = MediaQuery.sizeOf(context).width - side.horizontal;
    // Large type needs the width, so a stack then has a line to itself.
    final beside =
        figures.accounts.length == 1 ||
        MediaQuery.textScalerOf(context).scale(10) > 13.5;
    final most = math.max(everyday.length, savings.length);
    final columns = beside
        ? 1
        : most == 3 || most > 4
        ? 3
        : 2;
    // One coin on the whole page, or the stacks could not be compared.
    final radius = math.min(beside ? 52.0 : width / columns * .41, 54.0);
    final stage = CoinStage(
      radius: radius,
      thickness: radius * .21,
      elevation: .80,
      pixel: 1 / MediaQuery.devicePixelRatioOf(context),
    );
    Widget group(List<AccountViewData> accounts) => Column(
      children: [
        for (var i = 0; i < accounts.length; i += columns)
          Padding(
            padding: EdgeInsets.only(top: i == 0 ? 0 : 20),
            child: _row(
              accounts.skip(i).take(columns).toList(),
              columns,
              stage,
              beside: beside,
            ),
          ),
      ],
    );
    return [
      AccountsHeader(viewModel: viewModel),
      Padding(
        padding: side.copyWith(top: 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Eyebrow(everyday.isEmpty ? 'Savings' : 'Available to spend'),
            const SizedBox(height: 4),
            BalanceFigure(everyday.isEmpty ? figures.saved : figures.available),
            if (held > 0) ...[
              const SizedBox(height: 4),
              Text(
                'Without ${formatMinor(held)} held for someone else',
                style: SpendWiseType.meta,
              ),
            ],
          ],
        ),
      ),
      if (everyday.isNotEmpty)
        Padding(padding: side.copyWith(top: 22), child: group(everyday)),
      if (savings.isNotEmpty) ...[
        if (everyday.isNotEmpty)
          Padding(
            padding: side.copyWith(top: 34),
            child: Eyebrow(
              'Savings',
              trailing: Text(
                formatBalance(figures.saved),
                style: SpendWiseType.eyebrow,
              ),
            ),
          ),
        Padding(padding: side.copyWith(top: 14), child: group(savings)),
      ],
      Padding(
        padding: side.copyWith(top: 12),
        child: AccountsNotes(viewModel: viewModel),
      ),
    ];
  }

  Widget _row(
    List<AccountViewData> accounts,
    int columns,
    CoinStage stage, {
    required bool beside,
  }) {
    // Stacks in a row stand on one line and the tallest sets the room.
    final tallest = accounts.fold<double>(
      0,
      (most, account) => math.max(most, stacks[account.id]!.height),
    );
    final height =
        tallest * stage.rise + stage.radius * (2.18 * stage.sin + .2) + 6;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var i = 0; i < columns; i++)
          Expanded(
            child: i < accounts.length
                ? _cell(accounts[i], stage, height, beside: beside)
                : const SizedBox(),
          ),
      ],
    );
  }

  Widget _cell(
    AccountViewData account,
    CoinStage stage,
    double height, {
    required bool beside,
  }) {
    final stack = stacks[account.id]!;
    final minor = account.balance.minorUnits;
    final alike = viewModel.accounts
        .where((item) => item.name == account.name)
        .length;
    void press(bool down) {
      stack.pressed = down;
      _go();
    }

    final words = Column(
      crossAxisAlignment: beside
          ? CrossAxisAlignment.start
          : CrossAxisAlignment.center,
      children: [
        Text(
          account.name,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          textAlign: beside ? TextAlign.start : TextAlign.center,
          style: SpendWiseType.eyebrow,
        ),
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            formatBalance(minor),
            style: SpendWiseType.amount.copyWith(
              fontSize: beside ? 22 : 17,
              color: minor < 0 ? SpendWiseColors.spend : SpendWiseColors.fg,
            ),
          ),
        ),
        if (alike > 1)
          Text(
            accountDetail(account),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: SpendWiseType.meta,
          ),
      ],
    );
    final picture = SizedBox(
      width: beside ? stage.radius * 2.3 : double.infinity,
      height: height,
      child: _StackPicture(
        stack: stack,
        stage: stage,
        clock: _clock,
        seed: account.name.codeUnits.fold(0, (sum, unit) => sum + unit),
        tone: accountTone(account),
        face: _face(account, stage.radius * 2 * _field),
      ),
    );
    return Builder(
      key: ValueKey(account.id),
      builder: (cell) => MergeSemantics(
        child: Semantics(
          button: true,
          child: InkWell(
            onTap: () => openAccount(cell, viewModel, account),
            onHighlightChanged: press,
            highlightColor: Colors.transparent,
            borderRadius: SpendWiseRadius.control,
            child: beside
                ? Row(
                    children: [
                      picture,
                      const SizedBox(width: 18),
                      Expanded(child: words),
                    ],
                  )
                : Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: Column(
                      children: [picture, const SizedBox(height: 8), words],
                    ),
                  ),
          ),
        ),
      ),
    );
  }

  /// The field of a coin inside its beads, against the whole.
  static const _field = .66;

  /// What is struck into the top coin: the bank's own icon, or the account's
  /// first letter in the coin's own metal.
  Widget _face(AccountViewData account, double size) {
    if (accountApp(viewModel, account) case final app?) {
      return DecoratedBox(
        position: DecorationPosition.foreground,
        // The same lamp falls on the icon as on the coin.
        decoration: const BoxDecoration(
          shape: BoxShape.circle,
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0x38FFFFFF), Color(0x00FFFFFF), Color(0x2E000000)],
            stops: [0, .45, 1],
          ),
        ),
        child: ClipOval(child: AppIcon(app, size: size)),
      );
    }
    final name = account.name.trim();
    final empty = account.balance.minorUnits <= 0;
    return ExcludeSemantics(
      child: SizedBox.square(
        dimension: size,
        child: Center(
          child: Text(
            name.isEmpty ? '' : name.characters.first.toUpperCase(),
            textScaler: TextScaler.noScaling,
            style: SpendWiseType.figure.copyWith(
              fontSize: size * .60,
              height: 1,
              letterSpacing: 0,
              color: empty
                  ? SpendWiseColors.dim
                  : Color.lerp(accountTone(account), Colors.black, .68),
            ),
          ),
        ),
      ),
    );
  }
}

/// A stack, and the face lying on its top coin.
class _StackPicture extends StatelessWidget {
  const _StackPicture({
    required this.stack,
    required this.stage,
    required this.clock,
    required this.seed,
    required this.tone,
    required this.face,
  });

  final CoinStack stack;
  final CoinStage stage;
  final CoinClock clock;
  final int seed;
  final Color tone;
  final Widget face;

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: CustomPaint(
      painter: _StackPainter(stack, stage, clock, seed, tone),
      child: AnimatedBuilder(
        animation: clock,
        child: Center(
          child: OverflowBox(
            maxWidth: double.infinity,
            maxHeight: double.infinity,
            child: face,
          ),
        ),
        builder: (context, child) => LayoutBuilder(
          builder: (context, space) {
            final (matrix, alpha) = _lay(space.biggest);
            return Opacity(
              opacity: alpha,
              child: Transform(
                alignment: Alignment.center,
                transform: matrix,
                child: child,
              ),
            );
          },
        ),
      ),
    ),
  );

  static final _coin = Coin();

  /// Lays the face on the top coin, or on the floor of an empty place.
  (Matrix4, double) _lay(Size size) {
    final foot = _StackPainter.foot(size, stage);
    var at = foot, alpha = 1.0;
    var right = const Offset(1, 0), near = Offset(0, stage.sin);
    if (stack._at.isEmpty) {
      // A deep hole would hide it, so it stops where it can still be read.
      final deep = math.min(stack._hole * stage.thickness, stage.radius * .3);
      at += Offset(0, deep * stage.cos);
      if (stack._holeGoal == 0) alpha = .55;
    } else {
      stack._place(stack._at.length - 1, _coin, stage, seed);
      final c = _coin;
      final up = c.height + stage.thickness * c.thick;
      at += Offset(c.x, c.near * stage.sin - up * stage.cos);
      alpha = c.alpha;
      // The coin's own right and near, carried by its lean.
      right = Offset(c.ay, c.ax * stage.cos);
      near = Offset(0, c.az * stage.cos + c.ay * stage.sin);
    }
    final shift = at - size.center(Offset.zero);
    return (
      Matrix4(
        right.dx,
        right.dy,
        0,
        0, //
        near.dx,
        near.dy,
        0,
        0, //
        0,
        0,
        1,
        0, //
        shift.dx,
        shift.dy,
        0,
        1,
      ),
      alpha,
    );
  }
}

class _StackPainter extends CustomPainter with GroundAware {
  _StackPainter(this.stack, this.stage, CoinClock clock, this.seed, this.tone)
    : super(repaint: Listenable.merge([clock, CoinShaders.ready]));

  final CoinStack stack;
  final CoinStage stage;
  final int seed;
  final Color tone;

  static final _coin = Coin();

  static Offset foot(Size size, CoinStage stage) =>
      Offset(size.width / 2, size.height - stage.radius * stage.sin * 1.09 - 4);

  @override
  void paint(Canvas canvas, Size size) {
    final at = foot(size, stage);
    final coins = stack._at.length;
    var stood = 0.0;
    for (var i = 0; i < coins; i++) {
      stood += stack._at[i] * (i == stack._count - 1 ? stack._last : 1);
    }
    paintPlace(
      canvas,
      stage,
      at,
      height: stood * stage.thickness,
      hole: stack._hole * stage.thickness,
      presence: math.min(1, stood * 3),
    );
    for (var i = 0; i < coins; i++) {
      final above = i + 1 < coins;
      if (above) stack._place(i + 1, _coin, stage, seed);
      final x = _coin.x, near = _coin.near, height = _coin.height;
      final solid = _coin.alpha;
      stack._place(i, _coin, stage, seed);
      if (above) {
        final gap = height - _coin.height - stage.thickness;
        _coin
          ..aboveX = x - _coin.x
          ..aboveNear = near - _coin.near
          ..aboveGap = math.max(0, gap)
          ..aboveSolid = solid
          ..covered = gap < .5 && solid == 1;
      }
      _coin.top = _coin.under = _coin.side = tone;
      paintCoin(canvas, stage, at, _coin);
    }
  }

  @override
  bool shouldRepaint(_StackPainter old) =>
      groundMoved(old) ||
      old.stack != stack ||
      old.tone != tone ||
      old.stage.radius != stage.radius ||
      old.stage.pixel != stage.pixel;
}
