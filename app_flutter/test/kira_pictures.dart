// Temporary: pictures of Kira's closet, on the throwaway check branch only.
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:duitful/data/kira_pet.dart';
import 'package:duitful/data/state.dart';
import 'package:duitful/data/vault.dart';
import 'package:duitful/debts/debt_water_card.dart';
import 'package:duitful/debts/water_scene.dart';
import 'package:duitful/kira/closet_page.dart';
import 'package:duitful/kira/kira.dart';
import 'package:duitful/kira/kira_look.dart';
import 'package:duitful/kira/kira_paint.dart';
import 'package:duitful/main.dart';
import 'package:duitful/story/story_facts.dart';
import 'package:duitful/story/story_page.dart';
import 'package:duitful/theme/theme.dart';
import 'package:duitful/theme/tokens.dart';
import 'package:duitful/weather/cities.dart';
import 'package:duitful/weather/city_sheet.dart';
import 'package:duitful/widget/boat_widget.dart';
import 'package:duitful/widget/notice_kira.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'debt_water_test.dart' show see, vault, now;

Future<void> snap(WidgetTester t, String name, {double ratio = 1.5}) async {
  final box = t.renderObject(find.byKey(const Key('shot'))) as RenderRepaintBoundary;
  await t.runAsync(() async {
    final i = await box.toImage(pixelRatio: ratio);
    final b = await i.toByteData(format: ui.ImageByteFormat.png);
    File('build/pics/$name.png')
      ..parent.createSync(recursive: true)
      ..writeAsBytesSync(b!.buffer.asUint8List());
  });
}

Future<void> show(WidgetTester t, Widget w, {double width = 360, double height = 800, Brightness b = Brightness.light, DuitfulColors? c, bool settle = true}) async {
  t.view.physicalSize = Size(width, height);
  t.view.devicePixelRatio = 1;
  await t.pumpWidget(RepaintBoundary(key: const Key('shot'), child: MaterialApp(key: UniqueKey(), debugShowCheckedModeBanner: false, theme: buildDuitfulTheme(b, colors: c), home: w)));
  await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 60)));
  await t.pumpAndSettle();
  await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 60)));
  await t.pump();
}

Json rich([Json over = const {}]) {
  final st = {...vault(paidOn: '2026-12-01').raw, 'dailyExpenses': [
    for (var i = 0; i < 50; i++) {'id': 'e$i', 'kind': 'expense', 'amount': 5, 'category': 'Food', 'date': dayIso(now.subtract(Duration(days: i)))},
    {'id': 'p', 'kind': 'debt', 'debtId': 'd1', 'amount': 500, 'date': '2026-12-01'},
  ], 'savings': [
    {'id': 'g', 'name': 'Trip', 'target': 500, 'current': 500},
    {'id': 'h', 'name': 'Raya', 'target': 900, 'current': 300},
  ], 'guideSeen': true, ...over};
  return st;
}

