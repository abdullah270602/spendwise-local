// Deck with the cases the shared shots do not reach: bank icons, one account
// to twelve, short months, and money that ran out.
//
//   flutter test --no-pub tool/look_deck.dart --plain-name "deck accounts"
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:spendwise/app/ground.dart';
import 'package:spendwise/app/theme.dart';
import 'package:spendwise/features/dashboard/home_savings.dart';
import 'package:spendwise/features/dashboard/month_trail.dart';
import 'package:spendwise/features/looks/deck/accounts_deck.dart';
import 'package:spendwise/features/looks/deck/home_deck.dart';
import 'package:spendwise/features/looks/month_view.dart';
import 'package:spendwise/features/shell/spendwise_view_model.dart';

import '../test/light_mode_fixture.dart';

/// Accounts with a stand-in app installed for each bank named in [icons].
class _Banks extends LightModeFixture {
  _Banks(this.accounts, this.sources);

  @override
  final List<AccountViewData> accounts;
  @override
  final List<SourceViewData> sources;
}

/// Invented squares with a letter on, never anybody's artwork.
const _icons = [
  ('Meezan', Color(0xFF6B2C91), Color(0xFFFFFFFF)),
  ('SadaPay', Color(0xFFFF7B5F), Color(0xFFFFFFFF)),
  ('NayaPay', Color(0xFFF58220), Color(0xFF1C2A5B)),
  ('UBL', Color(0xFFFFFFFF), Color(0xFF0072BC)),
  ('JazzCash', Color(0xFF111111), Color(0xFFE5202B)),
  ('Easypaisa', Color(0xFF00A651), Color(0xFFFFFFFF)),
];

Future<List<SourceViewData>> _apps() async => [
  for (final (name, ground, ink) in _icons)
    SourceViewData(
      packageName: 'com.example.${name.toLowerCase()}',
      label: name,
      enabled: true,
      iconPng: await _square(name[0], ground, ink),
    ),
];

Future<Uint8List> _square(String letter, Color ground, Color ink) async {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder)..drawColor(ground, BlendMode.src);
  final text = TextPainter(
    text: TextSpan(
      text: letter,
      style: TextStyle(fontFamily: 'GlazeSansWide', fontSize: 88, color: ink),
    ),
    textDirection: TextDirection.ltr,
  )..layout();
  text.paint(canvas, Offset(72 - text.width / 2, 72 - text.height / 2));
  final image = await recorder.endRecording().toImage(144, 144);
  final png = await image.toByteData(format: ui.ImageByteFormat.png);
  return png!.buffer.asUint8List();
}

AccountViewData _account(
  String name,
  int rupees, {
  String type = 'Bank',
  bool saved = false,
}) => AccountViewData(
  id: name,
  name: name,
  type: type,
  isIncluded: !saved,
  suffix: type == 'Cash' ? '' : '${1000 + name.hashCode % 9000}',
  balance: MoneyViewData(rupees * 100),
);

final _six = [
  _account('Meezan Current', 84200),
  _account('SadaPay', 31750, type: 'Wallet'),
  _account('NayaPay', 12400, type: 'Wallet'),
  _account('JazzCash', 4880, type: 'Wallet'),
  _account('UBL Savings', 236000, type: 'Savings', saved: true),
  _account('Hajj Fund', 80500, type: 'Savings', saved: true),
];

final _decks = {
  'one': [_account('Meezan Current', 84200)],
  'two': [_account('SadaPay', 31750), _account('Cash', 9000, type: 'Cash')],
  'six': _six,
  'twelve': [
    ..._six,
    _account('Easypaisa', 2150, type: 'Wallet'),
    _account('UBL Current', 64000),
    _account('Cash', 3500, type: 'Cash'),
    _account('Credit card', -21000, type: 'Credit card'),
    _account('Old wallet nobody has opened in years', 0, type: 'Wallet'),
    _account('Rainy day', 50000, type: 'Savings', saved: true),
  ],
  'savings': [
    _account('Emergency Fund', 236000, type: 'Savings', saved: true),
    _account('Hajj Fund', 80500, type: 'Savings', saved: true),
  ],
};

DayClose _day(int day, int kept, {int saved = 0, int received = 0}) => DayClose(
  day: DateTime(2026, 9, day),
  kept: kept * 100,
  saved: saved * 100,
  received: received * 100,
  spent: 150000,
);

final _months = <String, (List<DayClose>, HomeSavingsStyle)>{
  'first': ([_day(1, 152000, received: 152600)], HomeSavingsStyle.off),
  'week': (
    [
      for (final (i, kept) in [152, 137, 137, 133, 128, 126, 121].indexed)
        _day(i + 1, kept * 1000, received: i == 0 ? 152600 : 0),
    ],
    HomeSavingsStyle.off,
  ),
  'short': (
    [
      for (final (i, kept) in const [
        90, 74, 60, 52, 31, 24, 11, 3, -4, -12, -19, -30, -34, -34, -41, //
      ].indexed)
        _day(i + 1, kept * 1000, received: i == 0 ? 90000 : 0),
    ],
    HomeSavingsStyle.off,
  ),
  'nothing': (
    [for (var i = 0; i < 12; i++) _day(i + 1, -1500 * (i + 1))],
    HomeSavingsStyle.off,
  ),
  'saved': (
    [
      for (var i = 0; i < 31; i++)
        _day(
          i + 1,
          i < 15 ? 60000 - i * 3400 : 150000 - i * 2100,
          saved: i < 3 ? 0 : (i < 18 ? 9000 : 34000),
          received: i == 0 || i == 15 ? 90000 : 0,
        ),
    ],
    HomeSavingsStyle.divided,
  ),
};

