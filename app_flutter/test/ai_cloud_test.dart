// Kira AI+ (cloud): redaction, data kinds, the first-send preview and the
// checks on Kira's replies, against app/ai-redact.js and app/ai-cloud.js
// (fixture from tool/ai/golden_cloud.mjs).
import 'dart:convert';
import 'dart:io';

import 'package:duitful/pro/ai_cloud.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final g = jsonDecode(
    File('test/fixtures/ai_cloud_golden.json').readAsStringSync(),
  ) as Map<String, dynamic>;

  test('redactPiiText', () {
    for (final x in (g['redact'] as List).cast<Map>()) {
      expect(redactPiiText(x['t'] as String), x['r'], reason: '${x['t']}');
    }
  });

  test('redactForCloudAi', () {
    expect(
      redactForCloudAi({
        'question': (g['redact'] as List)[1]['t'],
        'history': [(g['redact'] as List)[4]['t'], 'plain'],
        'items': [
          {'text': (g['redact'] as List)[2]['t'], 'n': 3},
        ],
        'n': 5,
        'image': 'abc 850101-14-5678',
      }),
      g['forCloud'],
    );
  });

  test('aiTaskKind', () {
    for (final k in (g['kinds'] as List).cast<List>()) {
      expect(aiTaskKind(k[0] as String), k[1], reason: '${k[0]}');
    }
  });

  test('the first-send preview', () {
    for (final p in (g['previews'] as List).cast<List>()) {
      expect(
        aiPreviewSnippet(p[0] as String, Map<String, dynamic>.from(p[1])),
        p[2],
      );
    }
  });

  test('kira-ask replies are checked like the server does', () {
    final input = Map<String, dynamic>.from(g['input'] as Map);
    for (final c in (g['checks'] as List).cast<Map>()) {
      expect(aiCheckKiraAsk(c['o'], input), c['r'], reason: '${c['o']}');
    }
  });

  test('who may call it', () {
    final now = DateTime(2026, 12, 10).millisecondsSinceEpoch;
    final sub = {'active': true, 'expiresAt': now + 1000, 'subToken': 't'};
    expect(aiCloudAllowed({'aiSub': sub}, now), isFalse);
    expect(aiCloudAllowed({'aiSub': sub, 'aiPlusEnabled': true}, now), isTrue);
    expect(
      aiCloudAllowed({
        'aiSub': sub,
        'aiPlusEnabled': true,
        'flags': {'aiPlus': false},
      }, now),
      isFalse,
    );
    expect(
      aiCloudAllowed({
        'pro': true,
        'license': {'token': 'l'},
        'aiPlusEnabled': true,
      }, now),
      isTrue,
    );
    expect(aiCloudAllowed({'aiPlusEnabled': true}, now), isFalse);
    expect(aiCloudQuality({'aiQuality': ' Deep '}), 'deep');
    expect(aiCloudQuality({'aiQuality': 'turbo'}), 'fast');
  });
}
