// "Kira's boat", the home-screen widget: what it may be told, when, and how
// its layers are drawn. Made-up figures only.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:duitful/data/debt_water.dart';
import 'package:duitful/data/state.dart';
import 'package:duitful/data/vault.dart';
import 'package:duitful/debts/water_scene.dart';
import 'package:duitful/kira/kira_look.dart';
import 'package:duitful/main.dart';
import 'package:duitful/shell/quick_actions.dart';
import 'package:duitful/split/split_links.dart';
import 'package:duitful/widget/boat_kit.dart';
import 'package:duitful/widget/boat_widget.dart';
import 'package:duitful/widget/home_widget.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'debt_water_test.dart' show now, see, vault;

class FakeBoatKit implements BoatKit {
  FakeBoatKit({this.at = BoatHome.empty, this.wantsLayers = false});
  BoatHome at;
  @override
  final bool wantsLayers;
  final sent = <Map<String, Object>>[];
  Map<String, Uint8List> layers = {};
  int cleared = 0;

  @override
  Future<BoatHome> home() async => at;

  @override
  Future<void> show(Map<String, Object> picture, Map<String, Uint8List> l) async {
    sent.add(picture);
    layers = l;
    at = BoatHome.shown;
  }

  @override
  Future<void> clear() async {
    cleared++;
    if (at == BoatHome.shown) at = BoatHome.empty;
  }
}

/// One vault for each state of the water.
Map<WaterState, DuitfulState> everyState() => {
  WaterState.shallow: vault(),
  WaterState.swim: vault(bills: 3300),
  WaterState.tread: vault(bills: 3700),
  WaterState.killing: vault(extra: 400),
  WaterState.deep: vault(apr: 24, min: 150),
  WaterState.stale: vault(paidOn: '2026-11-04'),
  WaterState.setup: vault(min: 0),
  WaterState.beach: vault(balance: 0, paidOn: '2026-12-01'),
  WaterState.dry: vault(debts: []),
};