class _Home extends StatefulWidget {
  const _Home(this.trail, this.style, this.model);
  final List<DayClose> trail;
  final HomeSavingsStyle style;
  final SpendWiseViewModel model;
  @override
  State<_Home> createState() => _HomeState();
}

class _HomeState extends State<_Home> {
  int? _day;
  @override
  Widget build(BuildContext context) => HomeDeck(
    view: MonthView(
      viewModel: widget.model,
      figures: HomeFigures(
        received: widget.trail.fold(0, (sum, day) => sum + day.received),
        spent: widget.trail.fold(0, (sum, day) => sum + day.spent),
        kept: widget.trail.last.kept,
        saved: widget.trail.last.saved,
        held: 0,
        from: widget.trail.first.day,
        to: widget.trail.last.day,
      ),
      trail: widget.trail,
      days: 31,
      style: widget.style,
      height: 226,
      day: _day,
      onDay: (day) => setState(() => _day = day),
    ),
  );
}

void main() {
  setUpAll(() async {
    for (final (family, weights) in const [
      ('GlazeSans', [400, 500, 600, 700]),
      ('GlazeSansWide', [500, 600]),
    ]) {
      final loader = FontLoader(family);
      for (final weight in weights) {
        final bytes = File('assets/fonts/$family-$weight.ttf').readAsBytes();
        loader.addFont(bytes.then(ByteData.sublistView));
      }
      await loader.load();
    }
  });

  Future<void> stage(
    WidgetTester tester,
    Ground ground,
    Widget child, {
    double text = 1,
    Size size = const Size(393, 852),
  }) async {
    tester.view.physicalSize = size * 2;
    tester.view.devicePixelRatio = 2;
    tester.view.padding = const FakeViewPadding(top: 70, bottom: 40);
    tester.platformDispatcher.textScaleFactorTestValue = text;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    await tester.pumpWidget(
      RepaintBoundary(
        key: const ValueKey('shot'),
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: ground.isLight ? SpendWiseTheme.light : SpendWiseTheme.dark,
          home: Scaffold(body: child),
        ),
      ),
    );
  }

  Future<void> save(WidgetTester tester, String name) =>
      tester.runAsync(() async {
        final view = tester.renderObject<RenderRepaintBoundary>(
          find.byKey(const ValueKey('shot')),
        );
        final image = await view.toImage(pixelRatio: 2);
        final png = await image.toByteData(format: ui.ImageByteFormat.png);
        File('build/shots/$name.png')
          ..createSync(recursive: true)
          ..writeAsBytesSync(png!.buffer.asUint8List());
      });

  for (final ground in Ground.all) {
    final tone = ground.isLight ? 'light' : 'dark';

    for (final MapEntry(key: name, value: accounts) in _decks.entries) {
      for (final text in [1.0, 2.0]) {
        testWidgets('deck accounts $name $text $tone', (tester) async {
          final apps = await tester.runAsync(_apps);
          final model = _Banks(accounts, apps!);
          await stage(
            tester,
            ground,
            AccountsDeck(viewModel: model),
            text: text,
            size: text == 1 ? const Size(393, 852) : const Size(360, 740),
          );
          final shot = 'deck accounts $name${text == 1 ? '' : ' large'}-$tone';
          if (name == 'six' && text == 1) {
            for (var i = 1; i <= 4; i++) {
              await tester.pump(const Duration(milliseconds: 80));
              await save(tester, '$shot-t${i * 80}');
            }
          }
          for (var i = 0; i < 6; i++) {
            await tester.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 20)),
            );
            await tester.pumpAndSettle();
          }
          await save(tester, shot);
          if (text != 1) return;
          final card = tester.getCenter(
            find.text(
              accounts.length > 1 ? accounts[1].name : 'Meezan Current',
            ),
          );
          final finger = await tester.startGesture(card);
          await tester.pump(const Duration(milliseconds: 120));
          await finger.moveBy(const Offset(24, 0));
          await finger.moveBy(const Offset(90, 0));
          await tester.pumpAndSettle();
          await save(tester, '$shot-lifted');
          await finger.up();
          await tester.pumpAndSettle();
          if (name != 'six') return;
          await tester.tapAt(card);
          for (var i = 1; i <= 3; i++) {
            await tester.pump(const Duration(milliseconds: 50));
            await save(tester, '$shot-open$i');
          }
          await tester.pumpAndSettle();
        });
      }
    }

    for (final MapEntry(key: name, value: (trail, style)) in _months.entries) {
      testWidgets('deck home $name $tone', (tester) async {
        final model = LightModeFixture();
        await stage(
          tester,
          ground,
          SafeArea(child: _Home(trail, style, model)),
        );
        await tester.pumpAndSettle();
        await save(tester, 'deck home $name-$tone');
        final finger = await tester.startGesture(const Offset(300, 380));
        await finger.moveBy(const Offset(-30, 0));
        await finger.moveBy(const Offset(-80, 0));
        await tester.pumpAndSettle();
        await save(tester, 'deck home $name-$tone-held');
        await finger.up();
        await tester.pumpAndSettle();
      });
    }
  }
}
