// The phone's own AI (web script.js / ocr.js / capture.js / voice.js /
// statement.js / tax.js / recap.js): it only labels. It never sets an
// amount, a name counts only if the text says it, a category only if the
// app has it. Made-up shops and figures only.
import 'package:duitful/ai/device_ai.dart';
import 'package:duitful/ai/device_ai_ui.dart';
import 'package:duitful/capture/capture_ai.dart';
import 'package:duitful/capture/capture_queue.dart';
import 'package:duitful/data/reports.dart';
import 'package:duitful/data/state.dart';
import 'package:duitful/home/home_edit_sheet.dart';
import 'package:duitful/home/home_layout.dart';
import 'package:duitful/pro/recap_ai.dart';
import 'package:duitful/scan/receipt_device_ai.dart';
import 'package:duitful/scan/receipt_extract.dart';
import 'package:duitful/statement/statement_device_ai.dart';
import 'package:duitful/statement/statement_match.dart';
import 'package:duitful/statement/statement_parse.dart';
import 'package:duitful/tax/tax_ai.dart';
import 'package:duitful/tax/tax_vault.dart' show taxAiSource;
import 'package:duitful/tax/tax_view.dart' show taxRulesFor;
import 'package:duitful/theme/theme.dart';
import 'package:duitful/voice/voice_device_ai.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

class FakeAi implements DeviceAiKit {
  FakeAi({
    this.available = true,
    this.reason = '',
    this.receipt,
    this.alert,
    this.voice,
    this.recap = '',
    this.entities,
  });
  bool available;
  String reason;
  Json? receipt;
  Json? Function(String text, List<String> cats)? alert;
  Json? voice;
  String recap;
  Json? entities;
  final asked = <String>[];

  @override
  Future<Json?> status() async => {'available': available, 'reason': reason};
  @override
  Future<Json?> readReceipt(String text) async {
    asked.add('receipt');
    return receipt;
  }

  @override
  Future<Json?> readAlert(String text, List<String> categories) async {
    asked.add('alert:$text');
    return alert?.call(text, categories);
  }

  @override
  Future<Json?> readVoice(String text, List<String> categories) async {
    asked.add('voice:$text');
    return voice;
  }

  @override
  Future<String> writeRecap(String facts) async {
    asked.add('recap');
    return recap;
  }

  @override
  Future<Json?> extractEntities(String text) async {
    asked.add('entities');
    return entities;
  }
}

final now = DateTime(2026, 12, 10, 9);

