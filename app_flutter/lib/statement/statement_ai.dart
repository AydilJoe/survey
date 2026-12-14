// Kira AI+ and bank statements (app/statement.js, tasks statement-read and
// payee-clean). Both optional, both after the redacted-text preview.
//
// - statement-read: offered while the phone's read doesn't check out or the
//   layout is one Duitful doesn't know. Every amount must be printed in the
//   text; the answer goes through the same reconcile check, and it replaces
//   the phone's rows only when it checks out (or the phone found none). What
//   the person already changed on a row comes along (stmtCarryEdits in
//   statement_match.dart).
// - payee-clean: tidies payee names one row at a time; a row the person
//   changed is never asked or overwritten, and Import never waits.
library;

import 'package:material_ui/material_ui.dart';

import '../data/state.dart';
import '../debts/debt_letter.dart' show aiWordsInText;
import '../pro/ai_cloud.dart' show aiAmountInText, aiKindPreviewed;
import '../pro/ai_cloud_ui.dart' show aiCloudRun;
import '../pro/ai_plus.dart' show AiPlusApi;
import 'statement_match.dart' show StmtItem;
import 'statement_parse.dart';
import 'statement_read.dart';

/// stmtReadText: the lines as text, ≤ 20000.
String stmtReadText(StmtRead read) {
  final t = read.lines.map((l) => l.text).join('\n');
  return t.length > 20000 ? t.substring(0, 20000) : t;
}

String _cut(String s, int n) => s.length > n ? s.substring(0, n) : s;

double? _num(Object? v) {
  final n = v is num ? v.toDouble() : double.tryParse('${v ?? ''}');
  return n != null && n.isFinite ? n : null;
}

/// A calendar date as written (Dart would roll 2026-13-40 over).
bool _realDate(String iso) {
  final d = DateTime.tryParse(iso);
  if (d == null) return false;
  final back =
      '${d.year.toString().padLeft(4, '0')}-${'${d.month}'.padLeft(2, '0')}-${'${d.day}'.padLeft(2, '0')}';
  return back == iso;
}

/// stmtParsedFromCloud: only what the text itself prints. Null: no rows.
StmtParsed? stmtParsedFromCloud(Object? res, String text, StmtParsed prev) {
  if (res is! Map || res['rows'] is! List) return null;
  bool inText(double n) => aiAmountInText(n, text);
  final rows = <StmtRow>[];
  for (final r in (res['rows'] as List).take(200)) {
    if (r is! Map) continue;
    final amount = stmtRound(_num(r['amount']) ?? 0);
    final desc = _cut(stmtClean(r['desc']), 140);
    final date = '${r['date'] ?? ''}';
    final dir = r['dir'] == 'in'
        ? 'credit'
        : r['dir'] == 'out'
        ? 'debit'
        : '';
    if (!(amount > 0) ||
        desc.isEmpty ||
        dir.isEmpty ||
        !RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(date) ||
        !_realDate(date) ||
        !inText(amount)) {
      continue;
    }
    final row = StmtRow(
      date: date,
      desc: desc,
      payee: _cut(desc, 60),
      amount: amount,
      dir: dir,
      page: 1,
    );
    final bal = _num(r['balance']);
    if (r['balance'] != null &&
        bal != null &&
        (bal == 0 || inText(bal.abs()))) {
      row.balance = stmtRound(bal);
      row.hasBalance = true;
    }
    rows.add(row);
  }
  if (rows.isEmpty) return null;
  double? fig(Object? v) {
    final n = _num(v);
    return v != null && n != null && (n == 0 || inText(n.abs()))
        ? stmtRound(n)
        : null;
  }

  final opening = fig(res['opening']), closing = fig(res['closing']);
  final kind = prev.rows.isNotEmpty && prev.kind.isNotEmpty
      ? prev.kind
      : rows.any((r) => r.balance != null)
      ? 'account'
      : 'card';
  final texts = text.split('\n');
  final meta = stmtDetectBank(texts, prev.bank.isEmpty ? null : prev.bank);
  return StmtParsed(
    layout: 'generic',
    bank: prev.bank.isNotEmpty ? prev.bank : (meta?.bank ?? ''),
    provider: prev.provider.isNotEmpty ? prev.provider : (meta?.provider ?? ''),
    walletKind: prev.walletKind.isNotEmpty
        ? prev.walletKind
        : (meta?.walletKind ?? ''),
    headerKeywords: prev.headerKeywords.isNotEmpty
        ? prev.headerKeywords
        : stmtExtractHeaderKeywords(texts),
    kind: kind,
    stmt: prev.stmt,
    rows: rows,
    sections: opening != null && closing != null
        ? [StmtSection(opening: opening, closing: closing, rows: rows, page: 1)]
        : [],
    scanned: true,
    aiPlus: true,
  );
}

/// Ask Kira AI+ to read the rows. Null: nothing usable came back.
Future<StmtParsed?> stmtCloudRead(
  BuildContext context, {
  required DuitfulState state,
  required AiPlusApi api,
  required StmtRead read,
  required StmtParsed prev,
  required DateTime now,
  required VoidCallback save,
}) async {
  final text = stmtReadText(read);
  if (text.trim().isEmpty) return null;
  try {
    final out = await aiCloudRun(
      context,
      state: state,
      api: api,
      task: 'statement-read',
      input: {'text': text, 'bankName': prev.bank},
      now: now,
      save: save,
      check: (o, _) => o is Map ? Map<String, dynamic>.from(o) : null,
    );
    return stmtParsedFromCloud(out.result, text, prev);
  } catch (_) {
    return null;
  }
}

/// The client check (aiCloudCheck payee-clean).
Json? payeeCleanCheck(Object? output, Json input) {
  if (output is! Map) return null;
  final payee = aiWordsInText(output['payee'], '${input['raw'] ?? ''}');
  return payee == null ? null : {'payee': _cut(payee, 80)};
}

/// statementCloudPayees: ≤ [max] rows, one call each; [onAnswer] repaints a
/// row. Stops when the preview is refused, or after three misses in a row.
Future<int> stmtCloudPayees(
  BuildContext context, {
  required DuitfulState state,
  required AiPlusApi api,
  required List<StmtItem> items,
  required DateTime now,
  required VoidCallback save,
  required bool Function() alive,
  required void Function(StmtItem it) onAnswer,
  int max = 20,
}) async {
  final todo = [
    for (final it in items)
      if (it.kind != 'move' &&
          !it.userPayee &&
          !it.userCat &&
          !it.cloudAsked &&
          it.row.desc.isNotEmpty)
        it,
  ].take(max).toList();
  var n = 0, misses = 0;
  for (final it in todo) {
    if (!alive() || !context.mounted) break;
    it.cloudAsked = true;
    Json? res;
    try {
      res = (await aiCloudRun(
        context,
        state: state,
        api: api,
        task: 'payee-clean',
        input: {'raw': it.row.desc},
        now: now,
        save: save,
        check: payeeCleanCheck,
      )).result;
    } catch (_) {
      res = null;
    }
    n++;
    if (res != null && res['payee'] is String) {
      misses = 0;
      final who = _cut(stmtClean(res['payee']), 60);
      if (who.isNotEmpty &&
          alive() &&
          !it.userPayee &&
          !it.userCat &&
          who != it.payee) {
        it.payee = who;
        it.aiPlus = true;
        onAnswer(it);
      }
    } else if (++misses >= 3 || !aiKindPreviewed(state.raw, 'payee-clean')) {
      break; // declined, offline or at the cap
    }
  }
  return n;
}