void main() {
  final looks = {for (final c in kiraCharacters()) c.id: c.look};
  testWidgets('cast in the app', (t) async {
    for (final (b, c, n) in [(Brightness.light, null, 'light'), (Brightness.dark, null, 'dark'), (Brightness.light, DuitfulColors.riso, 'riso')]) {
      await show(t, Material(child: SingleChildScrollView(child: Wrap(children: [
        for (final l in looks.values) for (final m in ['happy', 'proud', 'party', 'sleepy', 'worried', 'counting', 'listening'])
          Padding(padding: const EdgeInsets.fromLTRB(22, 14, 22, 6), child: Kira(mood: m, ai: true, look: l, width: 84)),
      ]))), width: 900, height: 860, b: b, c: c);
      await snap(t, 'cast__$n', ratio: 1);
    }
  });
  testWidgets('each thing', (t) async {
    await show(t, Material(child: Wrap(children: [
      for (final id in kKiraItemIds) if (!id.startsWith('hull') && !id.startsWith('fx') && !{'sail','bow','side','mate','shore'}.contains(kiraSlotOf(id)))
        Padding(padding: const EdgeInsets.fromLTRB(26, 18, 26, 0), child: Column(children: [Kira(look: KiraLook(wear: {kiraSlotOf(id)!: id}), width: 72), Text(id, style: const TextStyle(fontSize: 11))])),
    ])), width: 900, height: 560);
    await snap(t, 'things__app', ratio: 1.3);
    await show(t, Material(child: Wrap(children: [
      for (final l in looks.values) for (final w in [22.0, 30.0, 44.0, 58.0]) Padding(padding: const EdgeInsets.all(16), child: Kira(look: l, width: w)),
    ])), width: 460, height: 560);
    await snap(t, 'things__small', ratio: 2);
  });
  testWidgets('boats', (t) async {
    final s = {'shallow': vault(paidOn: '2026-12-01'), 'deep': vault(apr: 24, min: 150, bills: 3700), 'beach': vault(balance: 0, paidOn: '2026-12-01')};
    for (final e in s.entries) {
      await show(t, Material(child: Wrap(spacing: 8, runSpacing: 8, children: [
        for (final l in looks.values) SizedBox(width: 340, child: WaterScene(view: see(e.value), look: l)),
      ])), width: 1040, height: 440);
      await snap(t, 'boat__${e.key}', ratio: 1.3);
    }
    await show(t, Material(child: Wrap(spacing: 8, runSpacing: 8, children: [
      for (final w in [
        {'sail': 'rig', 'bow': 'pennant', 'side': 'wheel', 'mate': 'gull', 'shore': 'hut', 'head': 'crown', 'outfit': 'robe', 'hand': 'mug'},
        {'bow': 'lantern', 'side': 'buoyring', 'mate': 'tapir', 'shore': 'chest', 'neck': 'scarf', 'eyes': 'shades', 'back': 'cape', 'fx': 'fx-fireworks'},
        {'hand': 'handheld', 'mate': 'gull', 'head': 'headset'},
        {'hand': 'mic', 'back': 'ring'}, {'hand': 'ice', 'sail': 'sail', 'mate': 'tapir'}, {'wrist': 'glowband', 'hull': 'hull-leaf'},
      ]) SizedBox(width: 340, child: WaterScene(view: see(vault(paidOn: '2026-12-01')), look: KiraLook(wear: w))),
    ])), width: 1040, height: 440);
    await snap(t, 'boat__mixed', ratio: 1.3);
    await show(t, Material(child: Wrap(spacing: 8, runSpacing: 8, children: [
      for (final n in [false, true]) for (final k in KiraSky.values) SizedBox(width: 250, child: WaterScene(view: see(vault(paidOn: '2026-12-01')), look: KiraLook.plain, weather: KiraWeather(k, night: n))),
    ])), width: 780, height: 700);
    await snap(t, 'boat__weather', ratio: 1.5);
  });
  testWidgets('closet', (t) async {
    for (final (b, c, n) in [(Brightness.light, null, 'light'), (Brightness.dark, null, 'dark'), (Brightness.light, DuitfulColors.classicLight, 'classic')]) {
      for (final tab in ClosetTab.values) {
        final v = VaultController.unlocked(DuitfulState(rich({'kiraPet': {'name': 'Ciki', 'cast': 'captain', 'wear': looks['captain']!.wear}})));
        await show(t, KiraClosetPage(vault: v, now: () => now, onChanged: () {}, tab: tab), height: 1500, b: b, c: c);
        await snap(t, 'closet__${n}_${tab.name}', ratio: 1.4);
      }
    }
    final v = VaultController.unlocked(DuitfulState(rich()));
    await show(t, KiraClosetPage(vault: v, now: () => now, onChanged: () {}, tab: ClosetTab.dress), width: 320, height: 1300);
    await snap(t, 'closet__small', ratio: 1.4);
    await t.runAsync(loadCities);
    await show(t, Scaffold(body: CitySheet(sky: v.sky)), height: 800);
    await t.enterText(find.byKey(const Key('city-field')), 'kuala');
    await t.pumpAndSettle();
    await snap(t, 'closet__city', ratio: 1.4);
  });
  testWidgets('app', (t) async {
    for (final id in ['gamer', 'zoo']) {
      t.view.physicalSize = const Size(390, 1500);
      t.view.devicePixelRatio = 1;
      final v = VaultController.unlocked(DuitfulState.coerce(rich({'kiraPet': KiraPet(look: looks[id]!, got: {}).toJson()}), now: now), clock: () => now);
      await t.pumpWidget(RepaintBoundary(key: const Key('shot'), child: DuitfulApp(key: UniqueKey(), vault: v, now: now, themeMode: id == 'zoo' ? ThemeMode.dark : ThemeMode.light)));
      await t.pumpAndSettle();
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
      await t.pump();
      await snap(t, 'app__home_$id', ratio: 1.2);
    }
  });
  testWidgets('story', (t) async {
    for (final id in ['gamer', 'captain', 'zoo']) {
      t.view.physicalSize = const Size(390, 800);
      t.view.devicePixelRatio = 1;
      for (final (i, k) in [(0, StorySlideKind.pet), (1, StorySlideKind.kept)]) {
        await t.pumpWidget(RepaintBoundary(key: const Key('shot'), child: KiraScope(festive: false, today: now, look: looks[id]!, child: MaterialApp(key: UniqueKey(), theme: buildDuitfulTheme(Brightness.light), home: Builder(builder: (c) {
          WidgetsBinding.instance.addPostFrameCallback((_) => openStorySlides(c, [StorySlide(kind: k, kicker: 'Test', count: 40, suffix: '%', line: 'of my debt cleared', mood: 'proud')], shareText: ''));
          return const Scaffold();
        })))));
        await t.pump();
        await t.pump(const Duration(milliseconds: 400));
        await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 150)));
        await t.pump(const Duration(milliseconds: 2400));
        await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
        await t.pump(const Duration(milliseconds: 100));
        await snap(t, 'story__${id}_$i', ratio: 1.1);
        await t.pumpWidget(const SizedBox());
      }
    }
  });
  testWidgets('outside', (t) async {
    await t.runAsync(() async {
      final s = vault(paidOn: '2026-12-01');
      Directory('build/dress').createSync(recursive: true);
      Directory('build/notice').createSync(recursive: true);
      final all = {...looks, 'mixed': const KiraLook(wear: {'sail': 'rig', 'bow': 'pennant', 'side': 'wheel', 'mate': 'gull', 'shore': 'hut', 'head': 'crown', 'outfit': 'robe', 'hand': 'mug'}), 'night': const KiraLook(wear: {'back': 'cape', 'eyes': 'shades', 'fx': 'fx-fireworks', 'shore': 'chest', 'bow': 'lantern'})};
      for (final e in all.entries) {
        File('build/dress/${e.key}.json').writeAsStringSync(jsonEncode(boatPicture(s, see(s), now, look: e.value)));
        File('build/pics/notice__${e.key}.png').writeAsBytesSync(await kiraNoticePng(e.value));
        for (final (n, w, h) in [('a', 832, 640), ('c', 1204, 344)]) {
          for (final l in WaterLayer.values) {
            File('build/layers/${e.key}/${n}_${l.name}.png')
              ..parent.createSync(recursive: true)
              ..writeAsBytesSync(await waterLayerPng(see(s), l, width: w, height: h, look: e.value));
          }
        }
      }
    });
  });
}
