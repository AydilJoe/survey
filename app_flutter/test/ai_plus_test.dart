import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:duitful/settings/settings_page.dart' show linkOpener;
import 'package:duitful/data/local_store.dart';
import 'package:duitful/data/tier.dart';
import 'package:duitful/data/vault.dart';
import 'package:duitful/data/vault_crypto.dart';
import 'package:duitful/pro/ai_plus.dart';
import 'package:duitful/pro/ai_plus_sheet.dart';
import 'package:duitful/pro/pro.dart';
import 'package:duitful/pro/pro_store.dart';
import 'package:duitful/theme/theme.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

Future<VaultKey> fastDerive(String p, String s) =>
    VaultKey.derive(p, s, rounds: 1000);

class SubStore implements ProStore {
  final out = StreamController<List<StorePurchase>>.broadcast();
  final finished = <String>[];
  final ordered = <StoreOffer>[];
  List<StoreOffer> sells = const [];
  List<StorePurchase> owned = [];
  List<StorePurchase> Function(StoreOffer o)? answer;

  @override
  Stream<List<StorePurchase>> get purchases => out.stream;
  @override
  Future<Map<String, String>> prices(Set<String> skus) async => const {};
  @override
  Future<bool> buy(String sku, {String? account}) async => false;
  @override
  Future<void> restore({String? account}) async {
    if (owned.isNotEmpty) out.add(owned);
  }

  @override
  Future<void> finish(StorePurchase p) async => finished.add(p.id);
  @override
  Future<List<StoreOffer>> offers(Set<String> skus) async =>
      sells.where((o) => skus.contains(o.sku)).toList();
  @override
  Future<bool> buyOffer(StoreOffer offer, {String? account}) async {
    ordered.add(offer);
    final a = answer?.call(offer);
    if (a != null) scheduleMicrotask(() => out.add(a));
    return true;
  }
}

const _play = [
  StoreOffer(sku: 'duitful_ai', price: 'RM 4.90', basePlan: 'monthly'),
  StoreOffer(sku: 'duitful_ai', price: 'RM 45.00', basePlan: 'yearly'),
  StoreOffer(
    sku: 'duitful_ai',
    price: 'RM 3.90',
    basePlan: 'monthly',
    offerId: 'pro-monthly',
  ),
  StoreOffer(
    sku: 'duitful_ai',
    price: 'RM 35.00',
    basePlan: 'yearly',
    offerId: 'pro-yearly',
  ),
];