void main() {
  setUp(() {
    aiStatus.value = '';
    aiThinking.batch = null;
  });
  tearDown(() {
    deviceAi = const NoDeviceAi();
    aiStatus.value = '';
    debugDefaultTargetPlatformOverride = null;
  });

  group('status and replies', () {
    test('on, getting ready, none; the switch gates every call', () async {
      deviceAi = FakeAi();
      expect(await refreshAiStatus(), 'on');
      deviceAi = FakeAi(available: false, reason: 'downloading');
      expect(await refreshAiStatus(), 'getting-ready');
      deviceAi = FakeAi(available: false);
      expect(await refreshAiStatus(), 'none');
      deviceAi = FakeAi();
      expect(await aiReadyKit({'aiEnabled': false}), isNull);
      expect(await aiReadyKit({}), isNotNull);
      expect(aiStatusText({'aiEnabled': false}), 'Off · Duitful uses its rules.');
      expect(aiStatusText({}), 'On · runs on this phone');
    });

    test('Android JSON in a fence and iOS fields read the same', () {
      final a = parseAiReceiptReply({
        'json': '```json\n{"total": 12.3, "merchant": " Kedai Contoh ",'
            ' "date": "2026-12-01", "currency": "myr"}\n```',
      })!;
      expect(a.total, 12.3);
      expect(a.merchant, 'Kedai Contoh');
      expect(a.currency, 'MYR');
      final b = parseAiReceiptReply({'total': -4, 'date': '1/12/2026'})!;
      expect(b.total, isNull);
      expect(b.date, '');
      expect(parseAiReceiptReply({'json': 'no idea'}), isNull);
      final al = parseAiAlertReply({
        'json': '{"direction":"SPEND","counterparty":"Kedai","category":"Food",'
            '"is_promo_or_security":"true"}',
      })!;
      expect((al.direction, al.promo), ('spend', true));
      expect(parseAiVoiceReply({'direction': 'move'})!.direction, '');
    });

    test('names must be in the text, categories in the list', () {
      expect(aiNameInText('Kedai Contoh', 'paid KEDAI CONTOH rm5'), 'Kedai Contoh');
      expect(aiNameInText('Invented Shop', 'paid KEDAI CONTOH rm5'), '');
      expect(aiCategoryIn('food', ['Food', 'Transport']), 'Food');
      expect(aiCategoryIn('Luxury', ['Food']), '');
    });
  });

  group('receipts', () {
    const text = 'KEDAI CONTOH SDN BHD\nTeh ais 3.50\nNasi 8.80\nRM 12.30';
    ReceiptRead read() => receiptExtract(text, today: '2026-12-10');

    test('a total only if printed; a shop only if in the text', () {
      final r = read();
      final unsure = ReceiptRead(
        TotalChoice(
          value: null,
          confidence: Confidence.low,
          agree: const [],
          source: null,
          candidates: r.total.candidates,
        ),
        const ReadField('', Confidence.low),
        const ReadField('', Confidence.low),
        r.category,
        r.items,
      );
      final made = receiptMergeDevice(
        unsure,
        const AiReceipt(total: 99.99, merchant: 'Invented Mart'),
        null,
        text,
        now,
      );
      expect(made, isNull);
      final ok = receiptMergeDevice(
        unsure,
        const AiReceipt(total: 12.3, merchant: 'Kedai Contoh', date: '2026-12-08'),
        null,
        text,
        now,
      )!;
      expect(ok.total.value, 12.3);
      expect(ok.total.confidence, Confidence.medium);
      expect(ok.vendor.value, 'Kedai Contoh');
      expect(ok.date.value, '2026-12-08');
      // The entity reader gives a date with a day, within two years.
      final ent = receiptMergeDevice(unsure, null, {
        'dates': [
          {'hasDay': false, 'timestamp': DateTime(2026, 12, 1).millisecondsSinceEpoch},
          {'hasDay': true, 'timestamp': DateTime(2026, 12, 7).millisecondsSinceEpoch},
        ],
      }, text, now)!;
      expect(ent.date.value, '2026-12-07');
    });

    test('asks only when unsure and the AI is on', () async {
      final fake = FakeAi(receipt: {'total': 12.3});
      deviceAi = fake;
      final r = read();
      final sure = ReceiptRead(
        TotalChoice(
          value: 12.3,
          confidence: Confidence.high,
          agree: const [],
          source: null,
          candidates: r.total.candidates,
        ),
        const ReadField('Kedai', Confidence.high),
        const ReadField('2026-12-01', Confidence.high),
        r.category,
        r.items,
      );
      expect(await receiptDeviceCheck({}, sure, text, now), isNull);
      expect(fake.asked, isEmpty);
      await receiptDeviceCheck({'aiEnabled': false}, r, text, now);
      expect(fake.asked, isNot(contains('receipt')));
    });
  });

  group('bank alerts', () {
    const pkg = 'com.mbb.malaysia.android';
    CaptureBook book(Json st) {
      var n = 0;
      return CaptureBook(st, now: () => now, newId: () => 'id${++n}');
    }

    test('the AI labels; the amount is the alert\'s own figure', () {
      final st = <String, dynamic>{'pendingTxns': <Map<String, dynamic>>[]};
      final b = book(st);
      final d = (
        pkg: pkg,
        title: '',
        text: 'Notice: RM 23.50 at KEDAI CONTOH today.',
        postedAt: now.millisecondsSinceEpoch,
      );
      expect(captureAiAskable(d), isTrue);
      expect(
        b.queueFromAi(d, const AiAlert('spend', 'Kedai Contoh', 'food', false), ['Food']),
        isTrue,
      );
      final p = b.pending.single;
      expect(p['amount'], 23.5);
      expect(p['merchant'], 'Kedai Contoh');
      expect(p['category'], 'Food');
      expect(p['ai'], isTrue);
      // The same again within two minutes is a repeat.
      expect(
        b.queueFromAi(d, const AiAlert('spend', '', '', false), ['Food']),
        isFalse,
      );
      // Promo, ignore and an invented name.
      final st2 = <String, dynamic>{'pendingTxns': <Map<String, dynamic>>[]};
      final b2 = book(st2);
      expect(b2.queueFromAi(d, const AiAlert('spend', '', '', true), []), isFalse);
      expect(b2.queueFromAi(d, const AiAlert('ignore', '', '', false), []), isFalse);
      expect(b2.queueFromAi(d, const AiAlert('income', 'Someone Else', '', false), []), isTrue);
      expect(b2.pending.single['kind'], 'income');
      expect(b2.pending.single['sender'], '');
    });

    test('two figures: never asked; the entity reader needs one', () {
      const two = 'Paid RM 23.50, balance RM 100.00 at KEDAI.';
      expect(
        captureAiAskable((pkg: pkg, title: '', text: two, postedAt: 0)),
        isFalse,
      );
      expect(
        entityDebitAmount('You paid 23.50 to a shop', null, const []),
        isNull,
      );
      final st = <String, dynamic>{'pendingTxns': <Map<String, dynamic>>[]};
      final b = book(st);
      final d = (pkg: pkg, title: '', text: 'You paid 23.50 to a shop', postedAt: 0);
      expect(captureEntityAskable(d), isTrue);
      expect(
        b.queueFromEntities(d, [
          {'text': 'RM23.50', 'currency': 'RM'},
        ]),
        isTrue,
      );
      expect(b.pending.single['amount'], 23.5);
      expect(b.pending.single['merchant'], '');
      expect(
        captureEntityAskable((pkg: pkg, title: '', text: 'You received 5.00', postedAt: 0)),
        isFalse,
      );
    });

    test('gaps: a name and a category, never over the rules', () {
      final st = <String, dynamic>{
        'pendingTxns': <Map<String, dynamic>>[
          {'id': 'p1', 'raw': 'RM 9.00 at KEDAI CONTOH', 'merchant': '', 'category': ''},
          {'id': 'p2', 'raw': 'RM 9.00 at KEDAI', 'merchant': 'Kedai', 'category': 'Food'},
        ],
      };
      final b = book(st);
      const ai = AiAlert('spend', 'Kedai Contoh', 'Transport', false);
      expect(b.fillFromAi('p1', ai, ['Transport']), isTrue);
      expect(b.byId('p1')!['merchant'], 'Kedai Contoh');
      expect(b.fillFromAi('p2', ai, ['Transport']), isFalse);
      expect(b.byId('p2')!['category'], 'Food');
    });
  });

  group('voice', () {
    test('only unsure rows; never the amount or a made-up note', () {
      final it = <String, dynamic>{
        'amount': 15.0,
        'entryKind': 'expense',
        'category': 'Others',
        'kindFrom': 'none',
        'note': 'thing',
        'raw': 'RM15 dapat dari kawan',
      };
      expect(voiceAiWants(it), isTrue);
      expect(voiceAiWants({...it, 'learned': true}), isFalse);
      expect(voiceAiWants({...it, 'category': 'Food', 'kindFrom': 'rule'}), isFalse);
      expect(
        voiceAiApply(it, const AiVoice('income', '', 'Invented'), ['Food']),
        isTrue,
      );
      expect(it['entryKind'], 'income');
      expect(it['amount'], 15.0);
      expect(it['note'], 'thing');
      expect(it['ai'], isTrue);
    });

    test('runs through the kit and stops when the box changes', () async {
      final fake = FakeAi(voice: {'direction': 'spend', 'category': 'Food', 'note': 'kopi'});
      deviceAi = fake;
      final items = [
        <String, dynamic>{
          'amount': 4.0,
          'entryKind': 'expense',
          'category': 'Others',
          'kindFrom': 'none',
          'note': 'Something',
          'raw': 'RM4 kopi',
        },
      ];
      final n = await voiceDeviceLabel({}, items, ['Food'], still: () => true, onRow: () {});
      expect(n, 1);
      expect(items.first['category'], 'Food');
      expect(items.first['note'], 'Kopi');
      items.first['ai'] = false;
      items.first['category'] = 'Others';
      expect(
        await voiceDeviceLabel({}, items, ['Food'], still: () => false, onRow: () {}),
        0,
      );
    });
  });

  test('statement rows: a listed category, the line\'s own words', () async {
    deviceAi = FakeAi(
      alert: (t, c) => {'category': 'Food', 'counterparty': 'Kedai Contoh'},
    );
    StmtItem item(String id, String desc, {bool userCat = false}) {
      final it = StmtItem(
        id: id,
        row: StmtRow(
          date: '2026-12-01',
          desc: desc,
          payee: desc,
          amount: 5,
          dir: 'debit',
          page: 1,
        ),
        date: '2026-12-01',
        payee: desc,
        amount: 5,
        kind: 'spend',
        label: '',
        category: '',
        note: '',
        dup: false,
        flagged: false,
        debtId: '',
        billId: '',
        billName: '',
        billPlanned: null,
        autoMatched: '',
        on: true,
      );
      it.userCat = userCat;
      return it;
    }

    final a = item('a', 'POS KEDAI CONTOH 0001');
    final b = item('b', 'POS KEDAI CONTOH 0002', userCat: true);
    final seen = <String>[];
    await stmtDeviceSuggest(
      {},
      [a, b],
      alive: () => true,
      onAnswer: (it) => seen.add(it.id),
    );
    expect(a.category, 'Food');
    expect(a.payee, 'Kedai Contoh');
    expect(a.ai, isTrue);
    expect(b.category, '');
    expect(seen, ['a']);
    expect(aiThinking.batch, isNull);
    // iPhone has no alert reader.
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    final c = item('c', 'POS KEDAI CONTOH 0003');
    await stmtDeviceSuggest({}, [c], alive: () => true, onAnswer: (_) {});
    debugDefaultTargetPlatformOverride = null;
    expect(c.category, '');
  });

  test('tax relief: listed names only, cached without "cloud"', () async {
    final st = DuitfulState.coerce({
      'dailyExpenses': [
        {
          'id': 'e1',
          'date': '2026-11-02',
          'amount': 88,
          'kind': 'expense',
          'category': 'Others',
          'note': 'Kedai contoh ubat',
        },
      ],
      'tax': <String, dynamic>{'enabled': true},
    }, now: now).raw;
    final rules = taxRulesFor(st);
    deviceAi = FakeAi(alert: (t, names) => {'category': names.first});
    expect(taxAiDeviceOn(rules, st), isFalse); // status not known yet
    await refreshAiStatus();
    expect(taxAiDeviceOn(rules, st), isTrue);
    final found = await taxAiDeviceRun(st, rules, now, save: () {});
    expect(found, 1);
    final hit = ((st['tax'] as Map)['aiMatch'] as Map)['e1'] as Map;
    expect(hit['r'], isNotEmpty);
    expect(hit.containsKey('s'), isFalse);
    expect(taxAiSource(st, {'id': 'e1'}), '');
    expect(taxAiDeviceOn(rules, {...st, 'aiEnabled': false}), isFalse);
  });

  test('recap: English, every number from the facts, asked once', () async {
    final st = DuitfulState.coerce({
      'dailyExpenses': [
        {'id': 'x', 'date': '2026-12-02', 'amount': 40, 'kind': 'expense', 'category': 'Food', 'note': 'a'},
      ],
    }, now: now).raw;
    final f = recapFacts(st, '2026-12-10')!;
    final fake = FakeAi(recap: 'You spent RM 999.00 so far.');
    deviceAi = fake;
    recapDeviceCache.clear();
    expect(await recapAskDevice(st, f), '');
    expect(await recapAskDevice(st, f), '');
    expect(fake.asked.where((x) => x == 'recap').length, 1);
  });

  group('widgets', () {
    Widget host(Widget child) => MaterialApp(
      theme: buildDuitfulTheme(Brightness.light),
      home: Scaffold(body: AiThinkingLayer(child: Center(child: child))),
    );

    testWidgets('the badge shows only while on and allowed', (tester) async {
      final st = <String, dynamic>{};
      await tester.pumpWidget(host(AiBadge(st: st)));
      expect(find.byKey(const Key('ai-badge')), findsNothing);
      aiStatus.value = 'on';
      await tester.pump();
      expect(find.byKey(const Key('ai-badge')), findsOneWidget);
      st['aiEnabled'] = false;
      aiStatus.poke();
      await tester.pump();
      expect(find.byKey(const Key('ai-badge')), findsNothing);
      st['aiEnabled'] = true;
      aiStatus.poke();
      await tester.pump();
      await tester.tap(find.byKey(const Key('ai-badge')));
      await tester.pumpAndSettle();
      expect(find.text('What on-device AI does'), findsOneWidget);
      expect(find.byKey(const Key('ai-info-alerts')), findsOneWidget);
      expect(find.text('Model: Gemini Nano'), findsOneWidget);
    });

    testWidgets('iPhone lists only what its model does', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      aiStatus.value = 'on';
      await tester.pumpWidget(host(AiSettingsCard(st: {}, save: () async {})));
      expect(find.text('Helps with receipts and your monthly recap.'), findsOneWidget);
      await tester.tap(find.byKey(const Key('ai-info-open')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('ai-info-alerts')), findsNothing);
      expect(find.byKey(const Key('ai-info-voice')), findsOneWidget);
      debugDefaultTargetPlatformOverride = null;
    });

    testWidgets('the switch saves; the hello shows once', (tester) async {
      final st = <String, dynamic>{};
      var saved = 0;
      aiStatus.value = 'on';
      await tester.pumpWidget(
        host(
          Column(
            children: [
              AiSettingsCard(st: st, save: () async => saved++),
              AiIntroCard(st: st, today: '2026-12-10', save: () => saved++),
            ],
          ),
        ),
      );
      await tester.pump();
      expect(find.byKey(const Key('ai-intro')), findsOneWidget);
      expect(st['aiIntroShownOn'], '2026-12-10');
      await tester.tap(find.byKey(const Key('ai-intro-close')));
      await tester.pump();
      expect(find.byKey(const Key('ai-intro')), findsNothing);
      expect(st['aiIntroSeen'], isTrue);
      await tester.tap(find.byKey(const Key('pref-ai')));
      await tester.pump();
      expect(st['aiEnabled'], isFalse);
      expect(find.text('Off · Duitful uses its rules.'), findsOneWidget);
      expect(saved, greaterThan(0));
    });

    testWidgets('a call you wait on shows the sheet; Hide tucks it away', (
      tester,
    ) async {
      aiStatus.value = 'on';
      await tester.pumpWidget(host(AiBadge(st: const {})));
      final done = aiThinking.run(
        () => Future<int>.delayed(const Duration(seconds: 2), () => 1),
        overlay: true,
        label: 'Reading your receipt',
      );
      await tester.pump();
      expect(find.byKey(const Key('ai-think')), findsOneWidget);
      expect(find.text('Reading your receipt'), findsOneWidget);
      await tester.tap(find.byKey(const Key('ai-think-hide')));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byKey(const Key('ai-think')), findsNothing);
      await tester.pump(const Duration(seconds: 2));
      expect(await done, 1);
      await tester.pumpAndSettle();
    });
  });

  testWidgets('Edit Home: the grip drags a card to a new place', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 3;
    tester.view.physicalSize = const Size(360 * 3, 780 * 3);
    addTearDown(tester.view.reset);
    final st = DuitfulState.empty();
    await tester.pumpWidget(
      MaterialApp(
        theme: buildDuitfulTheme(Brightness.light),
        home: Scaffold(
          body: HomeEditSheet(state: st, onChanged: () {}),
        ),
      ),
    );
    expect(homeLayoutCards(st.raw).map(homeCardKey), [
      'hero',
      'today',
      'upcoming',
      'cats',
    ]);
    final grip = find.byKey(const Key('home-edit-grip-3'));
    expect(grip, findsOneWidget);
    final row = tester.getSize(find.byKey(const Key('home-edit-row-cats')));
    final g = await tester.startGesture(tester.getCenter(grip));
    await tester.pump(const Duration(milliseconds: 100));
    for (var i = 0; i < 10; i++) {
      await g.moveBy(Offset(0, -row.height * 2.2 / 10));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await g.up();
    await tester.pumpAndSettle();
    expect(homeLayoutCards(st.raw).map(homeCardKey).toList().indexOf('cats'), 1);
    expect(homeEditMove(st.raw, 0, 0), isNull);
  });
}
