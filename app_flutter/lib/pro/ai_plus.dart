/// Kira AI+ subscriptions (app/ai-cloud.js): monthly or yearly, bought from
/// the store and confirmed by the server (`verify-sub`), which hands back the
/// token Kira's cloud calls use. AI+ stays separate from Pro: it never sets
/// `pro`, and ending it never takes Pro away.
library;

import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../data/js.dart';
import '../data/state.dart';
import '../data/tier.dart';
import '../data/vault.dart';
import '../i18n.dart';
import 'pro.dart';
import 'ai_cloud.dart' show kAiQualityWeights;
import 'pro_store.dart';

/// AI_IOS_SKUS / AI_ANDROID_SKU.
const kAiIosMonthly = 'duitful_ai_monthly';
const kAiIosYearly = 'duitful_ai_yearly';
const kAiAndroidSku = 'duitful_ai';
const kAiSkus = {kAiIosMonthly, kAiIosYearly, kAiAndroidSku};

/// AI_CLOUD_ENDPOINT as the phone apps reach it.
const kAiEndpoint = 'https://duitful.app/api/ai/';

/// AI_PLUS_PRICES: shown only until the store gives its own price.
const kAiPrices = {
  'monthly': 'RM 4.90',
  'yearly': 'RM 45',
  'monthlyPro': 'RM 3.90',
  'yearlyPro': 'RM 35',
};

/// AI_REVERIFY_MS / AI_RECHECK_MS.
const kAiReverifyMs = 12 * 60 * 60 * 1000;
const kAiRecheckMs = 60 * 60 * 1000;

/// AI_ENDED_ERRORS: the store says this subscription has ended.
const kAiEndedErrors = {'sub-expired', 'sub-revoked', 'sub-inactive'};

/// aiPriceLabel: "RM 4.90/month", the Pro owner's loyalty rate if Pro.
String aiPriceLabel(String plan, {required bool proOwner}) {
  final yearly = plan == 'yearly' || plan == 'annual';
  final key = '${yearly ? 'yearly' : 'monthly'}${proOwner ? 'Pro' : ''}';
  return '${kAiPrices[key]}/${yearly ? 'year' : 'month'}';
}

/// The store SKU for a plan on this platform.
String aiSkuFor(String plan, {required bool ios}) =>
    ios ? (plan == 'yearly' ? kAiIosYearly : kAiIosMonthly) : kAiAndroidSku;

/// pickPlayOffer: the plan's base plan, or for a Pro owner the loyalty offer
/// (`pro-monthly` / `pro-yearly`) when Play sells it. Never the loyalty offer
/// for someone without Pro.
StoreOffer? pickPlayOffer(
  List<StoreOffer> offers,
  String plan, {
  required bool proOwner,
}) {
  final mine = offers.where((o) => o.sku == kAiAndroidSku).toList();
  if (mine.isEmpty) return null;
  final base = plan == 'yearly' ? 'yearly' : 'monthly';
  final loyalty = 'pro-$base';
  StoreOffer? find(bool Function(StoreOffer) f) {
    for (final o in mine) {
      if (f(o)) return o;
    }
    return null;
  }

  final baseMatch =
      find((o) => o.basePlan.toLowerCase() == base && o.offerId.isEmpty) ??
      find((o) => o.basePlan.toLowerCase().contains(base) && o.offerId.isEmpty);
  if (proOwner) {
    final l = find((o) => o.offerId.toLowerCase() == loyalty);
    if (l != null) return l;
  }
  return baseMatch ?? find((o) => o.offerId.isEmpty) ?? mine.first;
}

