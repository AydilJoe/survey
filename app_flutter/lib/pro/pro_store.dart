/// Buying Pro from the stores (initIAP / purchasePro / onStoreApproved in
/// app/pro.js). StoreKit 2 on the iPhone, Play Billing on Android, through
/// in_app_purchase. Every transaction is finished; Pro is idempotent, so a
/// re-report at launch or on Restore changes nothing and never shows the
/// welcome again.
library;

import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:in_app_purchase/in_app_purchase.dart';
import 'package:in_app_purchase_android/in_app_purchase_android.dart';

import '../data/vault.dart';
import '../i18n.dart';
import 'pro.dart';

/// The store, as Pro uses it; [InAppProStore] in the app, a fake in tests.
abstract class ProStore {
  /// The store's price for each SKU it sells now; an SKU missing here is
  /// not on sale (storeSellsSku).
  Future<Map<String, String>> prices(Set<String> skus);

  /// Opens the store's sheet; false when it couldn't start.
  Future<bool> buy(String sku, {String? account});
  Future<void> restore({String? account});
  Stream<List<StorePurchase>> get purchases;

  /// Mark a transaction finished.
  Future<void> finish(StorePurchase p);

  /// Subscription prices: one per Play base plan / offer, one per iPhone
  /// product.
  Future<List<StoreOffer>> offers(Set<String> skus);
  Future<bool> buyOffer(StoreOffer offer, {String? account});
}

/// A subscription the store sells: Play's base plan (`monthly`, `yearly`)
/// and offer (`pro-monthly` for Pro owners), or an iPhone product.
class StoreOffer {
  const StoreOffer({
    required this.sku,
    required this.price,
    this.basePlan = '',
    this.offerId = '',
    this.handle,
  });
  final String sku;
  final String price;
  final String basePlan;
  final String offerId;

  /// The plugin's own product object, to buy with.
  final Object? handle;
}

/// How a "Unlock Pro" tap ended.
class BuyResult {
  const BuyResult.ok() : ok = true, cancelled = false, message = null;
  const BuyResult.cancelled() : ok = false, cancelled = true, message = null;
  const BuyResult.failed(this.message) : ok = false, cancelled = false;
  final bool ok;
  final bool cancelled;
  final String? message;
}

class InAppProStore implements ProStore {
  InAppProStore() : _iap = InAppPurchase.instance;
  final InAppPurchase _iap;
  final Map<String, ProductDetails> _products = {};
  final Map<String, PurchaseDetails> _pending = {};
  final _out = StreamController<List<StorePurchase>>.broadcast();
  StreamSubscription<List<PurchaseDetails>>? _sub;

  void _listen() {
    _sub ??= _iap.purchaseStream.listen((list) {
      final out = <StorePurchase>[];
      for (final d in list) {
        if (d.status == PurchaseStatus.pending) continue;
        final id = d.purchaseID ?? '${d.productID}:${d.transactionDate}';
        if (d.status == PurchaseStatus.error ||
            d.status == PurchaseStatus.canceled) {
          out.add(
            StorePurchase(
              sku: d.productID,
              id: id,
              failed: true,
              cancelled: d.status == PurchaseStatus.canceled,
              message: d.error?.message,
            ),
          );
          if (d.pendingCompletePurchase) _iap.completePurchase(d);
          continue;
        }
        _pending[id] = d;
        out.add(
          StorePurchase(
            sku: d.productID,
            id: id,
            jws: defaultTargetPlatform == TargetPlatform.iOS
                ? d.verificationData.serverVerificationData
                : '',
            token: defaultTargetPlatform == TargetPlatform.android
                ? d.verificationData.serverVerificationData
                : '',
            restored: d.status == PurchaseStatus.restored,
            acknowledged:
                d is GooglePlayPurchaseDetails &&
                d.billingClientPurchase.isAcknowledged,
          ),
        );
      }
      if (out.isNotEmpty) _out.add(out);
    });
  }

  @override
  Stream<List<StorePurchase>> get purchases {
    _listen();
    return _out.stream;
  }

