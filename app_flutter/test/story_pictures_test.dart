// ignore_for_file: type=lint
import 'dart:io';
import 'dart:ui' as ui;
import 'package:duitful/story/story_facts.dart';
import 'package:duitful/story/story_page.dart';
import 'package:duitful/theme/theme.dart';
import 'package:duitful/theme/tokens.dart';
import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

final env = {'T': '1.6,4.2', 'TH': 'light', 'OUT': 'build/story'};
const themes = {
  'light': DuitfulColors.light, 'dark': DuitfulColors.dark, 'ais': DuitfulColors.aisKacang,
  'riso': DuitfulColors.riso, 'teh': DuitfulColors.classicLight, 'kopi': DuitfulColors.classicDark,
};
StoryFacts facts({bool free = false}) => StoryFacts(
  year: true, start: '2026-01-01', end: '2026-12-22', daysLogged: 312, daysInRange: 356,
  bestStreak: 41, debtPct: 38, debtFree: free, topCategory: 'Food', topPct: 34, keptPct: 27, weekendPct: 30, persona: kPersonaDebt, dayMarks: [for (var i = 0; i < 356; i++) (i * 37 % 101) > 11]);
List<StorySlide> all() => [
  ...storySlides(facts()),
  storySlides(facts(free: true)).firstWhere((s) => s.kind == StorySlideKind.debtFree),
  const StorySlide(kind: StorySlideKind.milestone, kicker: 'Milestone unlocked', count: 30, line: 'days in a row. One day at a time.', mood: 'party'),
  ...storySlides(StoryFacts(year: false, start: '2026-11-01', end: '2026-11-30', daysLogged: 23, daysInRange: 30, bestStreak: 5, debtPct: 4, debtFree: false, topCategory: 'Groceries & household', topPct: 72, keptPct: 64, weekendPct: 3, persona: kPersonaFood, dayMarks: [for (var i = 0; i < 30; i++) i % 4 != 2])).skip(1).take(6),
  const StorySlide(kind: StorySlideKind.pet, kicker: "Kira's debt journey", count: 62, suffix: '%', line: 'of my debt cleared. Kira is now: Halfway hero', mood: 'proud'),
];
Future<void> font() async {
  final l = FontLoader('Instrument Sans');
  for (final f in ['Regular', 'Medium', 'SemiBold']) { l.addFont(Future.value(ByteData.sublistView(File('assets/fonts/InstrumentSans-$f.ttf').readAsBytesSync()))); }
  await l.load();
}
void main() {
  final out = env['OUT']!;
  final times = (env['T'] ?? '0.3,0.8,1.6,3.5').split(',').map(double.parse).toList();
  final w = double.parse(env['W'] ?? '390'), h = double.parse(env['H'] ?? '844');
  final ratio = double.parse(env['R'] ?? '1');
  final ts = double.parse(env['TS'] ?? '1');
  for (final th in (env['TH'] ?? 'light').split(',')) {
    final pick = env['S'];
    for (var i = 0; i < all().length; i++) {
      if (pick != null && !pick.split(',').contains(all()[i].kind.name)) continue;
      testWidgets('$th $i', (t) async {
        await t.runAsync(font);
        t.view.devicePixelRatio = 1; t.view.physicalSize = Size(w, h); addTearDown(t.view.reset);
        t.view.padding = const FakeViewPadding(top: 47, bottom: 34);
        final c = themes[th]!;
        final key = GlobalKey();
        await t.pumpWidget(RepaintBoundary(key: key, child: MaterialApp(debugShowCheckedModeBanner: false,
          builder: (c, w) => MediaQuery(data: MediaQuery.of(c).copyWith(textScaler: TextScaler.linear(ts), disableAnimations: env['STILL'] == '1'), child: w!),
          theme: buildDuitfulTheme(th == 'dark' || th == 'kopi' ? Brightness.dark : Brightness.light, colors: c),
          home: StoryPage(slides: [all()[i]], shareText: '', first: i))));
        for (var q = 0; q < 6; q++) { await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 60))); await t.pump(); }
        var at = 0.0;
        for (final tt in times) {
          while (at < tt - 1e-6) { final d = (tt - at).clamp(0, 0.05); at += d; await t.pump(Duration(microseconds: (d * 1e6).round())); }
          final img = await t.runAsync(() => (key.currentContext!.findRenderObject() as RenderRepaintBoundary).toImage(pixelRatio: ratio));
          final b = await t.runAsync(() => img!.toByteData(format: ui.ImageByteFormat.png));
          File('$out/${th}_${i.toString().padLeft(2, '0')}_${all()[i].kind.name}_${(tt * 1000).round().toString().padLeft(5, '0')}.png').writeAsBytesSync(b!.buffer.asUint8List());
        }
        await t.pumpWidget(const SizedBox());
      });
    }
  }
}
