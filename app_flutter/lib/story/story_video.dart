/// One slide of Kira's story as a short video, made on the phone: the same
/// slide the person sees (never an amount), stepped through its scene frame
/// by frame, with the scene's own sounds and Kira's. Nothing is uploaded; the
/// phone's own encoder writes the mp4 (DuitfulVideo in AppDelegate.swift,
/// DuitfulVideo.kt) and the share sheet takes it from there.
///
/// It opens on the finished slide for a moment, which is what chats show
/// before anyone presses play, then dissolves into the scene's start.
library;

import 'dart:async';
import 'dart:collection';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/services.dart';

import 'story_sounds.dart';

const kVideoFps = 30;

/// The finished slide at the start: held, then dissolving into the scene.
const kVideoHold = 5, kVideoDissolve = 6;

/// How many frames may be on their way to the encoder at once: the next is
/// drawn while the last is written, without filling the phone's memory.
const _ahead = 3;

/// A phone that would take longer than this sends the picture instead.
Duration storyVideoPatience = const Duration(seconds: 40);

/// An encoder that doesn't answer for this long has stopped for good.
Duration storyVideoStall = const Duration(seconds: 15);

/// The person left (closed the story, or the app went to the back): nothing
/// is sent at all.
class VideoLeft implements Exception {
  const VideoLeft();
}

/// The phone's encoder. Tests swap [storyVideoMaker].
abstract class VideoMaker {
  /// [sound] is 16-bit stereo at [kSceneRate], or null for a silent video.
  Future<void> begin(String path, int width, int height, Uint8List? sound);

  /// One frame, [stride] bytes a row, the video's corner [offset] bytes in.
  Future<void> frame(Uint8List rgba, int stride, int offset);
  Future<void> finish();
  Future<void> cancel();
}

VideoMaker storyVideoMaker = const PhoneVideoMaker();

class PhoneVideoMaker implements VideoMaker {
  const PhoneVideoMaker();
  static const _channel = MethodChannel('duitful/video');

  @override
  Future<void> begin(String path, int width, int height, Uint8List? sound) =>
      _channel.invokeMethod<void>('begin', {
        'path': path,
        'width': width,
        'height': height,
        'fps': kVideoFps,
        'bitRate': (width * height * kVideoFps * 0.15).round(),
        'sound': sound,
        'soundRate': kSceneRate,
      });

  @override
  Future<void> frame(Uint8List rgba, int stride, int offset) =>
      _channel.invokeMethod<void>('frame', {
        'rgba': rgba,
        'stride': stride,
        'offset': offset,
      });

  @override
  Future<void> finish() => _channel.invokeMethod<void>('finish');

  @override
  Future<void> cancel() async {
    try {
      await _channel.invokeMethod<void>('cancel');
    } on Object {
      // Nothing was being made.
    }
  }
}

/// How many times larger than [slide] the video is drawn: 720 on the short
/// side, which every phone's encoder takes, and never past 1920 on the long.
double videoRatio(ui.Size slide) =>
    math.min(720 / slide.shortestSide, 1920 / slide.longestSide);

/// Where scene second [t] is in the video.
double videoAt(double t) => t + kVideoHold / kVideoFps;

/// Makes the video at [path], or throws; what was half made is cleared.
///
/// [show] puts the slide at a moment and waits until it is drawn; [shoot]
/// takes that picture, starting before it returns. [progress] hears 0 to 1.
Future<void> makeStoryVideo({
  required String path,
  required double seconds,
  required Uint8List? sound,
  required Future<void> Function(double t) show,
  required Future<ui.Image> Function() shoot,
  required void Function(double done) progress,
  required bool Function() left,
}) async {
  final maker = storyVideoMaker;
  final frames = (seconds * kVideoFps).round();
  final all = kVideoHold + frames;
  final waiting = Queue<Future<void>>();
  final clock = Stopwatch()..start();
  ui.Image? cover;
  // Frames reach the encoder in order, whichever is read back first.
  Future<void> before = Future.value();

  void stay() {
    if (left()) throw const VideoLeft();
  }

  try {
    await show(seconds);
    final last = cover = await shoot();
    // Encoders want sides in sixteens; the few pixels over are trimmed off
    // evenly.
    final w = last.width ~/ 16 * 16, h = last.height ~/ 16 * 16;
    final stride = last.width * 4;
    final offset = (last.height - h) ~/ 2 * stride + (last.width - w) ~/ 2 * 4;
    await maker.begin(path, w, h, sound).timeout(storyVideoStall);

    Future<void> send(Future<ui.Image> shot, double coverOpacity) {
      final turn = before;
      Future<void> go() async {
        var img = await shot;
        // The phone was turned halfway.
        if (img.width != last.width || img.height != last.height) {
          img.dispose();
          throw StateError('The slide changed size');
        }
        if (coverOpacity > 0) img = await _dissolve(img, last, coverOpacity);
        final bytes = await img.toByteData();
        if (!identical(img, last)) img.dispose();
        await turn;
        await maker
            .frame(bytes!.buffer.asUint8List(), stride, offset)
            .timeout(storyVideoStall);
      }

      // Awaited later; a failure in between is not an uncaught one.
      return before = go()..ignore();
    }

    for (var n = 0; n < all; n++) {
      stay();
      final k = n - kVideoHold;
      if (k < 0) {
        waiting.add(send(Future.value(last), 0));
      } else {
        await show(k / kVideoFps);
        stay();
        waiting.add(
          send(shoot(), math.max(0, 1 - (k + 1) / (kVideoDissolve + 1))),
        );
      }
      while (waiting.length > _ahead) {
        await waiting.first;
        waiting.removeFirst();
      }
      progress((n + 1) / all);
      if (n == 24 && clock.elapsed * (all / 25) > storyVideoPatience) {
        throw TimeoutException('This phone is too slow for a video');
      }
    }
    while (waiting.isNotEmpty) {
      await waiting.first;
      waiting.removeFirst();
    }
    stay();
    await maker.finish().timeout(storyVideoStall);
  } catch (_) {
    // Let the frames already on their way land first.
    await before.then<void>((_) {}, onError: (_) {});
    await maker.cancel().timeout(storyVideoStall, onTimeout: () {});
    rethrow;
  } finally {
    cover?.dispose();
  }
}

/// [cover] over [img], see-through.
Future<ui.Image> _dissolve(ui.Image img, ui.Image cover, double opacity) async {
  final rec = ui.PictureRecorder();
  ui.Canvas(rec)
    ..drawImage(img, ui.Offset.zero, ui.Paint())
    ..drawImage(
      cover,
      ui.Offset.zero,
      ui.Paint()..color = ui.Color.fromRGBO(0, 0, 0, opacity),
    );
  final pic = rec.endRecording();
  final out = await pic.toImage(img.width, img.height);
  pic.dispose();
  img.dispose();
  return out;
}
