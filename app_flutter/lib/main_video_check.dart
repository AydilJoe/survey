// Throwaway: plays story slides and shares each one, for the check only.
import 'dart:async';
import 'dart:io';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'story/story_facts.dart';
import 'story/story_page.dart';
import 'story/story_video.dart';
import 'theme/theme.dart';
import 'theme/tokens.dart';

const slides = [
  StorySlide(kind: StorySlideKind.kept, kicker: 'You kept', count: 27, suffix: '%', line: 'of what came in', mood: 'proud'),
  StorySlide(kind: StorySlideKind.debtFree, kicker: 'You did it', big: 'Debt-free', line: 'Every debt you tracked is at zero.', mood: 'party'),
  StorySlide(kind: StorySlideKind.debt, kicker: 'This year you cleared', count: 38, suffix: '%', line: 'of your debt. Keep chipping away.', mood: 'proud'),
];
final nav = GlobalKey<NavigatorState>();
void say(String s) => debugPrint('VCHECK $s');

/// Says out loud what the app swallows.
class Loud implements VideoMaker {
  int n = 0;
  Future<void> _t(String what, Future<void> Function() f) async {
    try { await f(); } catch (e) { say('ERR $what $n $e'); rethrow; }
  }
  static const p = PhoneVideoMaker();
  @override Future<void> begin(String path, int w, int h, Uint8List? s) { n = 0; say('begin $w $h ${s?.length}'); return _t('begin', () => p.begin(path, w, h, s)); }
  @override Future<void> frame(Uint8List b, int s, int o) { n++; if (n < 6 || n % 20 == 0) say('frame $n'); return _t('frame', () => p.frame(b, s, o)); }
  @override Future<void> finish() => _t('finish', p.finish);
  @override Future<void> cancel() => p.cancel();
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  storyVideoMaker = Loud();
  storyVideoPatience = const Duration(minutes: 10);
  runApp(MaterialApp(navigatorKey: nav, debugShowCheckedModeBanner: false,
      theme: buildDuitfulTheme(Brightness.light, colors: DuitfulColors.light), home: const Scaffold()));
  await Future<void>.delayed(const Duration(seconds: 2));
  final docs = await getApplicationDocumentsDirectory();
  final out = Directory('${docs.path}/vcheck')..createSync(recursive: true);
  for (final (i, s) in slides.indexed) {
    final sent = Completer<String>();
    storySharer = (p, _) async => sent.complete(p);
    unawaited(nav.currentState!.push(PageRouteBuilder<void>(pageBuilder: (_, _, _) => StoryPage(slides: [s], shareText: '', first: i))));
    await Future<void>.delayed(const Duration(milliseconds: 1500));
    final w = Stopwatch()..start();
    void walk(Element e) {
      if (e.widget.key == const Key('story-share')) { (e.widget as GestureDetector).onTap!(); return; }
      e.visitChildren(walk);
    }
    walk(nav.currentContext! as Element);
    try {
      final p = await sent.future.timeout(const Duration(minutes: 5));
      File(p).copySync('${out.path}/$i.${p.split('.').last}');
      say('$i ${p.split('/').last} ${File(p).lengthSync()} bytes ${w.elapsedMilliseconds} ms');
    } catch (e) { say('$i FAILED $e'); }
    nav.currentState!.pop();
    await Future<void>.delayed(const Duration(milliseconds: 500));
  }
  // The errors a phone would swallow, spelled out.
  try {
    await const PhoneVideoMaker().begin('${out.path}/bad.mp4', 720, 1552, null);
    await const PhoneVideoMaker().frame(Uint8List(10), 2880, 0);
    say('bad frame taken');
  } catch (e) { say('bad frame refused'); }
  await const PhoneVideoMaker().cancel();
  say('bad file left: ${File('${out.path}/bad.mp4').existsSync()}');
  say('DONE');
}
