/// Duitful Pro (app/pro.js): the trial, the price, the paywall's words and
/// unlocking from a store purchase or a web licence. Pure: the store and
/// the sheets live beside it.
library;

import 'dart:convert';

import '../data/js.dart';
import '../data/offered.dart';
import '../data/state.dart';
import '../data/tier.dart';
import '../i18n.dart';

export '../data/tier.dart' show isPro, isTrialActive, kTrialDays;

/// PRODUCT_ID: the lifetime non-consumable on both stores.
const kProProduct = 'duitful_pro';

/// PRO_PRICE_LABEL.
const kProPriceLabel = 'RM 19.90';

class Promo {
  const Promo({
    required this.code,
    required this.sku,
    required this.label,
    required this.priceLabel,
    required this.expires,
  });
  final String code;
  final String sku;
  final String label;
  final String priceLabel;

  /// Last day, 'YYYY-MM-DD'.
  final String expires;
}

/// PROMO_CODES. Each SKU also exists in Play Console at that price.
const kPromoCodes = {
  'LAUNCH100': Promo(
    code: 'LAUNCH100',
    sku: 'duitful_pro_launch',
    label: 'Launch price',
    priceLabel: 'RM 14.90',
    expires: '2027-05-14',
  ),
};

/// PRO_SKUS: what unlocks Pro.
final kProSkus = {kProProduct, for (final p in kPromoCodes.values) p.sku};

/// lookupPromoCode: a live code (case and spaces ignored), else null.
Promo? lookupPromo(String raw, DateTime now) {
  final p = kPromoCodes[raw.trim().toUpperCase()];
  if (p == null) return null;
  final end = DateTime.tryParse('${p.expires}T23:59:59');
  if (end != null && now.isAfter(end)) return null;
  return p;
}

/// "Launch price until 14 May 2027".
String promoLabelText(Promo p) {
  final m = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$').firstMatch(p.expires);
  const months = [
    'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', //
    'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
  ];
  final label = tr(p.label);
  if (m == null) return label;
  final date = '${int.parse(m[3]!)} ${months[int.parse(m[2]!) - 1]} ${m[1]}';
  return tr('{label} until {date}', {'label': label, 'date': date});
}

/// canStartTrial: offered once, to someone who isn't Pro and never had one.
bool canStartTrial(Json raw) =>
    !jsTruthy(raw['pro']) && finiteOr0(raw['proTrialStartedAt']) == 0;

/// startProTrial's change to the state; false when it can't start.
bool startTrial(Json raw, DateTime now) {
  if (!canStartTrial(raw)) return false;
  raw['proTrialStartedAt'] = now.millisecondsSinceEpoch;
  return true;
}

/// trialDaysLeft: at least 1 while it runs.
int trialDaysLeft(Json raw, DateTime now) {
  final ms = now.millisecondsSinceEpoch;
  if (!isTrialActive(raw, ms)) return 0;
  final left = kTrialMs - (ms - finiteOr0(raw['proTrialStartedAt']));
  final d = (left / (24 * 60 * 60 * 1000)).ceil();
  return d < 1 ? 1 : d;
}

/// trialExpired: had a trial, now over.
bool trialExpired(Json raw, DateTime now) =>
    !jsTruthy(raw['pro']) &&
    finiteOr0(raw['proTrialStartedAt']) != 0 &&
    now.millisecondsSinceEpoch - finiteOr0(raw['proTrialStartedAt']) >=
        kTrialMs;

/// Why the paywall opened (PAYWALL_COPY's keys).
enum PaywallFeature {
  general,
  debts,
  installment,
  savings,
  investments,
  ocr,
  statements,
  wallets,
  recurringSplits,
  cloudBackup,
  multiCurrency,
  budgetPools,
  budgetPoolsRollover,
  budgetPoolsOverrides,
}