void main() {
  tearDown(() {
    boatKit = const ChannelBoatKit();
    widgetKit = const ChannelWidgetKit();
  });

  test('every state: a title, and never an amount, a line or a name', () {
    for (final MapEntry(key: state, value: s) in everyState().entries) {
      final v = see(s);
      expect(v.state, state);
      final p = boatPicture(s, v, now);
      expect(p['title'], v.title);
      expect(p['title'], isNotEmpty);
      final text = jsonEncode(p);
      expect(text, isNot(contains('RM')), reason: '$state');
      expect(text, isNot(contains(v.line)), reason: '$state');
      expect(text, isNot(contains('Card')), reason: '$state');
      // Coarse on purpose: two decimals, and nothing over 100.
      for (final x in p.values.whereType<num>()) {
        expect(x.abs(), lessThanOrEqualTo(100));
        expect((x * 100).roundToDouble(), closeTo(x * 100, 1e-6));
      }
    }
  });

  group('old numbers turn to mist by themselves', () {
    test('the same day the app would, after the last payment', () {
      final s = vault(paidOn: '2026-12-01');
      final on = boatRestOn(s, see(s), now);
      expect(on, '2027-01-06');
      final day = DateTime.parse(on);
      expect(debtWaterView(s, day).mist, isTrue);
      expect(
        debtWaterView(s, DateTime(day.year, day.month, day.day - 1)).mist,
        isFalse,
      );
    });

    test('no payment ever logged: counted from today', () {
      final s = vault();
      expect(boatRestOn(s, see(s), now), '2027-01-15');
    });

    test('nothing owed, or misty already: never', () {
      for (final state in [
        WaterState.beach,
        WaterState.dry,
        WaterState.stale,
        WaterState.setup,
      ]) {
        final s = everyState()[state]!;
        expect(boatRestOn(s, see(s), now), '', reason: '$state');
      }
    });
  });

  group('the phone is told', () {
    test('nothing at all without a boat on the home screen', () async {
      final kit = FakeBoatKit(at: BoatHome.none);
      boatKit = kit;
      final sync = BoatSync();
      expect(await sync.sync(vault(), now, on: true), isTrue);
      expect(await sync.sync(vault(), now, on: true), isFalse);
      expect(kit.sent, isEmpty);
      expect(kit.cleared, 1);
    });

    test('once, then only when the picture changes', () async {
      final kit = FakeBoatKit();
      boatKit = kit;
      final sync = BoatSync();
      expect(await sync.sync(vault(), now, on: true), isTrue);
      expect(await sync.sync(vault(), now, on: true), isFalse);
      expect(await sync.sync(vault(bills: 3700), now, on: true), isTrue);
      expect(kit.sent, hasLength(2));
      expect(kit.layers, isEmpty); // the iPhone draws its own
    });

    test('again when the widget was taken off and put back', () async {
      final kit = FakeBoatKit();
      boatKit = kit;
      final sync = BoatSync();
      await sync.sync(vault(), now, on: true);
      kit.at = BoatHome.empty;
      expect(await sync.sync(vault(), now, on: true), isTrue);
      expect(kit.sent, hasLength(2));
    });

    test('to forget it when Kira in the water is turned off', () async {
      final kit = FakeBoatKit();
      boatKit = kit;
      final sync = BoatSync();
      await sync.sync(vault(), now, on: true);
      expect(await sync.sync(vault(), now, on: false), isTrue);
      expect(kit.cleared, 1);
      expect(await sync.sync(vault(), now, on: true), isTrue);
    });

    test('only the newest of several quick changes', () async {
      final kit = FakeBoatKit();
      boatKit = kit;
      final sync = BoatSync();
      await Future.wait([
        sync.sync(vault(), now, on: true),
        sync.sync(vault(bills: 3300), now, on: true),
        sync.sync(vault(bills: 3700), now, on: true),
      ]);
      expect(kit.sent, hasLength(1));
      expect(kit.sent.single['title'], see(vault(bills: 3700)).title);
    });
  });

  testWidgets('Android gets three layers in every shape', (tester) async {
    await tester.runAsync(() async {
      final kit = FakeBoatKit(wantsLayers: true);
      boatKit = kit;
      await BoatSync().sync(vault(), now, on: true);
      expect(kit.layers.keys.toSet(), {
        for (final shape in kBoatShapes.keys)
          for (final layer in WaterLayer.values) '${shape}_${layer.name}',
      });
      for (final MapEntry(key: name, value: png) in kit.layers.entries) {
        final image = await _decode(png);
        final (w, h) = kBoatShapes[name[0]]!;
        expect((image.width, image.height), (w, h), reason: name);
        final px = (await image.toByteData())!;
        int alpha(int x, int y) => px.getUint8((y * w + x) * 4 + 3);
        // The scenery fills its frame; the layers over it are see-through.
        expect(alpha(2, 2), name.endsWith('back') ? 255 : 0, reason: name);
        var drawn = 0;
        for (var i = 3; i < px.lengthInBytes; i += 4) {
          if (px.getUint8(i) > 0) drawn++;
        }
        expect(drawn, greaterThan(w * h ~/ 50), reason: name);
      }
    });
  });

  testWidgets('a night sky darkens the sand under the words', (tester) async {
    await tester.runAsync(() async {
      final kit = FakeBoatKit(wantsLayers: true);
      boatKit = kit;
      final sync = BoatSync();
      await sync.sync(vault(), now, on: true);
      await sync.sync(
        vault(),
        now,
        on: true,
        look: const KiraLook(wear: {'fx': 'fx-fireworks'}),
      );
      expect(kit.sent.map((p) => p['night']), [null, 'yes']);
    });
  });

  testWidgets('a tap on the boat opens Debts', (tester) async {
    expect(quickActionFromUrl('duitful://action/boat'), QuickAction.boat);
    tester.view.devicePixelRatio = 3;
    tester.view.physicalSize = const Size(390 * 3, 844 * 3);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      DuitfulApp(vault: VaultController.unlocked(vault()), now: now),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('debt-water')), findsNothing);
    SplitLinks.instance.add(Uri.parse('duitful://action/boat'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('debt-water')), findsOneWidget);
  });

  testWidgets('the open app sends the picture, and locking keeps it', (
    tester,
  ) async {
    final kit = FakeBoatKit();
    boatKit = kit;
    await tester.pumpWidget(
      DuitfulApp(vault: VaultController.unlocked(vault()), now: now),
    );
    await tester.pumpAndSettle();
    expect(kit.sent, hasLength(1));
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
    expect(kit.cleared, 0);
  });

  test("iPhone: the vault's key can't land where the widget reads", () {
    List<String> groups(String path) => RegExp(r'<string>(.*?)</string>')
        .allMatches(
          File(path)
              .readAsStringSync()
              .split('<key>keychain-access-groups</key>')
              .last
              .split('</array>')
              .first,
        )
        .map((m) => m[1]!)
        .toList();
    const own = r'$(AppIdentifierPrefix)com.aydiljoe.duitful';
    // New Keychain items go to the first group in the app's list.
    expect(groups('ios/Runner/Runner.entitlements'), [own, '$own.kira-boat']);
    expect(groups('ios/DuitfulWidget/DuitfulWidget.entitlements'), [
      '$own.kira-boat',
    ]);
  });
}

Future<ui.Image> _decode(Uint8List png) async {
  final codec = await ui.instantiateImageCodec(png);
  return (await codec.getNextFrame()).image;
}
