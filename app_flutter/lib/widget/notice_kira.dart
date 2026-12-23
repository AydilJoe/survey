// Kira on Android's always-there quick-add notification: a small picture of
// Kira as the person dressed it, drawn here and kept by the phone
// (DuitfulQuickAddNotifier.java). Plain Kira leaves the notification as it
// was. The picture is only the outfit: nothing about money is in it.
library;

import 'dart:typed_data';
import 'dart:ui' as ui;

import '../capture/capture_channel.dart';
import '../kira/kira_look.dart';
import '../kira/kira_paint.dart';
import '../kira/kira_wear.g.dart';

/// Kira on its own, with a clear background: [size] pixels square.
Future<Uint8List> kiraNoticePng(KiraLook look, {int size = 256}) async {
  // A thing in one hand would be cut off at the edge.
  if (!look.twoHands) look = look.put('hand', null);
  // No boat here, so what both hands hold goes on in front.
  final shapes = [
    ...kiraInBoat('happy', look),
    ...kiraMoved(
      kiraBothHands(look, (kKiraPapers[look.paper]?.$2 ?? kKiraReceipt.$2)),
      0,
      look.dressed ? -kKiraLift : 0,
    ),
  ];
  final recorder = ui.PictureRecorder();
  final canvas = ui.Canvas(recorder);
  // The head and shoulders fill it: at this size a whole outfit is a blur.
  final unit = size / 84;
  canvas
    ..scale(unit)
    ..translate(42 - 32, look.dressed ? 27 : 9);
  paintKiraShapes(canvas, shapes);
  final picture = recorder.endRecording();
  final image = await picture.toImage(size, size);
  picture.dispose();
  final png = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  return png!.buffer.asUint8List();
}

class NoticeKira {
  KiraLook? _sent;

  /// True when the phone was told something new.
  Future<bool> sync(KiraLook look) async {
    if (!captureKit.available || look == _sent) return false;
    _sent = look;
    await captureKit.setKira(look.onKira ? await kiraNoticePng(look) : null);
    return true;
  }
}