  @override
  Future<Map<String, String>> prices(Set<String> skus) async {
    _listen();
    if (!await _iap.isAvailable()) return const {};
    final r = await _iap.queryProductDetails(skus);
    for (final p in r.productDetails) {
      _products[p.id] = p;
    }
    return {for (final p in r.productDetails) p.id: p.price};
  }

  @override
  Future<bool> buy(String sku, {String? account}) async {
    _listen();
    var p = _products[sku];
    if (p == null) {
      await prices({sku});
      p = _products[sku];
    }
    if (p == null) return false;
    return _iap.buyNonConsumable(
      purchaseParam: PurchaseParam(
        productDetails: p,
        applicationUserName: account,
      ),
    );
  }

  @override
  Future<void> restore({String? account}) {
    _listen();
    return _iap.restorePurchases(applicationUserName: account);
  }

  @override
  Future<void> finish(StorePurchase p) async {
    final d = _pending.remove(p.id);
    if (d != null && d.pendingCompletePurchase) await _iap.completePurchase(d);
  }

  @override
  Future<List<StoreOffer>> offers(Set<String> skus) async {
    _listen();
    if (!await _iap.isAvailable()) return const [];
    final r = await _iap.queryProductDetails(skus);
    final out = <StoreOffer>[];
    for (final p in r.productDetails) {
      var base = '', offer = '', price = p.price;
      if (p is GooglePlayProductDetails && p.subscriptionIndex != null) {
        final o =
            p.productDetails.subscriptionOfferDetails![p.subscriptionIndex!];
        base = o.basePlanId;
        offer = o.offerId ?? '';
        // The first paid phase, not a free-trial phase.
        for (final ph in o.pricingPhases) {
          if (ph.priceAmountMicros > 0) {
            price = ph.formattedPrice;
            break;
          }
        }
      }
      out.add(
        StoreOffer(
          sku: p.id,
          price: price,
          basePlan: base,
          offerId: offer,
          handle: p,
        ),
      );
    }
    return out;
  }

  @override
  Future<bool> buyOffer(StoreOffer offer, {String? account}) {
    _listen();
    final p = offer.handle;
    if (p is! ProductDetails) return Future.value(false);
    final param = p is GooglePlayProductDetails
        ? GooglePlayPurchaseParam(
            productDetails: p,
            applicationUserName: account,
            offerToken: p.subscriptionIndex == null
                ? null
                : p
                      .productDetails
                      .subscriptionOfferDetails![p.subscriptionIndex!]
                      .offerIdToken,
          )
        : PurchaseParam(productDetails: p, applicationUserName: account);
    return _iap.buyNonConsumable(purchaseParam: param);
  }
}

/// Pro for one vault: the store's prices, buying, restoring, licences.
class ProController extends ChangeNotifier {
  ProController({
    required this.vault,
    required this.store,
    required this.ios,
    DateTime Function()? clock,
    Random? random,
    this.verifyTimeout = const Duration(seconds: 30),
  }) : _clock = clock ?? DateTime.now,
       _random = random ?? Random.secure() {
    _sub = store.purchases.listen(_onPurchases);
  }

  final VaultController vault;
  final ProStore store;

  /// The iPhone sells one price, no codes (App Store 3.1.1).
  final bool ios;
  final DateTime Function() _clock;
  final Random _random;
  final Duration verifyTimeout;
  late final StreamSubscription<List<StorePurchase>> _sub;

  Map<String, String> storePrices = const {};
  bool _restoring = false;
  Completer<BuyResult>? _settle;
  String? _pendingSku;

  /// Set after a purchase nobody on screen was waiting for (Ask to Buy
  /// approved later): the shell shows the welcome once and clears it.
  bool welcomeDue = false;

  Future<void> loadPrices() async {
    try {
      storePrices = await store.prices(kProSkus);
    } catch (_) {
      storePrices = const {};
    }
    notifyListeners();
  }

  bool get pro => isPro(vault.state.raw, _clock().millisecondsSinceEpoch);