/// aiMergeStatusSnapshot: the server's figures over what the vault holds.
void aiMergeStatus(Json raw, Map status, int nowMs) {
  final old = raw['aiSub'] is Map
      ? (raw['aiSub'] as Map).cast<String, Object?>()
      : <String, Object?>{};
  Object? field(String group, String key, String flat) {
    final g = status[group];
    return g is Map && g[key] is num ? g[key] : status[flat];
  }

  final textUsed = field('text', 'used', 'textUsed');
  final textLimit = field('text', 'limit', 'textLimit');
  final scansUsed = field('scan', 'used', 'scansUsed');
  final scansLimit = field('scan', 'limit', 'scansLimit');
  raw['aiSub'] = {
    ...old,
    'active': status.containsKey('active')
        ? jsTruthy(status['active'])
        : jsTruthy(old['active']),
    'tier': status['tier'] is String ? status['tier'] : (old['tier'] ?? ''),
    'plan': _str(status['plan']).isNotEmpty
        ? status['plan']
        : (old['plan'] ?? ''),
    'expiresAt': finiteOr0(status['expiresAt']) != 0
        ? finiteOr0(status['expiresAt'])
        : finiteOr0(old['expiresAt']),
    'resetsAt': _str(status['resetsAt']).isNotEmpty
        ? status['resetsAt']
        : (old['resetsAt'] ?? ''),
    'periodKey': _str(status['periodKey']),
    'scansUsed': finiteOr0(scansUsed),
    'scansLimit': finiteOr0(scansLimit),
    'textUsed': finiteOr0(textUsed),
    'textLimit': finiteOr0(textLimit),
    'devicesCount': finiteOr0(status['devicesCount']),
    'maxDevices': finiteOr0(status['maxDevices']) != 0
        ? finiteOr0(status['maxDevices'])
        : 3,
    'devices': status['devices'] is List ? status['devices'] : const [],
    'syncedAt': nowMs,
  };
}

String _str(Object? v) => v is String ? v : (v == null ? '' : '$v');

/// The transaction id this report is about.
String aiTxId(StorePurchase p) => p.token.isNotEmpty ? p.token : p.id;

/// aiNeedsVerify: send a report to the server only when it is new, on
/// Restore, without a token, when the server asked to re-check, for another
/// transaction than the last one, or 12 hours after the last check.
bool aiNeedsVerify(
  Json raw,
  StorePurchase p, {
  required int nowMs,
  bool restoring = false,
}) {
  if (restoring) return true;
  final sub = raw['aiSub'];
  if (sub is! Map || _str(sub['subToken']).isEmpty) return true;
  if (!p.acknowledged) return true;
  final recheck = finiteOr0(sub['recheckAt']);
  if (recheck > 0 && nowMs >= recheck) return true;
  final tx = aiTxId(p);
  if (tx.isEmpty || sub['lastTxId'] != tx) return true;
  return !(finiteOr0(sub['verifiedAt']) > nowMs - kAiReverifyMs);
}

/// aiCloudAuthHeaders.
Map<String, String> aiAuthHeaders(Json raw, int nowMs) {
  final h = <String, String>{};
  final sub = raw['aiSub'] is Map ? raw['aiSub'] as Map : null;
  final subTok = _str(sub?['subToken']);
  final tierTok = _str(sub?['tierToken']).trim();
  final lic = raw['license'];
  final proLic = jsTruthy(raw['pro']) && lic is Map
      ? _str(lic['token']).trim()
      : '';
  if (aiSubIsActive(sub, nowMs) && subTok.isNotEmpty) {
    h['Authorization'] = 'Bearer $subTok';
    if (tierTok.isNotEmpty) h['X-Tier-Token'] = tierTok;
  } else if (tierTok.isNotEmpty) {
    h['Authorization'] = 'Bearer $tierTok';
  } else if (subTok.isNotEmpty) {
    h['Authorization'] = 'Bearer $subTok';
  }
  if (proLic.isNotEmpty) h['X-Pro-License'] = proLic;
  return h;
}

