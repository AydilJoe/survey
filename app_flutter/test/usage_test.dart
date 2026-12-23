import 'dart:convert';

import 'package:duitful/data/local_store.dart';
import 'package:duitful/usage/usage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  late List<Map<String, dynamic>> sent;
  late int answer;
  late DateTime now;

  Usage make(MemoryLocalStore store) => Usage(
    store: store,
    platform: 'android',
    version: '2.0.0',
    clock: () => now,
    client: MockClient((req) async {
      sent.add(jsonDecode(req.body) as Map<String, dynamic>);
      return http.Response('{}', answer);
    }),
  );

  setUp(() {
    sent = [];
    answer = 200;
    now = DateTime(2026, 12, 17, 10);
  });

  test('a first start makes an ID and sends nothing before a choice', () async {
    final store = MemoryLocalStore();
    final u = make(store);
    await u.start();
    expect(u.id, matches(RegExp(r'^[a-f0-9]{32}$')));
    expect(u.asking, isTrue);
    expect(u.queue.single['n'], 'first_open');
    await u.flush();
    expect(sent, isEmpty);
  });

  test('Keep on sends the queue, then clears it', () async {
    final u = make(MemoryLocalStore());
    await u.start();
    u.track('screen_open', {'screen': 'debts'});
    await u.setChoice(UsageChoice.on);
    await u.flush();
    expect(sent, hasLength(1));
    expect(sent.single['id'], u.id);
    expect(sent.single['p'], 'android');
    expect(sent.single['v'], '2.0.0');
    final names = (sent.single['e'] as List).map((e) => e['n']).toList();
    expect(names, ['first_open', 'screen_open']);
    expect((sent.single['e'] as List)[1]['d'], '2026-12-17');
    expect(u.queue, isEmpty);
  });

  test('a failed send keeps the queue for next time', () async {
    final u = make(MemoryLocalStore());
    await u.start();
    answer = 503;
    await u.setChoice(UsageChoice.on);
    await u.flush();
    expect(u.queue, isNotEmpty);
  });

  test('once a day means once a day', () async {
    final u = make(MemoryLocalStore());
    await u.start();
    u.trackDaily('day_active', {'tier': 'free'});
    u.trackDaily('day_active', {'tier': 'free'});
    expect(u.queue.where((e) => e['n'] == 'day_active'), hasLength(1));
    now = now.add(const Duration(days: 1));
    u.trackDaily('day_active', {'tier': 'free'});
    expect(u.queue.where((e) => e['n'] == 'day_active'), hasLength(2));
  });

  test('Turn off clears the queue, asks to forget, and counts nothing', () async {
    final store = MemoryLocalStore();
    final u = make(store);
    await u.start();
    u.track('kira_ask');
    await u.setChoice(UsageChoice.off);
    await u.flush();
    expect(u.queue, isEmpty);
    expect(sent.single, {'id': u.id, 'forget': true});
    u.track('kira_ask');
    expect(u.queue, isEmpty);
    // The choice and the ID survive a restart.
    final again = make(store);
    await again.start();
    expect(again.choice, UsageChoice.off);
    expect(again.id, u.id);
    expect(again.queue, isEmpty);
  });

  test('Android: a Play install is store until marked as a test phone', () async {
    final store = MemoryLocalStore();
    final u = make(store)..installer = 'com.android.vending';
    await u.start();
    expect(u.canMarkTester, isTrue);
    await u.setChoice(UsageChoice.on);
    expect(sent.last['t'], 'store');
    await u.setTester(true);
    u.track('kira_ask');
    await u.flush();
    expect(sent.last['t'], 'test');
    // The mark survives a restart, and comes off again.
    final again = make(store)..installer = 'com.android.vending';
    await again.start();
    expect(again.tester, isTrue);
    await again.setTester(false);
    expect(again.source, 'store');
    expect(await store.get(kUsageTesterKey), isNull);
  });

  test('an install that names no store sends no label', () async {
    final u = make(MemoryLocalStore());
    await u.start();
    await u.setChoice(UsageChoice.on);
    expect(sent.single.containsKey('t'), isFalse);
  });

  test('iPhone: TestFlight and the App Store name themselves', () {
    Usage ios(String installer) => Usage(
      store: MemoryLocalStore(),
      platform: 'ios',
      version: '2.1.0',
      installer: installer,
    );
    expect(ios('com.apple.testflight').source, 'test');
    expect(ios('com.apple').source, 'store');
    expect(ios('com.apple.simulator').source, '');
    expect(ios('').source, '');
    expect(ios('com.apple.testflight').canMarkTester, isFalse);
  });

  test('the queue keeps only the newest events', () async {
    final u = make(MemoryLocalStore());
    await u.start();
    for (var i = 0; i < kUsageQueueCap + 20; i++) {
      u.track('kira_ask');
    }
    expect(u.queue, hasLength(kUsageQueueCap));
  });

  test('names the server knows', () {
    expect(usageSnake('recurringSplits'), 'recurring_splits');
    expect(usageSnake('kiraHub'), 'kira_hub');
    expect(usageTier('proTaste'), 'pro');
    expect(usageTier('aiplus'), 'aiplus');
  });
}
