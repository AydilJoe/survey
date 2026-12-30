// The iPhone build leaves out Kira AI+, the usage counts and Google Drive
// (data/offered.dart), so its App Store privacy label stays as it was. These
// walk the screens on iPhone with a vault that has everything switched on (a
// backup restored from Android) and look at every word shown.
import 'dart:convert';
import 'dart:io';

import 'package:duitful/ai/device_ai_ui.dart' show openAiInfo;
import 'package:duitful/backup/cloud_backup.dart';
import 'package:duitful/data/offered.dart';
import 'package:duitful/data/sample.dart';
import 'package:duitful/data/state.dart';
import 'package:duitful/data/tier.dart';
import 'package:duitful/data/vault.dart';
import 'package:duitful/i18n.dart';
import 'package:duitful/main.dart';
import 'package:duitful/onboarding/setup_core.dart';
import 'package:duitful/onboarding/welcome2_sheet.dart';
import 'package:duitful/pro/ai_cloud.dart';
import 'package:duitful/pro/ai_cloud_ui.dart';
import 'package:duitful/pro/ai_plus.dart';
import 'package:duitful/pro/cat_pick.dart';
import 'package:duitful/pro/pro.dart';
import 'package:duitful/pro/paywall_sheet.dart';
import 'package:duitful/pro/pro_store.dart';
import 'package:duitful/share/shared_in.dart';
import 'package:duitful/theme/theme.dart';
import 'package:duitful/voice/voice_sheet.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';

import 'cloud_backup_test.dart' show FakeCloud;
import 'pro_test.dart' show FakeStore;

final _now = DateTime(2026, 12, 10, 9);
final _ms = _now.millisecondsSinceEpoch;

/// What must not show on iPhone, in any of the app's languages.
final _banned = RegExp(
  r'AI\+|Gemini|\(cloud\)|Google|usage counts|kiraan penggunaan|使用次数',
  caseSensitive: false,
);

/// An AI+ subscriber's vault: subscribed, switched on, every kind agreed to,
/// with answers Kira AI+ already gave.
DuitfulState _subscriber() {
  final st = sampleState(_now);
  st.raw
    ..['aiPlusEnabled'] = true
    ..['aiPlusDisclosureSeen'] = true
    ..['aiPlusPreviewedKinds'] = {
      for (final k in ['text', 'photo', 'chat', 'live', 'category', 'recap'])
        k: true,
    }
    ..['aiSub'] = {
      'active': true,
      'subToken': 'tok',
      'tier': 'aiplus',
      'expiresAt': _ms + 86400000 * 20,
      'textUsed': 10,
      'textLimit': 1000,
      'periodKey': '2026-12',
    }
    ..['catPick'] = {
      catPickKey('Kedai Ali'): {'c': 'Food', 'w': ''},
    };
  return st;
}

DuitfulState _tiered(String tier) {
  if (tier == 'aiplus') return _subscriber();
  final st = sampleState(_now);
  if (tier == 'pro') st.raw['pro'] = true;
  if (tier == 'trial') st.raw['proTrialStartedAt'] = _ms - 86400000;
  return st;
}

/// Every string in the tree, the tabs out of sight and the labels read aloud
/// included.
Set<String> _words(WidgetTester t) => {
  for (final w in t.allWidgets) ...[
    if (w is RichText) w.text.toPlainText(),
    if (w is EditableText) w.controller.text,
    if (w is Semantics) ...[
      ?w.properties.label,
      ?w.properties.hint,
      ?w.properties.value,
    ],
    if (w is Tooltip) ?w.message,
  ],
};

void _clean(WidgetTester t, String where) {
  final hits = _words(t).where(_banned.hasMatch).toList();
  expect(hits, isEmpty, reason: 'on iPhone, $where');
}

Future<void> _tap(WidgetTester t, String key) async {
  final f = find.byKey(Key(key)).first;
  await t.ensureVisible(f);
  await t.tap(f);
  await t.pumpAndSettle();
}

void _phone(WidgetTester t, {double height = 780}) {
  t.view.devicePixelRatio = 2;
  t.view.physicalSize = Size(390 * 2, height * 2);
  addTearDown(t.view.reset);
}