/// aiVerifyErrorText.
String aiVerifyErrorText(String? code) {
  final c = code ?? '';
  if (c == 'offline' ||
      c == 'play-verify-unavailable' ||
      RegExp(r'^http-5|^play-verify-http-(429|5)').hasMatch(c)) {
    return tr(
      "Couldn't reach the store to confirm your subscription. Check your "
      'connection, then tap Restore purchases.',
    );
  }
  if (kAiEndedErrors.contains(c)) {
    return tr('The store says this subscription has ended.');
  }
  return tr(
    "Your payment went through, but we couldn't confirm it with the store "
    'yet. Tap Restore purchases in a few hours. If it still fails, email '
    'hello@duitful.app.',
  );
}

/// What ?op=live came back with: a token for the call, or [reason].
class LiveStart {
  const LiveStart({
    this.token = '',
    this.url = '',
    this.setup = const {},
    this.maxSeconds = 0,
    this.voice,
    this.reason = '',
  });
  final String token;
  final String url;
  final Map<String, Object?> setup;
  final int maxSeconds;

  /// {used, limit, resetsAt}: this month's live voice minutes.
  final Map? voice;
  final String reason;
  bool get ok => token.isNotEmpty;
}

/// What one ?op=run call came back with.
typedef AiRunAnswer = ({Map? result, Map? status, bool quota});

/// AI_CLOUD_TIMEOUT_MS: a stalled network gives up, never waits for ever.
const kAiCloudTimeout = Duration(seconds: 36);

/// The server's AI+ calls.
class AiPlusApi {
  AiPlusApi({http.Client? client, this.base = kAiEndpoint})
    : client = client ?? http.Client();
  final http.Client client;
  final String base;

  /// POST ?op=verify-sub. `{ok:false, error}` on any failure, never throws.
  Future<Map<String, Object?>> verifySub(Map<String, Object?> payload) async {
    try {
      final r = await client.post(
        Uri.parse('$base?op=verify-sub'),
        headers: const {'Content-Type': 'application/json'},
        body: jsonEncode(payload),
      );
      Object? data;
      try {
        data = jsonDecode(r.body);
      } catch (_) {}
      final ok =
          r.statusCode >= 200 &&
          r.statusCode < 300 &&
          data is Map &&
          data['ok'] == true &&
          _str(data['subToken']).isNotEmpty;
      if (!ok) {
        final err = data is Map ? _str(data['error']) : '';
        return {
          'ok': false,
          'error': err.isNotEmpty ? err : 'http-${r.statusCode}',
        };
      }
      return data.cast<String, Object?>();
    } catch (_) {
      return {'ok': false, 'error': 'offline'};
    }
  }

  /// POST ?op=run {task, input, quality}: the task's raw result (checked by
  /// the caller), the status the server sends along, and whether this
  /// month's limit was hit. Never throws.
  Future<AiRunAnswer> run(
    String task,
    Map<String, Object?> input, {
    required String quality,
    required Map<String, String> headers,
    Duration timeout = kAiCloudTimeout,
  }) async {
    try {
      final r = await client
          .post(
            Uri.parse('$base?op=run'),
            headers: {'Content-Type': 'application/json', ...headers},
            body: jsonEncode({
              'task': task,
              'input': input,
              'quality': quality,
            }),
          )
          .timeout(timeout);
      Object? data;
      try {
        data = jsonDecode(r.body);
      } catch (_) {}
      final status = data is Map && data['status'] is Map
          ? data['status'] as Map
          : null;
      if (r.statusCode == 429 &&
          data is Map &&
          (data['error'] == 'quota' || data['reason'] == 'quota')) {
        return (result: null, status: status, quota: true);
      }
      final ok =
          r.statusCode >= 200 &&
          r.statusCode < 300 &&
          data is Map &&
          data['ok'] == true &&
          data['result'] != null;
      return (
        result: ok
            ? (data['result'] is Map ? data['result'] as Map : null)
            : null,
        status: status,
        quota: false,
      );
    } catch (_) {
      return (result: null, status: null, quota: false);
    }
  }

