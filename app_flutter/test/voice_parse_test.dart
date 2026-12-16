// The Talk to Kira parser against voice.js itself: fixtures/voice_golden.json
// is what app/voice.js returns for the same sentences (made with node from
// the web code; synthetic sentences only).
import 'dart:convert';
import 'dart:io';

import 'package:duitful/voice/voice_parse.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final g = jsonDecode(
    File('test/fixtures/voice_golden.json').readAsStringSync(),
  ) as Map<String, dynamic>;
  final state = g['state'] as Map<String, dynamic>;
  final wallets = [
    for (final w in state['wallets'] as List) Map<String, dynamic>.from(w),
  ];
  final debts = [
    for (final d in state['debts'] as List) Map<String, dynamic>.from(d),
  ];
  Object? spans(List<VoiceSpan> l) => [
    for (final s in l) {'start': s.start, 'end': s.end},
  ];

  for (final o in (g['out'] as List).cast<Map<String, dynamic>>()) {
    final s = o['s'] as String;
    test('"$s"', () {
      final corrected = voiceCorrectHeard(s);
      expect(corrected, o['corrected']);
      expect(spans(voiceItemSpans(s)), o['spans']);
      expect(spans(voiceClauses(s)), o['clauses']);
      final items = voiceItemsByRules(
        corrected,
        wallets: wallets,
        contacts: const ['Siti', 'Ah Kow'],
        debts: debts,
      );
      expect(jsonDecode(jsonEncode(items)), o['items']);
    });
  }

  test('several rows: the total is what goes out', () {
    final items = voiceItemsByRules(
      '12 ringgit nasi lemak, then found 50 ringgit',
    );
    final c = voiceCombine(
      '12 ringgit nasi lemak, then found 50 ringgit',
      items,
    );
    expect(c['entryKind'], 'mixed');
    expect(c['amount'], 12);
    final ins = voiceCombine('x', [
      <String, dynamic>{
        'entryKind': 'income',
        'amount': 50.0,
        'category': 'Income',
      },
    ]);
    expect(ins['amount'], 50);
  });
}
