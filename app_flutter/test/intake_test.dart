import 'dart:async';
import 'dart:convert';

import 'package:duitful/data/local_store.dart';
import 'package:duitful/data/sample.dart';
import 'package:duitful/data/state.dart';
import 'package:duitful/data/vault.dart';
import 'package:duitful/intake/crash_shape.dart';
import 'package:duitful/intake/feedback_sheet.dart';
import 'package:duitful/intake/intake.dart';
import 'package:duitful/intake/scrub.dart';
import 'package:duitful/main.dart';
import 'package:duitful/theme/theme.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show PlatformException;
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

/// What must never leave the phone, in any shape.
final secret = RegExp(
  r'siti|aminah|ahmad|nasi|tabung|kereta myvi|1,?234|88\.50|0123456789|siti@|7788',
  caseSensitive: false,
);

/// What was sent, without the random IDs: any digits can turn up in those.
String words(List<Map<String, dynamic>> sent) =>
    jsonEncode([for (final m in sent) {...m}..remove('id')]);

final trace = StackTrace.fromString('''
#0      parseAmount (package:duitful/money.dart:44:7)
#1      _MoneyOutSheetState._save.<anonymous closure> (package:duitful/add/money_out_sheet.dart:310)
<asynchronous suspension>
#2      Siti owes RM 1,234.00 (nasi lemak)
#3      _rootRunUnary (dart:async/zone.dart:1407:47)
''');

/// A vault with a person's own words all through it.
Json vault() => {
  ...emptyStateJson(),
  'dailyExpenses': [
    {'id': 'e1', 'note': 'Nasi lemak Kak Siti', 'amount': 88.5},
    {'id': 'e2', 'note': 'Food', 'amount': 12},
  ],
  'debts': [
    {'id': 'd1', 'name': 'Kereta Myvi', 'balance': 1234},
  ],
  'savings': [
    {'id': 's1', 'name': 'Tabung Haji', 'target': 1234},
  ],
  'wallets': [
    {'id': 'w1', 'name': 'Maybank'},
  ],
  'split': {
    'me': 'Ahmad',
    'out': [
      {
        'title': 'Makan malam',
        'people': [
          {'name': 'Siti Aminah binti Ahmad'},
        ],
      },
    ],
  },
};

