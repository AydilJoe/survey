import 'dart:io';
import 'package:duitful/story/story_facts.dart';
import 'package:duitful/story/story_scene.dart';
import 'package:duitful/story/story_scenes.dart';
import 'package:duitful/story/story_sounds.dart';
import 'package:flutter_test/flutter_test.dart';
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('dump', () async {
    StorySounds.mixer = (j) async { final w = Stopwatch()..start(); final o = mixCues(j); print('MIX ${j.cues.length} cues ${w.elapsedMilliseconds} ms'); return o; };
    Directory('dump').createSync();
    for (final (name, k, n, total) in [
      ('kept50', StorySlideKind.kept, 50, null), ('kept100', StorySlideKind.kept, 100, null), ('kept8', StorySlideKind.kept, 8, null),
      ('debt38', StorySlideKind.debt, 38, null), ('debt6', StorySlideKind.debt, 6, null), ('debt100', StorySlideKind.debt, 100, null),
      ('month20', StorySlideKind.logged, 20, 30), ('year240', StorySlideKind.logged, 240, 365), ('streak5', StorySlideKind.streak, 5, null),
      ('streak30', StorySlideKind.streak, 30, null), ('top', StorySlideKind.top, 40, null), ('persona', StorySlideKind.persona, 0, null),
      ('outro', StorySlideKind.outro, 0, null), ('milestone', StorySlideKind.milestone, 0, null),
    ]) {
      final t = (await StorySounds.track(sceneCues(SceneData(kind: k, count: n, total: total))))!;
      File('dump/$name.wav').writeAsBytesSync(t.from(0)!);
    }
  });
}