  /// POST ?op=live {input}: a single-use Gemini Live token for Talk with
  /// Kira (one voice minute charged), or why not: `quota` (no minutes left
  /// this month), `denied` (no tier for it) or `offline`. Never throws.
  Future<LiveStart> live(
    Map<String, Object?> input, {
    required Map<String, String> headers,
  }) async {
    try {
      final r = await client
          .post(
            Uri.parse('$base?op=live'),
            headers: {'Content-Type': 'application/json', ...headers},
            body: jsonEncode({'input': input}),
          )
          .timeout(const Duration(seconds: 15));
      Object? data;
      try {
        data = jsonDecode(r.body);
      } catch (_) {}
      final voice = data is Map && data['voice'] is Map
          ? data['voice'] as Map
          : null;
      if (r.statusCode == 429 && data is Map && data['reason'] == 'quota') {
        return LiveStart(reason: 'quota', voice: voice);
      }
      if (r.statusCode == 401 || r.statusCode == 403) {
        return const LiveStart(reason: 'denied');
      }
      if (r.statusCode == 200 &&
          data is Map &&
          data['ok'] == true &&
          _str(data['token']).isNotEmpty &&
          _str(data['url']).startsWith('wss://') &&
          data['setup'] is Map) {
        return LiveStart(
          token: _str(data['token']),
          url: _str(data['url']),
          setup: (data['setup'] as Map).cast<String, Object?>(),
          maxSeconds: data['maxSeconds'] is num
              ? (data['maxSeconds'] as num).toInt()
              : 60,
          voice: voice,
        );
      }
      return LiveStart(reason: 'upstream', voice: voice);
    } catch (_) {
      return const LiveStart(reason: 'offline');
    }
  }

  /// POST ?op=live-tick: one more voice minute. `ok` false at the month's
  /// limit (or when the server can't be reached: the call ends either way).
  Future<({bool ok, Map? voice})> liveTick(Map<String, String> headers) async {
    try {
      final r = await client
          .post(
            Uri.parse('$base?op=live-tick'),
            headers: {'Content-Type': 'application/json', ...headers},
            body: '{}',
          )
          .timeout(const Duration(seconds: 12));
      Object? data;
      try {
        data = jsonDecode(r.body);
      } catch (_) {}
      return (
        ok: r.statusCode == 200 && data is Map && data['ok'] == true,
        voice: data is Map && data['voice'] is Map
            ? data['voice'] as Map
            : null,
      );
    } catch (_) {
      return (ok: false, voice: null);
    }
  }

  /// GET ?op=status: the status map, or null. A "reverify-required" answer
  /// still carries the (inactive) status, returned with [reverify].
  Future<({Map? status, bool reverify})> status(
    Map<String, String> headers,
  ) async {
    try {
      final r = await client.get(
        Uri.parse('$base?op=status'),
        headers: headers,
      );
      final data = jsonDecode(r.body);
      if (data is! Map) return (status: null, reverify: false);
      final s = data['status'] is Map ? data['status'] as Map : null;
      if (r.statusCode >= 200 && r.statusCode < 300 && s != null) {
        return (status: s, reverify: false);
      }
      if (data['error'] == 'reverify-required' && s != null) {
        return (status: s, reverify: true);
      }
    } catch (_) {}
    return (status: null, reverify: false);
  }
}

/// AI+ for one vault: store offers, buying, the server check, status.
class AiPlusController extends ChangeNotifier {
  AiPlusController({
    required this.vault,
    required this.store,
    required this.api,
    required this.ios,
    required this.account,
    DateTime Function()? clock,
    this.verifyTimeout = const Duration(seconds: 45),
  }) : _clock = clock ?? DateTime.now {
    _sub = store.purchases.listen(_onPurchases);
  }

  final VaultController vault;
  final ProStore store;
  final AiPlusApi api;
  final bool ios;

  /// The purchase binding (`purchaseId`), shared with Pro.
  final String Function() account;
  final DateTime Function() _clock;
  final Duration verifyTimeout;
  late final StreamSubscription<List<StorePurchase>> _sub;

  List<StoreOffer> offers = const [];
  bool _restoring = false;
  Completer<BuyResult>? _settle;
  String? _pendingSku;
  final Set<Future<void>> _verifying = {};

