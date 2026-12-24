import 'dart:convert';
import 'dart:io';

import 'package:duitful/capture/capture_queue.dart';
import 'package:duitful/capture/capture_rules.dart';
import 'package:flutter_test/flutter_test.dart';

// The fixture is written by tool/capture/golden_capture.mjs from
// app/capture.js, over the e2e suite's made-up alerts.
final golden =
    jsonDecode(File('test/fixtures/capture_golden.json').readAsStringSync())
        as Map<String, dynamic>;

Map<String, dynamic>? spendJson(TxnSpend? s) => s == null
    ? null
    : {
        'amount': s.amount,
        'merchant': s.merchant,
        'providerId': s.providerId,
        'providerName': s.providerName,
        'country': s.country,
        'currency': s.currency,
        'transfer': s.transfer,
      };

Map<String, dynamic>? creditJson(TxnCredit? c, {bool label = false}) =>
    c == null
    ? null
    : {
        'amount': c.amount,
        'sender': c.sender,
        'currency': c.currency,
        'raw': c.raw,
        'providerId': c.providerId,
        'providerName': c.providerName,
        if (label) 'label': c.label,
      };

/// JSON numbers: 50 and 50.0 are the same figure.
Object? norm(Object? v) => switch (v) {
  num n => n.toDouble(),
  Map m => {for (final e in m.entries) e.key: norm(e.value)},
  List l => [for (final x in l) norm(x)],
  _ => v,
};

void main() {
  final cases = (golden['cases'] as List).cast<Map<String, dynamic>>();
  final pkgs = (golden['pkgs'] as List).cast<String>();

  test('the corpus is real', () => expect(cases.length, greaterThan(200)));

  test('amounts, names, promo, labels and redaction match the web', () {
    for (final c in cases) {
      final text = c['text'] as String;
      final amounts = [
        for (final a in extractTxnAmounts(text, 'MYR'))
          {
            'amount': a.amount,
            'currency': a.currency,
            'index': a.index,
            'end': a.end,
            'isBalance': a.isBalance,
          },
      ];
      expect(norm(amounts), norm(c['amounts']), reason: text);
      expect(cleanTxnMerchant(text), c['merchant'], reason: text);
      expect(redactAlertSample(text), c['redacted'], reason: text);
      expect(isLikelyPromo(text), c['promo'], reason: text);
      expect(norm(captureRuleAmount(text, 'MYR')), norm(c['ruleAmount']), reason: text);
      expect(creditLabel(text), c['label'], reason: text);
    }
  });

  test('every app reads every alert the way the web does', () {
    for (final c in cases) {
      final text = c['text'] as String;
      final by = c['byPkg'] as Map<String, dynamic>;
      for (final p in pkgs) {
        final want = by[p] as Map<String, dynamic>;
        expect(
          norm(spendJson(parseBankText(text, p))),
          norm(want['spend']),
          reason: 'spend $p: $text',
        );
        expect(
          norm(creditJson(parseIncomingTransfer(text, p))),
          norm(want['transfer']),
          reason: 'transfer $p: $text',
        );
        expect(
          norm(creditJson(parseIncomingCredit(text, p), label: true)),
          norm(want['credit']),
          reason: 'credit $p: $text',
        );
      }
    }
  });

  group('ads and payments that look alike', () {
    final f =
        jsonDecode(File('test/fixtures/capture_ads.json').readAsStringSync())
            as Map<String, dynamic>;
    List<Map<String, dynamic>> rows(String k) =>
        (f[k] as List).cast<Map<String, dynamic>>();

    test('an ad is never read as money', () {
      for (final x in rows('ads')) {
        final text = x['text'] as String;
        final pkg = x['pkg'] as String;
        expect(isLikelyPromo(text), isTrue, reason: text);
        expect(parseBankText(text, pkg), isNull, reason: text);
        expect(parseIncomingCredit(text, pkg), isNull, reason: text);
      }
    });

    test('a payment is read even when the shop is named like an ad', () {
      for (final x in rows('payments')) {
        final text = x['text'] as String;
        final pkg = x['pkg'] as String;
        final amount = x['in'] == true
            ? parseIncomingCredit(text, pkg)?.amount
            : parseBankText(text, pkg)?.amount;
        expect(amount, (x['amount'] as num).toDouble(), reason: text);
      }
    });
  });

  test('the queue pairs moves, drops repeats and OTPs like the web', () {
    final steps = (golden['queue'] as List).cast<Map<String, dynamic>>();
    final st = <String, dynamic>{
      'pendingTxns': <Map<String, dynamic>>[],
      'ownAccounts': ['SITI AMINAH'],
    };
    var n = 0;
    final book = CaptureBook(
      st,
      now: () => DateTime.utc(2026, 12, 10, 5),
      newId: () => 'id${++n}',
    );
    for (final s in steps) {
      final d = s['data'] as Map<String, dynamic>;
      final data = (
        pkg: d['package'] as String,
        title: d['title'] as String,
        text: d['text'] as String,
        postedAt: (d['postedAt'] as num).toInt(),
      );
      final got = book.captureByRules(data);
      expect(got, s['got'], reason: data.text);
      expect(norm(jsonDecode(jsonEncode(book.pending))), norm(s['pending']), reason: data.text);
      if (!got) expect(CaptureBook.whyNot(data), s['why'], reason: data.text);
    }
  });
}
