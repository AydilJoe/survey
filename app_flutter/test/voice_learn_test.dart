// Kira learns, against voice.js: fixtures/voice_learn_golden.json is what
// app/voice.js returns for a synthetic vault (tool/voice/golden_learn.mjs).
import 'dart:convert';
import 'dart:io';

import 'package:duitful/voice/voice_learn.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final g = jsonDecode(
    File('test/fixtures/voice_learn_golden.json').readAsStringSync(),
  ) as Map<String, dynamic>;
  final state = g['state'] as Map<String, dynamic>;

  for (final o in (g['out'] as List).cast<Map<String, dynamic>>()) {
    test('"${o['s']}"', () {
      final items = parseVoiceItems(o['s'] as String, state);
      expect(jsonDecode(jsonEncode(items)), o['items']);
    });
  }

  test('voiceRemember keeps fixes, keyed by the note without figures', () {
    final st = <String, dynamic>{
      'voiceLearn': jsonDecode(jsonEncode(state['voiceLearn'])),
    };
    voiceRemember(
      {
        'userKind': 'income',
        'entryKind': 'income',
        'note': 'Duit raya 2026',
        'category': 'Income',
      },
      st,
      nowMs: 1000,
    );
    voiceRemember(
      {
        'userCat': true,
        'entryKind': 'expense',
        'note': 'Petty cash',
        'category': '',
      },
      st,
      nowMs: 1000,
    );
    voiceRemember({'entryKind': 'expense', 'note': 'ignored'}, st, nowMs: 1);
    final learn = st['voiceLearn'] as Map;
    for (final v in learn.values) {
      if (v['at'] == 1000) v['at'] = 'now';
    }
    expect(jsonDecode(jsonEncode(learn)), g['remembered']);
  });

  test('the oldest fixes go past 200', () {
    final st = <String, dynamic>{};
    for (var i = 0; i < 205; i++) {
      voiceRemember(
        {
          'userCat': true,
          'entryKind': 'expense',
          'note':
              'shop ${String.fromCharCode(97 + i % 26)}${String.fromCharCode(97 + i ~/ 26)}',
          'category': 'Food',
        },
        st,
        nowMs: i,
      );
    }
    final learn = st['voiceLearn'] as Map;
    expect(learn.length, kVoiceLearnMax);
    expect(learn.containsKey('shop aa'), isFalse, reason: 'the oldest went');
    expect(learn.containsKey('shop wh'), isTrue);
  });

  test('known contacts: remembered names and everyone on a request', () {
    expect(
      voiceKnownContacts({
        'split': {
          'people': [' Siti ', ''],
          'out': [
            {
              'people': [
                {'name': 'Ah Kow'},
                {'name': 'Siti'},
              ],
            },
          ],
        },
      }),
      ['Siti', 'Ah Kow'],
    );
  });
}