  /// launchPriceApplies: the Android launch SKU the store really sells.
  Promo? get launchPromo {
    if (ios) return null;
    final p = lookupPromo('LAUNCH100', _clock());
    return p != null && storePrices.containsKey(p.sku) ? p : null;
  }

  /// proPriceLabel: the price this person sees.
  String get priceLabel =>
      launchPromo?.priceLabel ?? storePrices[kProProduct] ?? kProPriceLabel;

  String _newId() {
    final b = List<int>.generate(16, (_) => _random.nextInt(256));
    b[6] = (b[6] & 0x0f) | 0x40;
    b[8] = (b[8] & 0x3f) | 0x80;
    final h = b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();
    return '${h.substring(0, 8)}-${h.substring(8, 12)}-${h.substring(12, 16)}-'
        '${h.substring(16, 20)}-${h.substring(20)}';
  }

  String account() {
    final had = vault.state.raw['purchaseId'];
    final id = purchaseIdEnsure(vault.state.raw, _newId);
    if (had != id) vault.save();
    return id;
  }

  /// purchasePro: resolves with the real outcome (approved or failed),
  /// not when the store's sheet closes.
  Future<BuyResult> buy({Promo? promo}) async {
    if (_settle != null) {
      return BuyResult.failed(tr('A purchase is already in progress.'));
    }
    final sku = promo?.sku ?? kProProduct;
    final settle = _settle = Completer<BuyResult>();
    _pendingSku = sku;
    bool started;
    try {
      started = await store.buy(sku, account: account());
    } catch (e) {
      started = false;
    }
    if (!started) {
      _settle = null;
      _pendingSku = null;
      return BuyResult.failed(
        sku == kProProduct
            ? tr(
                "Pro isn't available from the store yet. Restart the app and "
                'try again. (Store: {info})',
                {'info': 'no product'},
              )
            : tr(
                "The launch price isn't available right now. Unlock Pro is "
                '{price}. Tap it again to buy.',
                {'price': kProPriceLabel},
              ),
      );
    }
    return settle.future.timeout(
      verifyTimeout,
      onTimeout: () {
        _settle = null;
        _pendingSku = null;
        return BuyResult.failed(
          tr(
            'Verification timed out. Tap Restore if you completed the payment.',
          ),
        );
      },
    );
  }

  void _settleWith(BuyResult r) {
    final s = _settle;
    _settle = null;
    _pendingSku = null;
    if (s != null && !s.isCompleted) s.complete(r);
  }

  /// Restore purchase: whatever it reports is a restore.
  Future<void> restore() async {
    _restoring = true;
    try {
      await store.restore(account: account());
      // The store reports on the stream; give it a moment.
      await Future<void>.delayed(const Duration(milliseconds: 600));
    } finally {
      _restoring = false;
    }
  }

  Future<void> _onPurchases(List<StorePurchase> list) async {
    for (final p in list) {
      if (!kProSkus.contains(p.sku)) {
        // AI+ and anything else: finished elsewhere (or here, if unknown).
        if (!p.sku.startsWith('duitful_ai')) await store.finish(p);
        continue;
      }
      final waiting =
          _settle != null && (_pendingSku == null || _pendingSku == p.sku);
      if (p.failed) {
        if (waiting) {
          _settleWith(
            p.cancelled
                ? const BuyResult.cancelled()
                : BuyResult.failed(
                    p.message ?? tr('Purchase failed. Try again.'),
                  ),
          );
        }
        continue;
      }
      final fresh = !_restoring && !p.restored;
      final out = applyStorePurchase(vault.state.raw, p);
      if (out == ApplyOutcome.unlocked || out == ApplyOutcome.revoked) {
        await vault.save();
      }
      await store.finish(p);
      if (out == ApplyOutcome.revoked) {
        if (waiting) {
          _settleWith(BuyResult.failed(tr('Purchase failed. Try again.')));
        }
      } else if (waiting && !p.restored) {
        _settleWith(const BuyResult.ok());
      } else if (fresh && out == ApplyOutcome.unlocked) {
        welcomeDue = true;
      }
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _sub.cancel();
    super.dispose();
  }
}
