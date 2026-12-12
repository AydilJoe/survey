import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:duitful/data/local_store.dart';
import 'package:duitful/data/vault.dart';
import 'package:duitful/data/vault_crypto.dart';
import 'package:duitful/dates.dart';
import 'package:duitful/i18n.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, String> table(String code) =>
    (jsonDecode(File('assets/i18n/$code.json').readAsStringSync()) as Map)
        .cast<String, String>();

/// Every literal passed to tr / trn / trParts in lib/, joined the way Dart
/// joins adjacent strings.
Set<String> literalKeys() {
  const lit = r"""(?:'(?:[^'\\]|\\.)*'|"(?:[^"\\]|\\.)*")""";
  final call = RegExp(r'\b(?:tr|trParts)\(\s*((?:' + lit + r'\s*)+)');
  final plural = RegExp(
    r'\btrn\(\s*[^,]+,\s*(' + lit + r')\s*,\s*(' + lit + r')',
  );
  final piece = RegExp(lit);
  String unescape(String s) => s
      .substring(1, s.length - 1)
      .replaceAll(r"\'", "'")
      .replaceAll(r'\"', '"')
      .replaceAll(r'\n', '\n')
      .replaceAll(r'\$', r'$');
  final keys = <String>{};
  for (final f in Directory('lib').listSync(recursive: true)) {
    if (f is! File || !f.path.endsWith('.dart')) continue;
    final src = f.readAsStringSync();
    for (final m in call.allMatches(src)) {
      keys.add(
        piece.allMatches(m.group(1)!).map((p) => unescape(p.group(0)!)).join(),
      );
    }
    for (final m in plural.allMatches(src)) {
      keys
        ..add(unescape(m.group(1)!))
        ..add(unescape(m.group(2)!));
    }
  }
  return keys;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  tearDown(() => debugSetLanguage('en', const {}));

  group('the tables', () {
    test('every line the app passes to tr has Malay and Chinese', () {
      final keys = literalKeys();
      expect(keys.length, greaterThan(200));
      for (final code in ['ms', 'zh']) {
        final t = table(code);
        final missing = keys.where((k) => !t.containsKey(k)).toList()..sort();
        expect(missing, isEmpty, reason: '$code is missing rows');
      }
    });

    test(
      'the built tables carry the Flutter-only rows (rerun the builder)',
      () {
        for (final code in ['ms', 'zh']) {
          final extra = (jsonDecode(
            File('i18n/$code.json').readAsStringSync(),
          ) as Map).cast<String, String>();
          final t = table(code);
          extra.forEach((k, v) => expect(t[k], v, reason: '$code: $k'));
        }
      },
    );

    test('a translation keeps the same {placeholders}', () {
      final ph = RegExp(r'\{(\w+)\}');
      Set<String> names(String s) =>
          ph.allMatches(s).map((m) => m.group(1)!).toSet();
      for (final code in ['ms', 'zh']) {
        for (final k in literalKeys()) {
          final v = table(code)[k];
          if (v == null) continue;
          expect(names(v), names(k), reason: '$code: $k');
        }
      }
    });
  });

  group('tr', () {
    test('English is the key; a missing row shows English', () {
      debugSetLanguage('ms', {'Debts': 'Hutang', 'Spent {a}': 'Belanja {a}'});
      expect(tr('Debts'), 'Hutang');
      expect(tr('Spent {a}', {'a': 'RM 5.00'}), 'Belanja RM 5.00');
      expect(tr('Not in the table'), 'Not in the table');
    });

    test('trn picks one or other and fills n', () {
      expect(trn(1, '{n} day left', '{n} days left'), '1 day left');
      expect(trn(3, '{n} day left', '{n} days left'), '3 days left');
    });

    test('trParts splits the bold parts', () {
      debugSetLanguage('ms', {
        'About <strong>{a}</strong> to stay on track':
            'Belanja sekitar <strong>{a}</strong> supaya cukup',
      });
      expect(
        trParts('About <strong>{a}</strong> to stay on track', {'a': 'RM 9'}),
        [('Belanja sekitar ', false), ('RM 9', true), (' supaya cukup', false)],
      );
      expect(trParts('<strong>{a} over</strong> this month', {'a': 'RM 1'}), [
        ('RM 1 over', true),
        (' this month', false),
      ]);
    });

    test('the phone\'s language picks the table', () {
      expect(langForDevice('ms'), 'ms');
      expect(langForDevice('id'), 'ms');
      expect(langForDevice('zh'), 'zh');
      expect(langForDevice('fr'), 'en');
      expect(resolveLang('auto', 'zh'), 'zh');
      expect(resolveLang('en', 'zh'), 'en');
    });
  });

  test("dates follow the language, as the web's ms-MY and zh-CN", () {
    final d = DateTime(2026, 9, 3);
    expect(monthYear(d), 'September 2026');
    expect(dayMonthYear(d), '3 Sept 2026');
    expect(dayOrdinal(3), '3rd');
    debugSetLanguage('ms', const {});
    expect(monthYear(DateTime(2026, 12)), 'Disember 2026');
    expect(weekdayDayMonth(d), 'Kha, 3 Sep');
    expect(dayOrdinal(3), 'ke-3');
    debugSetLanguage('zh', const {});
    expect(monthYear(d), '2026年9月');
    expect(dayMonthYear(d), '2026年9月3日');
    expect(shortWeekday(DateTime.monday), '周一');
    expect(dayOrdinal(3), '3 号');
  });

  test(
    'Settings → Language is kept on the device and loads the table',
    () async {
      final store = MemoryLocalStore();
      VaultController make() => VaultController(
        store: store,
        derive: (p, s) => VaultKey.derive(p, s, rounds: 1000),
        clock: () => DateTime(2026, 12, 10),
        random: Random(1),
      )..deviceLanguage = () => 'en';
      final v = make();
      await v.loadTheme();
      expect(v.language, 'auto');
      expect(appLang, 'en');
      await v.setLanguage('ms');
      expect(appLang, 'ms');
      expect(tr('Debts'), table('ms')['Debts']);
      final again = make();
      await again.loadTheme();
      expect(again.language, 'ms');
      await again.setLanguage('auto');
      expect(appLang, 'en');
    },
  );
}
