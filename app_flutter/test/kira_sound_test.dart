// Kira's sound (lib/sound): the bundled file, the one Sounds setting, and
// muting or leaving before it has started.
import 'dart:async';

import 'package:duitful/data/local_store.dart';
import 'package:duitful/data/vault.dart';
import 'package:duitful/sound/sounds.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final log = <String>[];
  Uint8List? sent;
  double? volume;

  setUp(() {
    log.clear();
    sent = null;
    volume = null;
    soundOn = true;
    Sounds.tunePlayer = (mp3, v) async {
      log.add('play');
      sent = mp3;
      volume = v;
    };
    Sounds.tuneStopper = () async => log.add('stop');
  });
  tearDown(() => soundOn = true);

  test('the file is an MP3 of a small size', () async {
    final d = await rootBundle.load(Sounds.surfaceAsset);
    expect(d.lengthInBytes, inInclusiveRange(20000, 200000));
    final id3 = d.getUint8(0) == 0x49 && d.getUint8(1) == 0x44;
    final frame = d.getUint8(0) == 0xff && d.getUint8(1) & 0xe0 == 0xe0;
    expect(id3 || frame, isTrue);
    expect(Sounds.surfaceHit, lessThan(Sounds.surfaceLength));
  });

  test('plays the whole file, not at full volume', () async {
    await Sounds.surface();
    expect(log, ['play']);
    final d = await rootBundle.load(Sounds.surfaceAsset);
    expect(sent!.length, d.lengthInBytes);
    expect(volume, inExclusiveRange(0, 1));
  });

  test('Sounds off: nothing plays', () async {
    soundOn = false;
    await Sounds.surface();
    expect(log, isEmpty);
  });

  test('stopped before it started: it never starts', () async {
    final playing = Sounds.surface();
    unawaited(Sounds.stopSurface());
    await playing;
    expect(log, ['stop']);
  });

  test('turning Sounds off in Settings ends it', () async {
    final v = VaultController(store: MemoryLocalStore());
    await v.setSounds(false);
    expect(soundOn, isFalse);
    expect(log, ['stop']);
    await Sounds.surface();
    expect(log, ['stop']);
    await v.setSounds(true);
    await Sounds.surface();
    expect(log, ['stop', 'play']);
  });

  test('the phone gets the bytes and the volume; a missing player is quiet', () async {
    const channel = MethodChannel('duitful/kit');
    final calls = <MethodCall>[];
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (c) async {
      calls.add(c);
      throw MissingPluginException();
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    Sounds.tunePlayer = Sounds.nativeTunePlayer;
    Sounds.tuneStopper = Sounds.nativeTuneStopper;
    await Sounds.surface();
    await Sounds.stopSurface();
    expect(calls.map((c) => c.method), ['playTune', 'stopTune']);
    expect((calls.first.arguments as Map)['mp3'], isA<Uint8List>());
  });
}
