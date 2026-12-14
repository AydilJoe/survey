// The Android home-screen widget's summary (buildWidgetSummary and
// syncWidgetSummary in app/script.js). Words, the month ring, the review
// count and bill names only: never a balance or an amount. Cleared on lock,
// so a locked phone shows only the calendar ring.
library;

import 'dart:convert';

import 'package:flutter/services.dart';

import '../data/ledger.dart';
import '../data/state.dart';
import '../data/streak.dart';
import '../data/vault.dart' show ThemeChoice;
import '../dates.dart';
import '../i18n.dart';

/// The widgets know Light, Dark and Pastel. Ais kacang is the old Pastel;
/// Riso and Teh ais are light themes, Kopi ais a dark one.
String widgetTheme(ThemeChoice t) => switch (t) {
  ThemeChoice.system => 'system',
  ThemeChoice.dark || ThemeChoice.kopiAis => 'dark',
  ThemeChoice.aisKacang => 'pastel',
  _ => 'light',
};

/// "Late", "Today", "Tomorrow", a weekday this week, else "in 9 days".
String widgetWhenLabel(int delta, DateTime now) {
  if (delta < 0) return tr('Late');
  if (delta == 0) return tr('Today');
  if (delta == 1) return tr('Tomorrow');
  if (delta <= 6) {
    final d = DateTime(now.year, now.month, now.day + delta);
    return longWeekday(d.weekday);
  }
  return trn(delta, 'in {n} day', 'in {n} days');
}

/// buildWidgetSummary: [s] null means locked.
Map<String, Object> buildWidgetSummary(
  DuitfulState? s,
  DateTime now, {
  ThemeChoice theme = ThemeChoice.system,
}) {
  final daysInMonth = DateTime(now.year, now.month + 1, 0).day;
  final daysLeft = (daysInMonth - now.day + 1).clamp(1, 31);
  final dayPct = (now.day / daysInMonth * 100).round().clamp(0, 100);
  final locked = s == null;
  final pending = s?.raw['pendingTxns'];
  final reviewCount = !locked && pending is List ? pending.length : 0;
  final base = <String, Object>{
    'theme': widgetTheme(theme),
    'locked': locked,
    'month': longMonth(now.month),
    'daysLeft': daysLeft,
    'dayPct': dayPct,
    'daysLeftShort': tr('{n}d', {'n': daysLeft}),
    'daysLeftLines': tr('days left').replaceFirst(' ', '\n'),
    'daysLeftLong': trn(daysLeft, '{n} day left', '{n} days left'),
    'reviewCount': reviewCount,
    'reviewWord': tr('to review'),
    'reviewLine': tr('{n} to review', {'n': reviewCount}),
    'comingUp': tr('Coming up'),
    'noUpcoming': tr('Nothing due soon'),
    'lockedTitle': tr('Duitful · locked'),
    'lockedHint': tr('Open to see more'),
    'scanLabel': tr('Scan receipt'),
    'splitLabel': tr('Split'),
    'logSpendLabel': '+ ${tr('Log a spend')}',
    'catFood': tr('Food'),
    'catTransport': tr('Transport'),
    'catGroceries': tr('Groceries'),
    'catOther': tr('Other'),
  };
  if (s == null) {
    return {
      ...base,
      'status': '',
      'tone': 'ok',
      'due1Name': '',
      'due1When': '',
      'due2Name': '',
      'due2When': '',
      'dueSub': '',
      'streakDays': 0,
      'streakLabel': '',
      'walletNames': const <String>[],
    };
  }
  final hero = HeroFigures.of(s, now);
  var tone = 'ok';
  var status = tr('On track');
  if (hero.income > 0) {
    if (hero.totalOut > hero.income) {
      tone = 'over';
      status = tr('Over');
    } else {
      final ratio = hero.totalOut / hero.income;
      if (ratio >= 0.85 || ratio > dayPct / 100 + 0.15) {
        tone = 'warn';
        status = tr('Careful');
      }
    }
  }
  final upcoming = [
    for (final u in upcomingReminders(s, now, daysAhead: 14))
      if (!u.incoming && u.name.trim().isNotEmpty) u,
  ];
  final d1 = upcoming.isNotEmpty ? upcoming[0] : null;
  final d2 = upcoming.length > 1 ? upcoming[1] : null;
  final due1When = d1 == null ? '' : widgetWhenLabel(d1.delta, now);
  final due2Name = d2?.name.trim() ?? '';
  final due2When = d2 == null ? '' : widgetWhenLabel(d2.delta, now);
  final dueSub = d1 == null
      ? tr('Nothing due soon')
      : d2 == null
      ? due1When
      : '$due1When · $due2Name $due2When';
  final streak = computeStreak(s.raw, dayIso(now));
  final streakDays = streak.enabled && streak.current > 0 ? streak.current : 0;
  return {
    ...base,
    'status': status,
    'tone': tone,
    'due1Name': d1?.name.trim() ?? '',
    'due1When': due1When,
    'due2Name': due2Name,
    'due2When': due2When,
    'dueSub': dueSub,
    'streakDays': streakDays,
    'walletNames': [
      for (final w in s.raw['wallets'] is List ? s.raw['wallets'] as List : [])
        if (w is Map && '${w['name'] ?? ''}'.trim().isNotEmpty)
          '${w['name']}'.trim(),
    ].take(12).toList(),
    'streakLabel': streakDays > 0 ? '🔥 ${tr('{n}d', {'n': streakDays})}' : '',
  };
}

/// The phone's side; tests put a fake here.
abstract class WidgetKit {
  Future<void> syncWidget(Map<String, Object> summary);
}

class ChannelWidgetKit implements WidgetKit {
  const ChannelWidgetKit();
  static const _ch = MethodChannel('duitful/kit');

  @override
  Future<void> syncWidget(Map<String, Object> summary) async {
    try {
      await _ch.invokeMethod('syncWidget', summary);
    } on MissingPluginException {
      // Tests, desktop and iPhone (no widget yet).
    } on PlatformException {
      // The next change tries again.
    }
  }
}

WidgetKit widgetKit = const ChannelWidgetKit();

/// syncWidgetSummary: sends only when something the widget shows changed.
class WidgetSync {
  String? _sent;

  /// True when the phone was told.
  Future<bool> sync(
    DuitfulState? s,
    DateTime now, {
    ThemeChoice theme = ThemeChoice.system,
    bool force = false,
  }) async {
    final summary = buildWidgetSummary(s, now, theme: theme);
    final key = jsonEncode(summary);
    if (!force && key == _sent) return false;
    _sent = key;
    await widgetKit.syncWidget(summary);
    return true;
  }
}