void main() {
  late VaultController v;
  late SubStore store;
  late DateTime now;
  late List<http.Request> sent;
  late http.Response Function(http.Request) server;

  final exp = DateTime(2027, 1, 12).millisecondsSinceEpoch;
  Map<String, Object?> okStatus() => {
    'active': true,
    'tier': 'aiplus',
    'plan': 'duitful_ai',
    'expiresAt': exp,
    'periodKey': '2026-12',
    'text': {'used': 60, 'limit': 1000},
    'scan': {'used': 3, 'limit': 100},
    'devicesCount': 1,
  };

  AiPlusController make({bool ios = false}) => AiPlusController(
    vault: v,
    store: store,
    api: AiPlusApi(
      client: MockClient((r) async {
        sent.add(r);
        return server(r);
      }),
    ),
    ios: ios,
    account: () => 'acct-1',
    clock: () => now,
    verifyTimeout: const Duration(milliseconds: 300),
  );

  setUp(() async {
    now = DateTime(2026, 12, 12, 10);
    store = SubStore()..sells = _play;
    sent = [];
    server = (r) => http.Response(
      jsonEncode({
        'ok': true,
        'subToken': 'tok-1',
        'slotId': 'slot-1',
        'status': okStatus(),
      }),
      200,
    );
    v = VaultController(
      store: MemoryLocalStore(),
      derive: fastDerive,
      clock: () => now,
      random: Random(4),
    );
    await v.boot();
    await v.setup('1357', '1357');
  });

  test('prices: the loyalty offer only for Pro owners', () {
    expect(aiPriceLabel('monthly', proOwner: false), 'RM 4.90/month');
    expect(aiPriceLabel('yearly', proOwner: true), 'RM 35/year');
    expect(pickPlayOffer(_play, 'monthly', proOwner: false)!.offerId, '');
    expect(
      pickPlayOffer(_play, 'yearly', proOwner: true)!.offerId,
      'pro-yearly',
    );
    expect(
      pickPlayOffer(_play.sublist(0, 2), 'yearly', proOwner: true)!.basePlan,
      'yearly',
    );
  });

  test('buying: verify-sub, token saved, status merged, finished', () async {
    final ai = make();
    store.answer = (o) => [
      StorePurchase(sku: o.sku, id: 'GPA.1', token: 'pt-1'),
    ];
    final r = await ai.buy('yearly');
    expect(r.ok, isTrue);
    expect(store.ordered.single.basePlan, 'yearly');
    final body = jsonDecode(sent.single.body) as Map;
    expect(sent.single.url.query, 'op=verify-sub');
    expect(body['platform'], 'android');
    expect(body['purchaseToken'], 'pt-1');
    expect(body['accountToken'], 'acct-1');
    final sub = v.state.raw['aiSub'] as Map;
    expect(sub['subToken'], 'tok-1');
    expect(sub['lastTxId'], 'pt-1');
    expect(v.state.raw['pro'], isNot(true));
    expect(kiraTier(v.state.raw, now), KiraTier.aiplus);
    expect(kiraQuota(v.state.raw, now)!.left, 940);
    expect(store.finished, ['GPA.1']);
  });

  test('Play: a passing failure is never acknowledged', () async {
    final ai = make();
    server = (_) =>
        http.Response('{"ok":false,"error":"play-verify-http-503"}', 503);
    store.answer = (o) => [
      StorePurchase(sku: o.sku, id: 'GPA.2', token: 'pt-2'),
    ];
    final r = await ai.buy('monthly');
    expect(r.ok, isFalse);
    expect(r.message, contains("Couldn't reach the store"));
    expect(store.finished, isEmpty);
    expect(ai.lastError, 'play-verify-http-503');
  });

  test('iPhone: finished even after a failure; ended turns AI+ off', () async {
    final ai = make(ios: true);
    v.state.raw['aiSub'] = {'active': true, 'expiresAt': exp};
    server = (_) => http.Response('{"ok":false,"error":"sub-expired"}', 400);
    await ai.handle(
      const StorePurchase(sku: kAiIosMonthly, id: '200', jws: 'a.b.c'),
    );
    expect(store.finished, ['200']);
    expect((v.state.raw['aiSub'] as Map)['active'], isFalse);
    expect(jsonDecode(sent.single.body)['signedTransactionInfo'], 'a.b.c');
  });

  test('a re-report already checked is not sent again', () async {
    final ai = make();
    const p = StorePurchase(
      sku: kAiAndroidSku,
      id: 'GPA.3',
      token: 'pt-3',
      acknowledged: true,
    );
    await ai.handle(p);
    expect(sent, hasLength(1));
    await ai.handle(p);
    expect(sent, hasLength(1));
    expect(store.finished, ['GPA.3', 'GPA.3']);
    now = now.add(const Duration(hours: 13));
    await ai.handle(p);
    expect(sent, hasLength(2));
    await ai.handle(p, restoring: true);
    expect(sent, hasLength(3));
  });

  test('status: auth headers and the monthly figures', () async {
    v.state.raw['aiSub'] = {
      'active': true,
      'expiresAt': exp,
      'subToken': 'tok-9',
    };
    server = (_) => http.Response(jsonEncode({'status': okStatus()}), 200);
    final ai = make();
    await ai.fetchStatus();
    expect(sent.single.headers['Authorization'], 'Bearer tok-9');
    expect((v.state.raw['aiSub'] as Map)['textUsed'], 60);
  });

  testWidgets('the sheet shows store prices and the loyalty note', (t) async {
    v.state.raw['pro'] = true;
    final ai = make();
    await t.runAsync(ai.loadOffers);
    await t.pumpWidget(
      MaterialApp(
        theme: buildDuitfulTheme(Brightness.light),
        home: Scaffold(body: AiPlusSheet(ai: ai)),
      ),
    );
    expect(find.byKey(const Key('ai-plus-loyalty')), findsOneWidget);
    expect(find.text('RM 3.90/month'), findsOneWidget);
    expect(find.text('RM 35.00/year'), findsOneWidget);
  });

  testWidgets('both store links and the renewal line; iPhone names no other '
      'platform', (t) async {
    final opened = <String>[];
    final was = linkOpener;
    linkOpener = (u) async {
      opened.add('$u');
      return true;
    };
    addTearDown(() => linkOpener = was);
    v.state.raw['pro'] = true;
    t.view.physicalSize = const Size(1206, 3600);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    await t.pumpWidget(
      MaterialApp(
        theme: buildDuitfulTheme(Brightness.light),
        home: Scaffold(body: AiPlusSheet(ai: make(ios: true))),
      ),
    );
    await t.tap(find.byKey(const Key('ai-plus-terms')));
    await t.tap(find.byKey(const Key('ai-plus-privacy')));
    expect(opened, [
      'https://duitful.app/terms/',
      'https://duitful.app/privacy/',
    ]);
    expect(find.textContaining('Apple Account settings'), findsOneWidget);
    expect(find.textContaining('Android'), findsNothing);
    expect(find.textContaining('Google Play'), findsNothing);
    // One App Store price, also for a Pro owner.
    expect(find.text('RM 4.90/month'), findsOneWidget);
    expect(find.textContaining('loyalty'), findsNothing);
  });
}