/// [body] as on iPhone; the override is put back before the test's own check.
Future<void> _onIphone(Future<void> Function() body) async {
  debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
  // Settings' backup switches sit on their card's colour, which debug builds
  // point out (the ripple hides); not what these tests are about.
  final report = FlutterError.onError;
  FlutterError.onError = (d) {
    if (!'${d.exception}'.contains('ink splashes may be')) report?.call(d);
  };
  try {
    await body();
  } finally {
    FlutterError.onError = report;
    debugDefaultTargetPlatformOverride = null;
  }
}

ProController _pro(VaultController v) =>
    ProController(vault: v, store: FakeStore(), ios: true);

Future<BuildContext> _page(WidgetTester t) async {
  late BuildContext ctx;
  await t.pumpWidget(
    MaterialApp(
      key: UniqueKey(),
      theme: buildDuitfulTheme(Brightness.light),
      home: Scaffold(
        body: Builder(
          builder: (c) {
            ctx = c;
            return const SizedBox.expand();
          },
        ),
      ),
    ),
  );
  return ctx;
}

void main() {
  tearDown(() async {
    proHub = null;
    await setAppLanguage('en');
  });

  test('Android offers everything; iPhone none of the three', () {
    expect(defaultTargetPlatform, TargetPlatform.android);
    expect(
      [aiPlusOffered, usageCountsOffered, googleDriveOffered],
      [true, true, true],
    );
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    expect(
      [aiPlusOffered, usageCountsOffered, googleDriveOffered],
      [false, false, false],
    );
    debugDefaultTargetPlatformOverride = null;
  });

  test('a subscriber keeps the Pro part, and nothing may be sent', () {
    final raw = _subscriber().raw;
    expect(kiraTier(raw, _now), KiraTier.aiplus);
    expect(aiCloudAllowed(raw, _ms), isTrue);
    expect(kiraQuota(raw, _now), isNotNull);
    expect(catPickFor(raw, 'Kedai Ali'), isNotNull);
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    expect(kiraTier(raw, _now), KiraTier.proTaste);
    expect(isPro(raw, _ms), isTrue);
    expect(aiCloudAllowed(raw, _ms), isFalse);
    expect(kiraQuota(raw, _now), isNull);
    expect(catPickFor(raw, 'Kedai Ali'), isNull);
    // Its record stays, for the day AI+ comes to iPhone.
    expect((raw['aiSub'] as Map)['subToken'], 'tok');
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('a cloud call on iPhone never leaves the phone', (t) async {
    var calls = 0;
    final api = AiPlusApi(
      client: MockClient((_) async {
        calls++;
        return http.Response('{}', 200);
      }),
    );
    Future<void> run(BuildContext ctx) => aiCloudRun(
      ctx,
      state: _subscriber(),
      api: api,
      task: 'kira-ask',
      input: {'question': 'hi', 'summary': 'x'},
      now: _now,
      save: () {},
      check: (o, _) => null,
    );
    await _onIphone(() async => run(await _page(t)));
    expect(calls, 0);
  });

  for (final lang in ['en', 'ms', 'zh']) {
    for (final tier in ['free', 'trial', 'pro', 'aiplus']) {
      testWidgets('no AI+, Google or usage counts on $tier in $lang', (
        t,
      ) async {
        await _onIphone(() async {
          _phone(t, height: 4000);
          await t.runAsync(() => setAppLanguage(lang));
          final v = VaultController.unlocked(_tiered(tier));
          proHub = _pro(v);
          v.cloud = CloudBackup(vault: v, transports: [FakeCloud('icloud')]);
          await t.pumpWidget(DuitfulApp(vault: v, now: _now));
          await t.pumpAndSettle();
          _clean(t, 'Home and the tabs');
          for (final page in ['settings', 'reports', 'tax']) {
            await _tap(t, 'btn-menu');
            _clean(t, 'the menu');
            await _tap(t, 'menu-$page');
            _clean(t, page);
            final nav = t.state<NavigatorState>(find.byType(Navigator).first);
            nav.popUntil((r) => r.isFirst);
            await t.pumpAndSettle();
          }
          await _tap(t, 'btn-menu');
          await _tap(t, 'menu-kira-hub');
          expect(find.byKey(const Key('hub-doc-statement')), findsOneWidget);
          for (final k in ['loan', 'transfer', 'bnpl', 'fund']) {
            expect(find.byKey(Key('hub-doc-$k')), findsNothing);
          }
          _clean(t, 'Kira & Docs');
          await t.pump(const Duration(seconds: 9));
          await t.pumpWidget(const SizedBox());
        });
      });
    }
  }

  testWidgets('the sheets name none of them either', (t) async {
    await _onIphone(() async {
      _phone(t, height: 1600);
      final st = _subscriber();
      for (final lang in ['en', 'ms', 'zh']) {
        await t.runAsync(() => setAppLanguage(lang));
        var ctx = await _page(t);
        Future<void> look(String where, Future<Object?> Function() open) async {
          open();
          await t.pumpAndSettle();
          _clean(t, '$where ($lang)');
          ctx = await _page(t);
        }

        for (final tier in ['free', 'trial', 'pro_taste']) {
          open() => showWelcome2(
            ctx,
            offer: (
              tier: tier,
              canTry: tier == 'free',
              status: welcome2Status(tier, trialDays: 9),
              aiPrice: '',
            ),
            backup: true,
            onTrial: () => true,
          );
          open();
          await t.pumpAndSettle();
          for (var i = 0; i < (tier == 'free' ? 4 : 3); i++) {
            _clean(t, 'Welcome card $i for $tier ($lang)');
            if (i == 3) {
              expect(find.byKey(const Key('welcome2-trial')), findsOneWidget);
              await _tap(t, 'welcome2-trial');
              _clean(t, 'Welcome after the trial starts ($lang)');
            }
            await _tap(t, 'welcome2-next');
          }
          ctx = await _page(t);
        }
        await look('on-device AI', () => openAiInfo(ctx, st: st.raw));
        await look(
          'shared photos',
          () => showSharedInSheet(ctx, 1, cloud: aiCloudAllowed(st.raw, _ms)),
        );
        await look(
          'the voice sheet',
          () => showVoiceSheet(ctx, state: st, now: _now, tier: st.tier(_now)),
        );
        proHub = _pro(VaultController.unlocked(_tiered('free')));
        await look(
          'the paywall',
          () => openPaywall(ctx, PaywallFeature.cloudBackup),
        );
      }
    });
  });

  testWidgets('the setup offers Pro only, and its trial still starts', (
    t,
  ) async {
    await _onIphone(() async {
      _phone(t);
      final st = DuitfulState.empty()..raw['onboard'] = emptyOnboard();
      (st.raw['onboard'] as Map)['step'] = 'kira';
      (st.raw['split'] as Map)['me'] = 'Ali';
      final v = VaultController.unlocked(st);
      await t.pumpWidget(DuitfulApp(vault: v, now: _now));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('setup-title-kira')), findsOneWidget);
      expect(
        find.text('Free stays free. These come with Pro.'),
        findsOneWidget,
      );
      expect(find.byKey(const Key('setup-kira-ai')), findsNothing);
      _clean(t, 'the setup');
      await _tap(t, 'setup-kira-trial');
      expect(isPro(st.raw, _ms), isTrue);
      await t.pump(const Duration(seconds: 9));
      await t.pumpWidget(const SizedBox());
    });
  });

  test("the iPhone's permission messages match", () {
    final plist = File('ios/Runner/Info.plist').readAsStringSync();
    final texts = RegExp(r'UsageDescription</key>\s*<string>([^<]*)')
        .allMatches(plist)
        .map((m) => m[1]!)
        .toList();
    expect(texts, hasLength(6));
    for (final s in texts) {
      expect(s, kIosAiPlus ? anything : isNot(matches(_banned)), reason: s);
    }
    // The new lines are there in Malay and Chinese too.
    for (final lang in ['ms', 'zh']) {
      final table =
          jsonDecode(File('assets/i18n/$lang.json').readAsStringSync()) as Map;
      for (final k in [
        'Free stays free. These come with Pro.',
        'What Pro adds',
        'Automatic encrypted backup to iCloud',
        'Pro for {n} days. Nothing is charged, and it ends by itself.',
      ]) {
        expect(table[k], isNotNull, reason: '$lang: $k');
      }
    }
  });
}