/// paywallCopy: the line under "Duitful Pro". [backupPlace] is
/// backupPlaceName(): "iCloud or Google Drive" on iPhone, else "Google
/// Drive".
String paywallCopy(
  PaywallFeature f, {
  String backupPlace = 'Google Drive',
}) => switch (f) {
  PaywallFeature.debts => tr('Free tracks {n} debts. Pro tracks every one.', {
    'n': 3,
  }),
  PaywallFeature.installment => tr(
    'Free tracks {n} pay-later plan. Pro tracks every Atome, SPayLater '
    'and Grab PayLater plan.',
    {'n': 1},
  ),
  PaywallFeature.savings => tr(
    "You've hit the free limit of {n} goals. Pro tracks unlimited.",
    {'n': 5},
  ),
  PaywallFeature.investments => tr(
    "You've hit the free limit of {n} investment holdings. Pro tracks "
    'unlimited.',
    {'n': 3},
  ),
  PaywallFeature.ocr => tr(
    "You've used {n} free receipt scans this month. Pro unlocks "
    'unlimited.',
    {'n': 5},
  ),
  PaywallFeature.statements => tr(
    'Free imports 1 statement a month. Pro imports every statement.',
  ),
  PaywallFeature.wallets => tr(
    "Free keeps {n} wallets. Pro keeps every one. Archived wallets don't "
    'count.',
    {'n': 3},
  ),
  PaywallFeature.recurringSplits => tr(
    'Free runs {n} recurring split at a time. Pro runs as many as you '
    'share. One-off splits stay free.',
    {'n': 1},
  ),
  PaywallFeature.cloudBackup => tr(
    'Automatic encrypted backup to {place} is a Pro feature. Back up now '
    'and Export CSV in Settings stay free.',
    {'place': backupPlace},
  ),
  PaywallFeature.multiCurrency => tr('Multi-currency entry is a Pro feature.'),
  PaywallFeature.budgetPools => tr('Multi-pool budgeting is a Pro feature.'),
  PaywallFeature.budgetPoolsRollover => tr(
    'Rollover is a Pro feature — carry unspent budget into the next '
    'month.',
  ),
  PaywallFeature.budgetPoolsOverrides => tr(
    'Per-month limit overrides are a Pro feature.',
  ),
  PaywallFeature.general => tr('Unlock everything. Pay once.'),
};

/// The paywall's list (#paywall-dialog .paywall-features).
List<String> paywallFeatures({required bool iCloud}) => [
  tr('Every debt & pay-later plan (Atome, SPayLater)'),
  iCloud
      ? googleDriveOffered
            ? tr('Automatic encrypted backup to iCloud or Google Drive')
            : tr('Automatic encrypted backup to iCloud')
      : tr('Automatic encrypted backup to Google Drive'),
  tr('Unlimited receipt scans'),
  tr('Budget pools with rollover'),
  tr('Entries in other currencies, converted for you'),
  tr('Unlimited savings goals & investment holdings'),
  tr('Unlimited wallets'),
];

/// A store transaction, as much of it as Pro needs.
class StorePurchase {
  const StorePurchase({
    required this.sku,
    required this.id,
    this.jws = '',
    this.token = '',
    this.restored = false,
    this.acknowledged = false,
    this.failed = false,
    this.cancelled = false,
    this.message,
  });
  final String sku;
  final String id;

  /// Play's purchase token (empty on the iPhone).
  final String token;

  /// The store's sheet ended without a purchase.
  final bool failed;
  final bool cancelled;
  final String? message;

  /// StoreKit 2's signed transaction (empty on Play).
  final String jws;

  /// Re-reported by the store (Restore, or an entitlement at launch).
  final bool restored;

  /// Play has already acknowledged it (never set on the iPhone).
  final bool acknowledged;
}

/// iapJwsPayload: the signed transaction's payload, read (not verified).
Map<String, Object?>? jwsPayload(String jws) {
  final parts = jws.split('.');
  if (parts.length < 2 || parts[1].isEmpty) return null;
  try {
    final j = jsonDecode(
      utf8.decode(base64Url.decode(base64Url.normalize(parts[1]))),
    );
    return j is Map ? j.cast<String, Object?>() : null;
  } catch (_) {
    return null;
  }
}

/// iapTxRevoked: refunded or a Family Sharing revoke.
bool purchaseRevoked(StorePurchase p) =>
    jwsPayload(p.jws)?['revocationDate'] != null;

enum ApplyOutcome { ignored, unlocked, alreadyPro, revoked }

/// onStoreApproved for a Pro SKU: unlock, or lock again after a refund
/// unless a web licence also unlocks it.
ApplyOutcome applyStorePurchase(Json raw, StorePurchase p) {
  if (!kProSkus.contains(p.sku)) return ApplyOutcome.ignored;
  if (purchaseRevoked(p)) {
    if (jsTruthy(raw['pro']) && raw['license'] == null) raw['pro'] = false;
    return ApplyOutcome.revoked;
  }
  if (jsTruthy(raw['pro'])) return ApplyOutcome.alreadyPro;
  raw['pro'] = true;
  return ApplyOutcome.unlocked;
}

/// purchaseIdEnsure: the random id that binds store purchases to this
/// vault (never personal).
String purchaseIdEnsure(Json raw, String Function() newId) {
  final id = raw['purchaseId'];
  if (id is String && id.isNotEmpty) return id;
  return raw['purchaseId'] = newId().toLowerCase();
}
