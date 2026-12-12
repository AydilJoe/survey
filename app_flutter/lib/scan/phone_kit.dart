// The phone's own kits on channel `duitful/kit` (DuitfulKit.kt on Android,
// DuitfulKit in AppDelegate.swift on iPhone): reading text from a photo and
// the document scanner. Nothing leaves the phone.
import 'package:flutter/services.dart';

import 'receipt_items.dart';

class OcrResult {
  const OcrResult(this.text, this.words);
  final String text;
  final List<OcrWord> words;

  /// The receipt's rows rebuilt from the words (name … price on one row),
  /// else the reader's own lines.
  String get rowsText {
    final rows = splitReconstructRows(words);
    return rows.isEmpty ? text : rows.map((r) => r.text).join('\n');
  }

  List<OcrWord?> get rowBoxes => [
    for (final r in splitReconstructRows(words)) r.box,
  ];
}

sealed class ScanOutcome {
  const ScanOutcome();
}

class ScanPages extends ScanOutcome {
  const ScanPages(this.paths);
  final List<String> paths;
}

class ScanCancelled extends ScanOutcome {
  const ScanCancelled();
}

/// No scanner on this phone (no Play services, a simulator): pick a photo.
class ScanUnavailable extends ScanOutcome {
  const ScanUnavailable();
}

/// The kit the app uses; tests put a fake here.
PhoneKit phoneKit = const ChannelPhoneKit();

abstract class PhoneKit {
  Future<OcrResult?> recognizeText(String path);
  Future<ScanOutcome> scanDocument({int pages = 1});
}

class ChannelPhoneKit implements PhoneKit {
  const ChannelPhoneKit();
  static const _ch = MethodChannel('duitful/kit');

  @override
  Future<OcrResult?> recognizeText(String path) async {
    try {
      final r = await _ch.invokeMapMethod<String, Object?>('recognizeText', {
        'path': path,
      });
      if (r == null) return null;
      double d(Object? v) => v is num ? v.toDouble() : double.nan;
      return OcrResult('${r['text'] ?? ''}', [
        for (final w in (r['words'] as List? ?? const []))
          if (w is Map)
            OcrWord('${w['text'] ?? ''}', d(w['x0']), d(w['y0']), d(w['x1']), d(w['y1'])),
      ]);
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null;
    }
  }

  @override
  Future<ScanOutcome> scanDocument({int pages = 1}) async {
    try {
      final r = await _ch.invokeMapMethod<String, Object?>('scanDocument', {
        'pages': pages,
      });
      if (r == null || r['cancelled'] == true) return const ScanCancelled();
      final paths = [for (final p in (r['paths'] as List? ?? const [])) '$p'];
      return paths.isEmpty ? const ScanCancelled() : ScanPages(paths);
    } on PlatformException catch (e) {
      return e.code == 'BUSY' ? const ScanCancelled() : const ScanUnavailable();
    } on MissingPluginException {
      return const ScanUnavailable();
    }
  }
}
