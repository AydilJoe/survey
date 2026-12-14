// Kira asks when a row is unclear, against voice.js:
// fixtures/voice_clarify_golden.json comes from tool/voice/golden_clarify.mjs.
import 'dart:convert';
import 'dart:io';

import 'package:duitful/voice/voice_clarify.dart';
import 'package:duitful/voice/voice_learn.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final g = jsonDecode(
    File('test/fixtures/voice_clarify_golden.json').readAsStringSync(),
  ) as Map<String, dynamic>;
  final state = g['state'] as Map<String, dynamic>;
  final contacts = (g['contacts'] as List).cast<String>();

  for (final o in (g['out'] as List).cast<Map<String, dynamic>>()) {
    test('"${o['s']}"', () {
      final items = parseVoiceItems(
        o['s'] as String,
        state,
        contacts: contacts,
      );
      final q = voiceLocalClarify(
        items,
        contacts: contacts,
        wallets: voiceActiveWallets(state),
        done: {},
      );
      expect(
        q == null
            ? null
            : {
                'row': q.row,
                'field': q.field,
                'question': q.question.replaceAll('\u00a0', ' '),
                'options': [for (final x in q.options) x.value],
                'person': q.person,
              },
        o['q'],
      );
    });
  }

  test('voiceNameNear', () {
    for (final n in (g['near'] as List).cast<Map<String, dynamic>>()) {
      expect(voiceNameNear(n['a'], n['b']), n['near'], reason: '$n');
    }
  });

  test('an answer changes that row only and is not asked again', () {
    final items = parseVoiceItems('RM 50 dapat', state, contacts: contacts);
    final done = <String>{};
    final q = voiceLocalClarify(
      items,
      contacts: contacts,
      wallets: voiceActiveWallets(state),
      done: done,
    )!;
    voiceClarifyApply(
      items[q.row],
      q,
      'out',
      st: state,
      categories: const ['Food', 'Others'],
      done: done,
    );
    expect(items[0]['entryKind'], 'expense');
    expect(items[0]['amount'], 50);
    expect(items[0]['userKind'], true);
    expect(voiceRowTouched(items[0]), true);
    expect(
      voiceLocalClarify(
        items,
        contacts: contacts,
        wallets: voiceActiveWallets(state),
        done: done,
      ),
      isNull,
    );
  });

  test('wallet and person answers', () {
    final w = parseVoiceItems(
      'RM 40 maybank petrol',
      state,
      contacts: contacts,
    );
    final done = <String>{};
    var q = voiceLocalClarify(
      w,
      contacts: contacts,
      wallets: voiceActiveWallets(state),
      done: done,
    )!;
    voiceClarifyApply(
      w[0],
      q,
      'Maybank card',
      st: state,
      categories: const [],
      done: done,
    );
    expect(w[0]['walletId'], 'w2');
    final s = parseVoiceItems(
      'RM 20 kuih split half with Aly',
      state,
      contacts: contacts,
    );
    q = voiceLocalClarify(
      s,
      contacts: contacts,
      wallets: voiceActiveWallets(state),
      done: done,
    )!;
    voiceClarifyApply(
      s[0],
      q,
      'Ali',
      st: state,
      categories: const [],
      done: done,
    );
    expect(((s[0]['split'] as Map)['people'] as List).first['name'], 'Ali');
  });

  test('AI+ question: category options only from the list', () {
    final items = parseVoiceItems('RM 15 blah', state, contacts: contacts);
    final q = voiceCloudClarify(
      items,
      {
        'row': 0,
        'field': 'category',
        'question': 'What was it for?',
        'options': ['food', 'Income', 'Rockets', 'Shopping'],
      },
      st: state,
      categories: const ['Food', 'Shopping', 'Others'],
      done: {},
    )!;
    expect([for (final o in q.options) o.value], ['Food', 'Shopping']);
    expect(q.from, 'cloud');
  });
}
