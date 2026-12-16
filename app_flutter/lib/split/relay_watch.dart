// The background "I've paid" check (splitRelayWatchList /
// splitRelayWatchSync in app/split.js): the split bills that still have
// someone owing are handed to the phone (DuitfulRelayWatch.java with
// WorkManager, DuitfulRelayWatch in AppDelegate.swift with a
// BGAppRefreshTask), which opens their mailboxes while Duitful is closed and
// posts "{who} says they paid {a}". Only open bills; turned off with Settings
// → "Notify me when someone says they've paid" or "Track split payments".
import 'dart:convert';

import 'package:flutter/services.dart';

import '../data/state.dart';
import '../i18n.dart';
import 'split_core.dart';
import 'split_relay.dart';

/// One watched mailbox: id, key, the bill's title and the open people.
List<Json> relayWatchList(DuitfulState s) {
  final b = SplitBook(s);
  final sp = b.split;
  if (sp['relayOff'] == true || sp['relayNotifyOff'] == true) return const [];
  final out = <Json>[];
  for (final rec in SplitRelay.owned(b)) {
    final open = [
      for (final p in SplitBook.peopleOf(rec))
        if (p['status'] == 'open' && SplitBook.personRemaining(p) > 0) p,
    ];
    if (open.isEmpty) continue;
    final relay = rec['relay'] as Map;
    out.add({
      'id': '${relay['id'] ?? ''}',
      'key': '${relay['key'] ?? ''}',
      'ti': '${rec['title'] ?? ''}',
      'p': {for (final p in open) '${p['id']}': '${p['name'] ?? ''}'},
    });
  }
  return out;
}

/// The events the app has already handled, newest 400.
List<String> relayWatchSeen(DuitfulState s) {
  final all = [
    for (final rec in SplitRelay.owned(SplitBook(s)))
      ...((rec['relay'] as Map)['seen'] as List).map((e) => '$e'),
  ];
  return all.length > 400 ? all.sublist(all.length - 400) : all;
}

/// The words the phone posts without the app, in the app's language.
Map<String, String> relayWatchStrings() => {
  'paid': tr('{who} says they paid {a}'),
  'someone': tr('Someone'),
  'bill': tr('Split bill'),
  'confirm': tr('{title} · Open Duitful to confirm'),
  'channel': tr('Split payments'),
  'channelText': tr("When someone says they've paid a bill you split."),
};

/// The phone's side; tests put a fake here.
abstract class RelayWatchKit {
  Future<void> relayWatch({
    required List<Json> boxes,
    required List<String> seen,
    required bool on,
    required Map<String, String> strings,
  });
}

class ChannelRelayWatchKit implements RelayWatchKit {
  const ChannelRelayWatchKit();
  static const _ch = MethodChannel('duitful/kit');

  @override
  Future<void> relayWatch({
    required List<Json> boxes,
    required List<String> seen,
    required bool on,
    required Map<String, String> strings,
  }) async {
    try {
      await _ch.invokeMethod('relayWatch', {
        'boxes': boxes,
        'seen': seen,
        'on': on,
        'strings': strings,
      });
    } on MissingPluginException {
      // Tests and desktop: no background check.
    } on PlatformException {
      // Not now; the next sync tries again.
    }
  }
}

RelayWatchKit relayWatchKit = const ChannelRelayWatchKit();

/// Sends the list when it changed (bills, people, what's been seen, the
/// language). [ask] is called once, the first time there is a bill worth
/// watching: the moment "allow notifications?" makes sense.
class RelayWatchSync {
  RelayWatchSync({this.ask});

  final Future<void> Function()? ask;
  String? _sent;
  bool _asked = false;

  /// True when the phone was told.
  Future<bool> sync(DuitfulState s) async {
    final boxes = relayWatchList(s);
    final seen = relayWatchSeen(s);
    final sig = jsonEncode({'boxes': boxes, 'n': seen.length, 'lang': appLang});
    if (sig == _sent) return false;
    if (boxes.isNotEmpty && !_asked) {
      _asked = true;
      await ask?.call();
    }
    await relayWatchKit.relayWatch(
      boxes: boxes,
      seen: seen,
      on: boxes.isNotEmpty,
      strings: relayWatchStrings(),
    );
    _sent = sig;
    return true;
  }
}
