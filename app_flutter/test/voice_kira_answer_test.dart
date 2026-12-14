// Kira's offline answers against app/voice.js: the fixture comes from
// tool/voice/golden_answer.mjs, which runs the web's own code.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:duitful/voice/kira_answer.dart';

void main() {
  final g = jsonDecode(
    File('test/fixtures/kira_answer_golden.json').readAsStringSync(),
  ) as Map<String, dynamic>;
  final st = Map<String, dynamic>.from(g['state'] as Map);
  final out = (g['out'] as List).cast<Map<String, dynamic>>();
  final ask = KiraAsk(
    st,
    today: DateTime(2026, 12, 14),
    selectedMonth: '2026-12',
  );

  KiraContext? ctx;
  for (final o in out) {
    final q = o['q'] as String;
    final cmd = (o['command'] as Map?)?['kind'];
    final ctxIn = ctx;
    test('“$q”', () {
      expect(voiceMatchLocalCommand(q), cmd, reason: 'command');
      expect(voiceLooksLikeQuestion(q), o['question'], reason: 'question');
      expect(
        ask.isPeriodQuestion(q),
        o['periodQuestion'],
        reason: 'period question',
      );
      expect(ask.resolvePeriod(q)?.toJson(), o['period'], reason: 'period');
      final a = ask.localAnswer(q, ctx: ctxIn);
      expect(a.reply, o['reply']);
      expect(a.actions.map((x) => x.toJson()).toList(), o['actions']);
      expect(a.intent, o['intent']);
      final asked = ask.resolvePeriod(q) ?? ctxIn?.period;
      expect(ask.summary(period: asked, question: q), o['summary']);
    });
    // The follow-up memory, as voiceLastAsk keeps it.
    final a = ask.localAnswer(q, ctx: ctxIn);
    if (a.period != null) ctx = (period: a.period, intent: a.intent);
  }
}
