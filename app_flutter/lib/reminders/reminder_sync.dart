/// Puts buildReminders() on the phone (scheduleNativeReminders in
/// app/script.js): never asks for permission by itself — only Settings →
/// Allow notifications does — and replaces every pending reminder with the
/// current list a moment after the data changes.
library;

import 'package:duitful/i18n.dart';

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import '../data/reminders.dart';
import '../data/state.dart';

/// What the phone does with reminders; tests use [MemoryReminderScheduler].
abstract class ReminderScheduler {
  Future<bool> granted();

  /// Asks the person; true when allowed.
  Future<bool> request();

  /// Cancels every pending reminder, then schedules [list].
  Future<void> replace(List<Reminder> list);
}

class MemoryReminderScheduler implements ReminderScheduler {
  MemoryReminderScheduler({this.allowed = false, this.answer = true});
  bool allowed;
  bool answer;
  List<Reminder> pending = const [];
  int replaced = 0;

  @override
  Future<bool> granted() async => allowed;
  @override
  Future<bool> request() async => allowed = answer;
  @override
  Future<void> replace(List<Reminder> list) async {
    replaced++;
    pending = List.unmodifiable(list);
  }
}

/// Android and iPhone: monthly at 9am on the day, in the phone's time zone.
class LocalReminderScheduler implements ReminderScheduler {
  LocalReminderScheduler({this.onTap});

  /// A tapped reminder's [Reminder.open].
  final void Function(String open)? onTap;

  final _plugin = FlutterLocalNotificationsPlugin();
  Future<void>? _ready;
  Future<void>? _started;
  Future<void>? _listening;

  /// Hears taps from launch on, the one that opened the app included. Asks
  /// for nothing and schedules nothing.
  Future<void> listen() => _listening ??= () async {
    try {
      await _start();
      final from = await _plugin.getNotificationAppLaunchDetails();
      if (from?.didNotificationLaunchApp ?? false) {
        _tapped(from?.notificationResponse);
      }
    } catch (e) {
      debugPrint('Reminder taps not heard: $e');
    }
  }();

  void _tapped(NotificationResponse? r) {
    final open = r?.payload ?? '';
    if (open.isNotEmpty) onTap?.call(open);
  }

  /// Time zones are only for scheduling: loading them waits until then, so
  /// a launch isn't slowed by them.
  Future<void> _init() => _ready ??= () async {
    await _start();
    tzdata.initializeTimeZones();
    try {
      final zone = await FlutterTimezone.getLocalTimezone();
      tz.setLocalLocation(tz.getLocation(zone.identifier));
    } catch (_) {
      tz.setLocalLocation(tz.getLocation('Asia/Kuala_Lumpur'));
    }
  }();

  Future<void> _start() => _started ??= () async {
    await _plugin.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings('@mipmap/ic_launcher'),
        iOS: DarwinInitializationSettings(
          requestAlertPermission: false,
          requestBadgePermission: false,
          requestSoundPermission: false,
        ),
      ),
      onDidReceiveNotificationResponse: _tapped,
    );
  }();

  AndroidFlutterLocalNotificationsPlugin? get _android => _plugin
      .resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin
      >();
  IOSFlutterLocalNotificationsPlugin? get _ios => _plugin
      .resolvePlatformSpecificImplementation<
        IOSFlutterLocalNotificationsPlugin
      >();

  @override
  Future<bool> granted() async {
    await _init();
    if (_android != null) {
      return await _android!.areNotificationsEnabled() ?? false;
    }
    final p = await _ios?.checkPermissions();
    return p?.isEnabled ?? false;
  }

  @override
  Future<bool> request() async {
    await _init();
    if (_android != null) {
      return await _android!.requestNotificationsPermission() ?? false;
    }
    return await _ios?.requestPermissions(
          alert: true,
          badge: true,
          sound: true,
        ) ??
        false;
  }

  static NotificationDetails get _details => NotificationDetails(
    android: AndroidNotificationDetails(
      'reminders',
      tr('Reminders'),
      channelDescription: tr('Bills, debt payments and pay days'),
      importance: Importance.defaultImportance,
    ),
    iOS: const DarwinNotificationDetails(),
  );

  @override
  Future<void> replace(List<Reminder> list) async {
    await _init();
    await _plugin.cancelAllPendingNotifications();
    final now = tz.TZDateTime.now(tz.local);
    for (final r in list) {
      if (r.at case final at?) {
        final when = tz.TZDateTime(
          tz.local,
          at.year,
          at.month,
          at.day,
          at.hour,
          at.minute,
        );
        if (!when.isAfter(now)) continue;
        await _plugin.zonedSchedule(
          id: r.id,
          title: r.title,
          body: r.body,
          scheduledDate: when,
          notificationDetails: _details,
          androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
          payload: r.open,
        );
        continue;
      }
      await _plugin.zonedSchedule(
        id: r.id,
        title: r.title,
        body: r.body,
        scheduledDate: nextMonthly(now, r.day),
        notificationDetails: _details,
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        matchDateTimeComponents: DateTimeComponents.dayOfMonthAndTime,
        payload: r.open,
      );
    }
  }
}

/// The next 9am on [day] from [now], skipping months that don't have it
/// (a reminder on the 31st waits for a month with one, as the phone's
/// calendar trigger does).
tz.TZDateTime nextMonthly(tz.TZDateTime now, int day) {
  var y = now.year, m = now.month;
  for (var i = 0; i < 14; i++) {
    final last = DateTime(y, m + 1, 0).day;
    if (day <= last) {
      final at = tz.TZDateTime(now.location, y, m, day, kReminderHour);
      if (at.isAfter(now)) return at;
    }
    m++;
    if (m > 12) {
      m = 1;
      y++;
    }
  }
  return tz.TZDateTime(now.location, y, m, 1, kReminderHour);
}

/// Keeps the phone's reminders in step with the vault.
class ReminderSync {
  ReminderSync(
    this.scheduler, {
    this.delay = const Duration(milliseconds: 1500),
  });

  final ReminderScheduler scheduler;
  final Duration delay;
  Timer? _timer;
  String? _last;

  /// After a change: reschedule in a moment (the web's requestReschedule).
  void request(DuitfulState s) {
    _timer?.cancel();
    _timer = Timer(delay, () => unawaited(sync(s)));
  }

  /// Schedules now; with [ask], asks for permission first. True when
  /// notifications are allowed.
  Future<bool> sync(DuitfulState s, {bool ask = false}) async {
    _timer?.cancel();
    try {
      var ok = await scheduler.granted();
      if (!ok && ask) ok = await scheduler.request();
      if (!ok) return false;
      final list = remindersEnabled(s) ? buildReminders(s) : const <Reminder>[];
      final sig = list
          .map((r) => '${r.at ?? r.day}|${r.title}|${r.body}|${r.open}')
          .join('\n');
      if (!ask && sig == _last) return true;
      await scheduler.replace(list);
      _last = sig;
      return true;
    } catch (e) {
      debugPrint('Reminders not scheduled: $e');
      return false;
    }
  }

  void dispose() => _timer?.cancel();
}
