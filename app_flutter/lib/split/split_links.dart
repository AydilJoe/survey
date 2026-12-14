// duitful.app/split links that open the app (App Links on Android,
// Associated Domains on iPhone). A link can arrive before the vault is open;
// it waits here until the app shell is on screen, like the web's held
// quick actions, then splitHandleDeepLink adds it.
import 'dart:async';

import 'package:app_links/app_links.dart';
import 'package:flutter/services.dart';

class SplitLinks {
  SplitLinks._();
  static final SplitLinks instance = SplitLinks._();

  final List<Uri> _pending = [];
  void Function(Uri uri)? _handler;
  StreamSubscription<Uri>? _sub;

  /// Starts listening once, at launch (the cold-start link included).
  /// [source] replaces the platform's links in tests.
  void start({Stream<Uri>? source}) {
    if (_sub != null) return;
    try {
      _sub = (source ?? AppLinks().uriLinkStream).listen(add, onError: (_) {});
    } catch (_) {
      // No platform channel (tests, desktop): links simply never arrive.
    }
    if (source == null) _quickStart();
  }

  /// iPhone's quick actions and Siri / Shortcuts (DuitfulQuickLinks in
  /// AppDelegate.swift) hand over duitful://action/ links on their own
  /// channel: `take` once at launch, then `link` as they come.
  static const _quick = MethodChannel('duitful/quick');
  Future<void> _quickStart() async {
    try {
      _quick.setMethodCallHandler((call) async {
        if (call.method == 'link') {
          final u = Uri.tryParse('${call.arguments ?? ''}');
          if (u != null) add(u);
        }
      });
      final waiting = await _quick.invokeMethod<List<Object?>>('take');
      for (final l in waiting ?? const []) {
        final u = Uri.tryParse('$l');
        if (u != null) add(u);
      }
    } on Object {
      // Android and tests: the links come through app_links.
    }
  }

  void add(Uri uri) {
    final h = _handler;
    if (h != null) {
      h(uri);
    } else {
      _pending.add(uri);
    }
  }

  /// The open app takes links from now on, starting with any that waited.
  void attach(void Function(Uri uri) handler) {
    _handler = handler;
    final waiting = [..._pending];
    _pending.clear();
    waiting.forEach(handler);
  }

  void detach(void Function(Uri uri) handler) {
    if (_handler == handler) _handler = null;
  }
}
