/// Draining the listener's store into the pending list (drainCaptured in
/// app/pro.js, drainQuickAdd in app/capture.js, syncPendingCount in
/// script.js). Runs on unlock, on resume and on each nudge from the
/// listener. The rules first, for everything at once; then, on Android, the
/// phone's AI for what the rules could not place and for new spends missing
/// a name or category; then the entity reader for the rest (capture_ai.dart).
/// Nothing is booked here; every card waits for a tap.
library;

import '../ai/device_ai.dart';
import '../data/js.dart' show jsString;
import '../data/state.dart';
import '../voice/voice_learn.dart' show scanAllCategories;
import 'capture_ai.dart';
import '../i18n.dart';
import '../split/split_core.dart';
import 'capture_channel.dart';
import 'capture_queue.dart';

/// The pending list's book for [state]: split requests can match credits.
CaptureBook captureBookFor(DuitfulState state, DateTime Function() now) {
  return CaptureBook(
    state.raw,
    now: now,
    newId: uid,
    matchSplit: (c) {
      final b = SplitBook(state, now: now());
      final res = SplitBook.matchIncoming(
        c.amount,
        b.matchCandidates(),
        currency: c.currency,
        sender: c.sender,
        raw: c.raw,
      );
      return (status: res.status, via: res.via, matches: res.matches);
    },
  );
}

class CaptureDrainer {
  CaptureDrainer({
    required this.state,
    required this.now,
    required this.onChanged,
    CaptureKit? kit,
  }) : _kitOverride = kit;

  final DuitfulState state;
  final DateTime Function() now;

  /// Saves and repaints after cards were added.
  final void Function() onChanged;
  final CaptureKit? _kitOverride;
  CaptureKit get kit => _kitOverride ?? captureKit;

  bool _draining = false;
  bool _again = false;
  int? _countSent;

  /// Every alert waiting in the store, through the rules. Returns how many
  /// became cards. A nudge during a drain asks for one more pass.
  Future<int> drain() async {
    if (!kit.available) return 0;
    if (_draining) {
      _again = true;
      return 0;
    }
    _draining = true;
    var added = 0;
    try {
      final items = await kit.drainCaptured();
      final unsure = <CaptureData>[];
      final before = {
        for (final p in captureBookFor(state, now).pending) jsString(p['id']),
      };
      added = handle(items, unsure: unsure);
      added += await afterRules(unsure, before);
    } finally {
      _draining = false;
    }
    if (_again) {
      _again = false;
      added += await drain();
    }
    return added;
  }

  /// The rules over [items], each outcome noted for Check auto-capture.
  int handle(List<CaptureData> items, {List<CaptureData>? unsure}) {
    if (items.isEmpty) return 0;
    final book = captureBookFor(state, now);
    var added = 0;
    for (final d in items) {
      try {
        final before = book.fingerprint();
        if (book.captureByRules(d)) {
          added += 1;
          book.noteOutcome(d, book.became(before));
        } else {
          if (!CaptureBook.settled(d)) unsure?.add(d);
          book.noteOutcome(d, CaptureBook.whyNot(d));
        }
      } catch (_) {
        book.noteOutcome(d, 'error');
      }
    }
    final diag = state.raw['captureDiag'];
    if (diag is Map) diag['lastDrainAt'] = now().millisecondsSinceEpoch;
    onChanged();
    return added;
  }