void main() {
  late List<Map<String, dynamic>> sent;
  late int answer;

  Intake make(LocalStore store, {String os = ''}) => Intake(
    store: store,
    platform: 'android',
    version: '2.0.1',
    os: os,
    client: MockClient((req) async {
      sent.add(jsonDecode(req.body) as Map<String, dynamic>);
      return http.Response('{}', answer);
    }),
  );

  setUp(() {
    sent = [];
    answer = 200;
  });
  tearDown(() => intake = null);

  group('a crash report', () {
    final poisoned = <Object>[
      const FormatException('Invalid double', 'RM 1,234.00 Siti Aminah'),
      StateError('Siti owes 88.50'),
      ArgumentError.value('siti@example.com', 'Kereta Myvi'),
      Exception('nasi lemak 0123456789'),
      PlatformException(code: 'x', message: 'Tabung 7788', details: 'Siti'),
      FlutterError('Kereta Myvi was used after being disposed.'),
      'Siti 1,234',
    ];

    test('never carries the error\'s own words', () async {
      for (final e in poisoned) {
        final i = make(MemoryLocalStore());
        await i.start();
        await i.setAlways(true);
        i.record(e, trace);
        await i.flush();
        await pumpEventQueue();
      }
      expect(sent, hasLength(poisoned.length));
      expect(words(sent), isNot(matches(secret)));
    });

    test('holds only these fields', () async {
      final i = make(MemoryLocalStore(), os: '26.1');
      await i.start();
      i.screen = 'debts';
      i.record(poisoned.first, trace);
      await i.sendWaiting();
      final r = sent.single;
      expect(r.keys.toSet(), {
        'id', 'p', 'os', 'k', 'type', 'reason', 'frames', 'screen', 'v', //
      });
      expect(r['type'], 'FormatException');
      expect(r['reason'], 'bad_format');
      expect(r['screen'], 'debts');
      expect(r['id'], matches(RegExp(r'^[a-f0-9]{32}$')));
      expect(r['frames'], [
        'parseAmount (package:duitful/money.dart:44:7)',
        '_MoneyOutSheetState._save.<anonymous closure> (package:duitful/add/money_out_sheet.dart:310)',
        '_rootRunUnary (dart:async/zone.dart:1407:47)',
      ]);
    });

    test('names the usual faults', () {
      Object caught(void Function() f) {
        try {
          f();
        } catch (e) {
          return e;
        }
        return 'nothing';
      }

      String? none() => null;
      final Object text = 'x';
      expect(crashReason(caught(() => none()!.length)), 'null_check');
      expect(crashReason(caught(() => (text as int).isEven)), 'wrong_type');
      expect(crashReason(caught(() => [1][3])), 'index_range');
      expect(crashReason(caught(() => <int>[].first)), 'no_element');
      expect(crashReason(TimeoutException('x')), 'timeout');
      for (final e in poisoned) {
        expect(kCrashReasons, contains(crashReason(e)));
      }
    });

    test('a stack with no code in it is not kept', () async {
      final i = make(MemoryLocalStore());
      await i.start();
      i.record(StateError('x'), StackTrace.fromString('Siti owes RM 1,234'));
      i.record(StateError('x'), null);
      expect(i.waiting, isEmpty);
    });

    test('nothing is sent before an answer, even after a restart', () async {
      final store = MemoryLocalStore();
      final i = make(store);
      i.record(StateError('early'), trace); // before the store is read
      await i.start();
      await i.flush();
      expect(i.asking, isTrue);
      expect(sent, isEmpty);
      final again = make(store);
      await again.start();
      expect(again.asking, isTrue);
      expect(sent, isEmpty);
      expect(await store.get(kIntakeIdKey), isNull);
    });

    test('the same fault on every frame is one report, and five is the '
        'most', () async {
      final i = make(MemoryLocalStore());
      await i.start();
      for (var n = 0; n < 50; n++) {
        i.record(StateError('$n'), trace);
      }
      expect(i.waiting, hasLength(1));
      for (var n = 0; n < 9; n++) {
        i.record(
          StateError('x'),
          StackTrace.fromString('#0  f$n (package:duitful/a.dart:$n:1)'),
        );
      }
      expect(i.waiting, hasLength(kIntakeQueueCap));
    });

    test('no network is not a crash', () async {
      final i = make(MemoryLocalStore());
      await i.start();
      i.record(http.ClientException('Siti'), trace);
      i.record(TimeoutException('x'), trace);
      expect(i.waiting, isEmpty);
    });

    test('a failed send waits; Don\'t send clears it', () async {
      final i = make(MemoryLocalStore());
      await i.start();
      i.record(StateError('x'), trace);
      answer = 503;
      expect(await i.sendWaiting(), isFalse);
      expect(i.asking, isTrue);
      await i.dropWaiting();
      expect(i.asking, isFalse);
    });

    test('Always send sends the next one by itself; off forgets the '
        'ID', () async {
      final store = MemoryLocalStore();
      final i = make(store);
      await i.start();
      await i.setAlways(true);
      i.record(StateError('x'), trace);
      await pumpEventQueue();
      expect(sent.single['k'], 'crash');
      final id = sent.single['id'];
      await i.setAlways(false);
      expect(sent.last, {'id': id, 'forget': true});
      expect(await store.get(kIntakeIdKey), isNull);
      expect(i.always, isFalse);
    });

    test('the app\'s own handlers still run', () async {
      final flutterBefore = FlutterError.onError;
      final elseBefore = PlatformDispatcher.instance.onError;
      addTearDown(() {
        FlutterError.onError = flutterBefore;
        PlatformDispatcher.instance.onError = elseBefore;
      });
      var shown = 0;
      FlutterError.onError = (_) => shown++;
      PlatformDispatcher.instance.onError = null;
      final i = make(MemoryLocalStore());
      await i.start();
      watchCrashes(i);
      FlutterError.onError!(
        FlutterErrorDetails(exception: StateError('a'), stack: trace),
      );
      expect(shown, 1);
      final handled = PlatformDispatcher.instance.onError!(
        const FormatException('b'),
        trace,
      );
      expect(handled, isFalse);
      expect(i.waiting, hasLength(2));
    });
  });

  test('iOS says its version plainly', () {
    expect(iosVersion('Version 26.1 (Build 23B85)'), '26.1');
    expect(iosVersion('BP2A.250605.031'), '');
  });

  group('feedback text', () {
    test('loses amounts, numbers, contacts, names and entry text', () {
      final known = knownPrivate(vault());
      final out = scrubFeedback(
        'Bila saya masuk nasi lemak kak siti RM 88.50, app tutup. '
        'Siti Aminah owes 1,234 and AMINAH paid 1234.00. '
        'Kereta  Myvi wrong. Tabung Haji too. Call 012-345 6789 or '
        'siti@example.com, acc 5555 7788 9900, https://x.example/?a=siti',
        known: known,
      );
      expect(out, isNot(matches(secret)));
      expect(out, isNot(contains('345')));
      expect(out, contains('app tutup'));
      expect(out, contains('[amount]'));
      expect(out, contains('[private]'));
      expect(out, contains('[email]'));
    });

    test('stays readable: banks, the app\'s words, small numbers', () {
      const said =
          'Maybank alerts stopped in 2.0.1 on page 3. Food is missing in '
          'Monthly, and Debts shows 2 rows.';
      expect(scrubFeedback(said, known: knownPrivate(vault())), said);
    });

    test('a name inside a longer word is left', () {
      expect(
        scrubFeedback('Alignment is off, says Ali.', known: ['ali']),
        'Alignment is off, says [private].',
      );
    });

    test('Chinese names go too', () {
      final known = knownPrivate({
        'debts': [
          {'name': '陈大文'},
        ],
      });
      expect(scrubFeedback('我欠陈大文的钱', known: known), '我欠[private]的钱');
    });

    test('every name in the sample vault is found', () {
      final s = sampleState(DateTime(2026, 12, 10));
      final known = knownPrivate(s.raw);
      for (final d in (s.raw['debts'] as List).cast<Json>()) {
        final name = '${d['name']}';
        final out = scrubFeedback('Problem with $name today', known: known);
        // The app's own words may stand; anything else is gone.
        expect(
          out == 'Problem with [private] today' ||
              !known.contains(name.toLowerCase()),
          isTrue,
          reason: '$name -> $out',
        );
      }
    });
  });

  group('on screen', () {
    Future<void> tall(WidgetTester tester) async {
      tester.view.devicePixelRatio = 3;
      tester.view.physicalSize = const Size(320 * 3, 2400 * 3);
      addTearDown(tester.view.reset);
    }

    testWidgets('Home asks, shows what goes, and sends it', (tester) async {
      await tall(tester);
      final i = intake = make(MemoryLocalStore());
      await i.start();
      final day = DateTime(2026, 12, 10, 9);
      final v = VaultController.unlocked(sampleState(day));
      await tester.pumpWidget(
        DuitfulApp(vault: v, now: day, themeMode: ThemeMode.light),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('crash-notice')), findsNothing);
      i.record(const FormatException('bad', 'Siti RM 1,234'), trace);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('crash-notice')), findsOneWidget);
      await tester.tap(find.byKey(const Key('crash-see')));
      await tester.pumpAndSettle();
      expect(find.textContaining('FormatException'), findsOneWidget);
      expect(find.textContaining('Screen: home'), findsOneWidget);
      expect(find.textContaining('Siti'), findsNothing);
      expect(sent, isEmpty);
      await tester.tap(find.byKey(const Key('crash-send')));
      await tester.pumpAndSettle();
      expect(sent, hasLength(1));
      expect(find.byKey(const Key('crash-notice')), findsNothing);
    });

    testWidgets('the feedback sheet sends exactly what it shows', (
      tester,
    ) async {
      await tall(tester);
      final i = make(MemoryLocalStore());
      await i.start();
      bool? result;
      await tester.pumpWidget(
        MaterialApp(
          theme: buildDuitfulTheme(Brightness.light),
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () async => result = await showFeedbackSheet(
                  context,
                  intake: i,
                  state: vault(),
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('feedback-send')));
      await tester.pumpAndSettle();
      expect(sent, isEmpty, reason: 'nothing written yet');

      await tester.enterText(
        find.byKey(const Key('feedback-text')),
        'Siti Aminah split of RM 88.50 will not save',
      );
      await tester.pumpAndSettle();
      final shown = tester
          .widget<Text>(find.byKey(const Key('feedback-clean')))
          .data;
      expect(shown, '[private] split of [amount] will not save');

      answer = 503;
      await tester.tap(find.byKey(const Key('feedback-send')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('feedback-failed')), findsOneWidget);
      answer = 200;
      await tester.tap(find.byKey(const Key('feedback-send')));
      await tester.pumpAndSettle();
      expect(result, isTrue);
      expect(sent.last['text'], shown);
      expect(sent.last.keys.toSet(), {'id', 'p', 'v', 'k', 'topic', 'text'});
      expect(words(sent), isNot(matches(secret)));
      expect(sent.first['id'], isNot(sent.last['id']));
    });
  });
}