  /// aiLastVerifyFailure: "" after a good check.
  String lastError = '';

  int get _now => _clock().millisecondsSinceEpoch;
  Json get _raw => vault.state.raw;
  bool get proOwner => jsTruthy(_raw['pro']);
  bool get active => aiSubIsActive(_raw['aiSub'], _now);

  /// Settings → "Use AI+" (#ai-cloud-toggle): the caller shows the
  /// disclosure before the first time on.
  Future<void> setCloud(bool on) async {
    _raw['aiPlusEnabled'] = on;
    if (on) _raw['aiPlusDisclosureSeen'] = true;
    await vault.save();
    notifyListeners();
  }

  /// setAiCloudQuality.
  Future<void> setQuality(String q) async {
    _raw['aiQuality'] = kAiQualityWeights.containsKey(q) ? q : 'fast';
    await vault.save();
    notifyListeners();
  }

  Future<void> loadOffers() async {
    try {
      offers = await store.offers(
        ios ? {kAiIosMonthly, kAiIosYearly} : {kAiAndroidSku},
      );
    } catch (_) {
      offers = const [];
    }
    notifyListeners();
  }

  StoreOffer? offerFor(String plan) {
    if (!ios) return pickPlayOffer(offers, plan, proOwner: proOwner);
    final sku = aiSkuFor(plan, ios: true);
    for (final o in offers) {
      if (o.sku == sku) return o;
    }
    return null;
  }

  /// aiStoreLocalizedPrice, else aiPriceLabel.
  String priceLabel(String plan) {
    final o = offerFor(plan);
    if (o != null && o.price.isNotEmpty) {
      return '${o.price}/${plan == 'yearly' ? 'year' : 'month'}';
    }
    // The loyalty rate is a Play offer; the App Store has one price.
    return aiPriceLabel(plan, proOwner: proOwner && !ios);
  }

  /// purchaseAiSubscription: resolves once the server has confirmed it (or
  /// it failed), not when the store's sheet closes.
  Future<BuyResult> buy(String plan) async {
    if (_settle != null) {
      return BuyResult.failed(tr('A purchase is already in progress.'));
    }
    if (offers.isEmpty) await loadOffers();
    final offer = offerFor(plan);
    if (offer == null) {
      return BuyResult.failed(
        tr("Subscription isn't available from the store yet."),
      );
    }
    final settle = _settle = Completer<BuyResult>();
    _pendingSku = offer.sku;
    bool started;
    try {
      started = await store.buyOffer(offer, account: account());
    } catch (e) {
      if (RegExp(
        'ALREADY_OWNED|alreadyOwned',
        caseSensitive: false,
      ).hasMatch('$e')) {
        // An earlier purchase that wasn't confirmed: confirm that one.
        unawaited(restore());
        return _timed(settle);
      }
      started = false;
    }
    if (!started) {
      _settleWith(
        BuyResult.failed(
          tr("The purchase didn't go through. Please try again."),
        ),
      );
    }
    return _timed(settle);
  }

  Future<BuyResult> _timed(Completer<BuyResult> c) => c.future.timeout(
    verifyTimeout,
    onTimeout: () {
      _settle = null;
      _pendingSku = null;
      return BuyResult.failed(
        tr('Verification timed out. Tap Restore if you completed the payment.'),
      );
    },
  );

  void _settleWith(BuyResult r) {
    final s = _settle;
    _settle = null;
    _pendingSku = null;
    if (s != null && !s.isCompleted) s.complete(r);
  }

  /// Restore purchases: every AI+ report is sent, then waited for.
  Future<void> restore() async {
    _restoring = true;
    try {
      await store.restore(account: account());
      await Future<void>.delayed(const Duration(milliseconds: 600));
      await Future.wait(_verifying.toList());
    } finally {
      _restoring = false;
    }
  }

