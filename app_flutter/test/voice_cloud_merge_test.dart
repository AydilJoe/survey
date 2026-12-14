// AI+ voice-entry replies: checked like ai-cloud.js, merged like voice.js
// (fixtures/voice_cloud_golden.json from tool/voice/golden_cloud_merge.mjs).
import 'dart:convert';
import 'dart:io';

import 'package:duitful/pro/ai_cloud.dart';
import 'package:duitful/voice/voice_cloud.dart';
import 'package:duitful/voice/voice_learn.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final g = jsonDecode(
    File('test/fixtures/voice_cloud_golden.json').readAsStringSync(),
  ) as Map<String, dynamic>;
  final state = g['state'] as Map<String, dynamic>;
  final contacts = (g['contacts'] as List).cast<String>();
  final cats = (g['cats'] as List).cast<String>();
  Object? norm(Object? v) => jsonDecode(jsonEncode(v));

  for (final o in (g['out'] as List).cast<Map<String, dynamic>>()) {
    test('"${o['s']}" ${jsonEncode(o['raw'])}', () {
      final s = o['s'] as String;
      final input = {
        'sentence': s,
        'categories': cats,
        'wallets': ['Maybank savings', 'Cash'],
        'people': contacts,
      };
      final checked = aiCheckVoiceEntry(o['raw'], input);
      expect(norm(checked), o['checked']);
      final learner = VoiceLearner(state);
      final local = parseVoiceItems(
        s,
        state,
        contacts: contacts,
        learner: learner,
      );
      final m = voiceMergeCloud(
        local,
        checked,
        s,
        VoiceCloudCtx(
          st: state,
          categories: cats,
          contacts: contacts,
          learner: learner,
        ),
      );
      expect(
        m == null
            ? null
            : [
                for (final it in m.items)
                  {
                    'entryKind': it['entryKind'],
                    'amount': it['amount'],
                    'category': it['category'],
                    'note': it['note'],
                    'walletId': it['walletId'] ?? '',
                    'split': it['split'],
                    'kindFrom': it['kindFrom'] ?? '',
                    'catFrom': it['catFrom'] ?? '',
                    'cloud': it['cloud'] == true,
                  },
              ],
        o['items'] == null ? null : norm(o['items']),
      );
      expect(norm(m?.clarify), o['clarify']);
    });
  }
}
