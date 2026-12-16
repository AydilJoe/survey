// The phone's own AI for statement rows (web statement.js
// statementAiSuggest), Android only: a category from the app's own list and
// a cleaner payee made of the line's own words, for spends with no category
// yet. Never an amount or a date. A background batch: the badge fills as
// answers land, the review stays usable, and rows the person changed are
// never overwritten.
import '../ai/device_ai.dart';
import '../data/state.dart' show Json;
import '../voice/voice_learn.dart' show scanAllCategories;
import 'statement_match.dart' show StmtItem;

Future<int> stmtDeviceSuggest(
  Json st,
  List<StmtItem> items, {
  required bool Function() alive,
  required void Function(StmtItem it) onAnswer,
  int max = 20,
}) async {
  if (!aiHasAlertReader) return 0;
  final todo = [
    for (final it in items)
      if (it.kind == 'spend' && it.category.isEmpty && !it.aiAsked) it,
  ].take(max).toList();
  if (todo.isEmpty) return 0;
  final kit = await aiReadyKit(st);
  if (kit == null) return 0;
  final cats = scanAllCategories(st);
  final batch = aiThinking.batchStart(
    'Sorting your statement',
    'AI is sorting your statement',
    todo.length,
  );
  // Tucks into the badge after a moment; a tap on the badge brings it back.
  Future<void>.delayed(const Duration(milliseconds: 1200), () {
    if (aiThinking.batch == batch) aiThinking.hide();
  });
  var n = 0;
  try {
    for (var k = 0; k < todo.length; k++) {
      if (!alive()) break;
      final it = todo[k];
      if (it.kind == 'spend' && it.category.isEmpty && !it.userCat) {
        n++;
        final desc = it.row.desc;
        final reply = parseAiAlertReply(
          await aiThinking.run(
            () => kit.readAlert(
              desc.length > 300 ? desc.substring(0, 300) : desc,
              cats,
            ),
            timeoutMs: 5000,
          ),
        );
        it.aiAsked = true;
        if (reply != null && !reply.promo && alive()) {
          final cat = aiCategoryIn(reply.category, cats);
          final who = aiNameInText(reply.counterparty, desc);
          var changed = false;
          if (cat.isNotEmpty && it.category.isEmpty && !it.userCat) {
            it.category = cat;
            it.ai = true;
            changed = true;
          }
          if (who.isNotEmpty && !it.userPayee && !it.aiPlus) {
            it.payee = who;
            it.ai = true;
            changed = true;
          }
          if (changed) onAnswer(it);
        }
      }
      aiThinking.batchStep(batch, k + 1);
    }
  } finally {
    aiThinking.batchEnd(batch);
  }
  return n;
}