  Future<void> _onPurchases(List<StorePurchase> list) async {
    for (final p in list) {
      if (!kAiSkus.contains(p.sku)) continue;
      final waiting =
          _settle != null && (_pendingSku == null || _pendingSku == p.sku);
      if (p.failed) {
        if (waiting) {
          final owned = RegExp(
            'ALREADY_OWNED|alreadyOwned',
            caseSensitive: false,
          ).hasMatch(p.message ?? '');
          if (owned) {
            unawaited(restore());
          } else {
            _settleWith(
              p.cancelled
                  ? const BuyResult.cancelled()
                  : BuyResult.failed(
                      tr("The purchase didn't go through. Please try again."),
                    ),
            );
          }
        }
        continue;
      }
      final run = handle(p, restoring: _restoring || p.restored);
      _verifying.add(run);
      try {
        await run;
      } finally {
        _verifying.remove(run);
      }
    }
  }

  /// handleAiSubscriptionReceipt: one AI+ transaction.
  Future<void> handle(StorePurchase p, {bool restoring = false}) async {
    final waiting =
        _settle != null &&
        (_pendingSku == null || _pendingSku == p.sku) &&
        !p.acknowledged;
    if (!aiNeedsVerify(_raw, p, nowMs: _now, restoring: restoring)) {
      await store.finish(p);
      if (waiting) _settleWith(const BuyResult.ok());
      return;
    }
    final plan = p.sku;
    final sub = _raw['aiSub'] is Map ? _raw['aiSub'] as Map : const {};
    final payload = <String, Object?>{
      'platform': ios ? 'ios' : 'android',
      'plan': plan,
      'signedTransactionInfo': p.jws,
      'purchaseToken': p.token,
      'transactionId': p.id,
      'slotId': _str(sub['slotId']),
      'accountToken': account(),
      'deviceLabel': ios ? 'iPhone' : 'Android',
    };
    final res = await api.verifySub(payload);
    final ok = res['ok'] == true;
    if (ok) {
      final now = _now;
      _raw['aiSub'] = {
        ...(_raw['aiSub'] is Map
            ? (_raw['aiSub'] as Map).cast<String, Object?>()
            : const <String, Object?>{}),
        'subToken': res['subToken'],
        'slotId': res['slotId'],
        'lastTxId': aiTxId(p),
        'verifiedAt': now,
        'recheckAt': jsTruthy(res['recheck']) ? now + kAiRecheckMs : 0,
      };
      if (res['status'] is Map) aiMergeStatus(_raw, res['status'] as Map, now);
      await vault.save();
    }
    final error = ok ? '' : _str(res['error']);
    final ended = !ok && kAiEndedErrors.contains(error);
    // Never acknowledge a Play purchase after a failure that may pass (offline,
    // 5xx): Play would neither refund nor re-deliver it. StoreKit 2 reports
    // the entitlement again at launch, so the iPhone always finishes.
    if (ok || ended || ios) await store.finish(p);
    if (ended) {
      final s = _raw['aiSub'];
      if (s is Map && _str(s['subToken']).isNotEmpty) {
        await fetchStatus();
      } else if (s is Map) {
        _raw['aiSub'] = {...s.cast<String, Object?>(), 'active': false};
        await vault.save();
      }
    }
    lastError = ok ? '' : (error.isEmpty ? 'verify-failed' : error);
    if (waiting) {
      _settleWith(
        ok ? const BuyResult.ok() : BuyResult.failed(aiVerifyErrorText(error)),
      );
    }
    notifyListeners();
  }

  /// aiFetchStatus: this month's figures from the server.
  Future<Map?> fetchStatus() async {
    final h = aiAuthHeaders(_raw, _now);
    if (h.isEmpty) return null;
    final r = await api.status(h);
    if (r.status == null) return null;
    aiMergeStatus(_raw, r.status!, _now);
    await vault.save();
    notifyListeners();
    return r.reverify ? null : r.status;
  }

  @override
  void dispose() {
    _sub.cancel();
    super.dispose();
  }
}