  /// Steps 2 and 3 of drainCaptured: the phone's AI (≤ [kCaptureAiMax]
  /// calls, badge only), then the entity reader for what is left. [before]
  /// holds the card ids from before this drain.
  Future<int> afterRules(List<CaptureData> unsure, Set<String> before) async {
    var book = captureBookFor(state, now);
    final gaps = [
      for (final p in book.pending)
        if (!before.contains(jsString(p['id'])) &&
            jsString(p['kind']).isEmpty &&
            (jsString(p['merchant']).isEmpty ||
                jsString(p['category']).isEmpty))
          jsString(p['id']),
    ];
    final kit = (unsure.any(captureAiAskable) || gaps.isNotEmpty)
        ? await aiReadyKit(state.raw)
        : null;
    final cats = scanAllCategories(state.raw);
    Future<AiAlert?> ask(String text) async => parseAiAlertReply(
      await aiThinking.run(
        () => kit!.readAlert(
          text.length > 600 ? text.substring(0, 600) : text,
          cats,
        ),
        timeoutMs: kCaptureAiTimeoutMs,
      ),
    );
    var added = 0, calls = 0;
    final leftovers = <CaptureData>[];
    for (final d in unsure) {
      if (kit == null || calls >= kCaptureAiMax || !captureAiAskable(d)) {
        leftovers.add(d);
        continue;
      }
      calls += 1;
      final ai = await ask(captureTextsLast(d));
      if (ai != null && ai.promo) continue; // promo or security: dropped
      book = captureBookFor(state, now);
      if (book.queueFromAi(d, ai, cats)) {
        added += 1;
        continue;
      }
      if (ai == null) leftovers.add(d);
    }
    for (final id in gaps) {
      if (kit == null || calls >= kCaptureAiMax) break;
      final cur = captureBookFor(state, now).byId(id);
      if (cur == null) continue;
      calls += 1;
      final ai = await ask(jsString(cur['raw']));
      captureBookFor(state, now).fillFromAi(id, ai, cats);
    }
    for (final d in leftovers) {
      if (!captureEntityAskable(d)) continue;
      final res = await aiWithin(deviceAi.extractEntities(d.text), 8000);
      if (res == null) continue;
      if (captureBookFor(state, now).queueFromEntities(d, res['money'])) {
        added += 1;
      }
    }
    if (calls > 0 || added > 0) onChanged();
    return added;
  }

  /// The quick-add notification's entries become cards (drainQuickAdd).
  /// On iPhone (no bank alerts) it is the Siri / Shortcuts queue.
  Future<int> drainQuickAdd() async {
    final items = await kit.drainQuickAdd();
    if (items.isEmpty) return 0;
    final book = captureBookFor(state, now);
    final nowMs = now().millisecondsSinceEpoch;
    var added = 0;
    for (final it in items) {
      final p = quickAddToPending(
        state.raw,
        it,
        id: uid(),
        nowMs: nowMs,
        tr: tr,
      );
      if (p == null) continue;
      // The queue is cleared natively, so a twin is a double tap.
      final dupe = book.pending.any(
        (x) =>
            x['providerId'] == 'quick-add' &&
            x['amount'] == p['amount'] &&
            x['merchant'] == p['merchant'] &&
            ((p['createdAt'] as int) - ((x['createdAt'] as num?) ?? 0)).abs() <
                120000,
      );
      if (dupe) continue;
      book.pending.add(p);
      added += 1;
    }
    if (added > 0) onChanged();
    return added;
  }

  /// The persistent notification's "N to review" (syncPendingCount).
  void syncCount({bool force = false}) {
    if (!kit.available) return;
    final n = captureBookFor(state, now).pending.length;
    if (!force && n == _countSent) return;
    _countSent = n;
    kit.setPendingCount(n);
  }
}

/// The quick-add notification's words, in the app's language
/// (nativeQuickAddStrings). Java falls back to English for a missing key.
Map<String, String> nativeQuickAddStrings() => {
  'title': tr('Log a spend'),
  'hint': tr('Tap Add and type an amount.'),
  'filed': tr('Filed when you next open Duitful'),
  'reviewText': tr('From bank alerts · tap to check'),
  'toReview': tr('{n} to review'),
  'review': tr('Review'),
  'amount': tr('Amount'),
  'add': tr('Add'),
  'scan': tr('Scan receipt'),
  'saved': tr('{a} added'),
  'undo': tr('Undo'),
  'notAmount': tr('That did not look like an amount: "{x}". Try 12.50'),
  'typeAmount': tr('Type an amount, like 12.50'),
  'channel': tr('Quick add'),
  'channelText': tr(
    'The always-there "Log a spend" notification you can type an amount into.',
  ),
  'confirmChannel': tr('Quick add confirmations'),
  'confirmChannelText': tr(
    'Brief "saved" receipts with an Undo, after a quick add.',
  ),
};
