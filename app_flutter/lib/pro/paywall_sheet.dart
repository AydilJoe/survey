/// The paywall (#paywall-dialog), the licence sheet, the Pro welcome, the
/// "See Pro" line under a free limit and Settings → Duitful Pro.
library;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../add/sheet_parts.dart' show SheetFrame, fieldBox, showDuitfulSheet;
import '../i18n.dart';
import '../kira/kira_thanks.dart';
import '../theme/theme.dart';
import '../theme/tokens.dart';
import '../widgets/buttons.dart';
import '../widgets/glyphs.dart';
import '../widgets/ledger_card.dart';
import 'license.dart';
import 'pro.dart';
import 'pro_store.dart';
import '../usage/usage.dart' show track, usageSnake;

/// The app's Pro, set in main; null in tests that don't need it.
ProController? proHub;

void _say(BuildContext context, String text) {
  ScaffoldMessenger.maybeOf(context)
    ?..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text)));
}

/// openPaywall. Resolves once the sheet closes.
Future<void> openPaywall(
  BuildContext context,
  PaywallFeature feature, {
  ProController? pro,
}) async {
  final p = pro ?? proHub;
  if (p == null) return;
  track('paywall_open', {'feature': usageSnake(feature.name)});
  if (p.storePrices.isEmpty) p.loadPrices();
  await showDuitfulSheet<void>(
    context,
    (_) => PaywallSheet(pro: p, feature: feature),
  );
  if (p.pro && p.welcomeDue && context.mounted) {
    p.welcomeDue = false;
    await showProWelcome(context);
  }
}

class PaywallSheet extends StatefulWidget {
  const PaywallSheet({super.key, required this.pro, required this.feature});
  final ProController pro;
  final PaywallFeature feature;

  @override
  State<PaywallSheet> createState() => _PaywallSheetState();
}

class _PaywallSheetState extends State<PaywallSheet> {
  ProController get _p => widget.pro;
  bool _busy = false;
  String? _status;
  bool _codeOpen = false;
  Promo? _typed;
  final _code = TextEditingController();

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  Promo? get _promo => _typed ?? _p.launchPromo;

  Future<void> _buy() async {
    setState(() {
      _busy = true;
      _status = null;
    });
    final wait = KiraWait.show(context);
    track('purchase_start', {'product': 'pro'});
    final BuyResult r;
    try {
      r = await _p.buy(promo: _promo);
    } finally {
      wait.close();
    }
    if (r.ok) {
      track('purchase_done', {'product': 'pro'});
    } else if (!r.cancelled) {
      track('purchase_fail', {'product': 'pro'});
    }
    if (!mounted) return;
    setState(() => _busy = false);
    if (r.ok) {
      Navigator.of(context).pop();
      _p.welcomeDue = true;
    } else if (!r.cancelled) {
      setState(() => _status = r.message ?? tr('Purchase failed. Try again.'));
    }
  }

  Future<void> _restore() async {
    setState(() {
      _busy = true;
      _status = null;
    });
    final was = _p.pro;
    await _p.restore();
    if (!mounted) return;
    setState(() => _busy = false);
    if (_p.pro && !was) {
      Navigator.of(context).pop();
      _say(context, tr('Pro restored. Welcome back!'));
    } else {
      setState(() => _status = noPurchaseText(ios: _p.ios));
    }
  }

  void _trial() {
    final v = _p.vault;
    if (!startTrial(v.state.raw, DateTime.now())) return;
    track('trial_start', {'product': 'pro'});
    v.save();
    Navigator.of(context).pop();
    _say(
      context,
      tr(
        'Pro trial started. It ends in {n} days. Nothing is charged, and '
        'nothing you add is deleted afterwards.',
        {'n': kTrialDays},
      ),
    );
  }

  void _applyCode() {
    final p = lookupPromo(_code.text, DateTime.now());
    setState(() {
      if (p == null) {
        _status = tr('Code not recognised, or it has expired.');
      } else if (!_p.storePrices.containsKey(p.sku)) {
        _status = tr(
          "{code} isn't available in the store right now. Unlock Pro is "
          '{price}.',
          {'code': p.code, 'price': kProPriceLabel},
        );
      } else {
        _typed = p;
        _codeOpen = false;
        _status = tr('✓ {code} applied — {label}', {
          'code': p.code,
          'label': promoLabelText(p),
        });
      }
    });
  }

  Future<void> _license() async {
    final ok = await showLicenseSheet(context, _p);
    if (ok && mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final c = DuitfulColors.of(context);
    return ListenableBuilder(
      listenable: _p,
      builder: (context, _) {
        final promo = _promo;
        final place = _p.ios ? 'iCloud' : 'Google Drive';
        Widget link(String label, Key key, VoidCallback? onTap) => TextButton(
          key: key,
          onPressed: _busy ? null : onTap,
          child: Text(label, style: DuitfulType.label(c, size: 14)),
        );
        return SheetFrame(
          key: const Key('paywall'),
          title: 'Duitful Pro',
          closeKey: const Key('paywall-x'),
          children: [
            Text(
              paywallCopy(widget.feature, backupPlace: place),
              key: const Key('paywall-reason'),
              style: DuitfulType.body(c, size: 15.2),
            ),
            const SizedBox(height: 12),
            for (final f in paywallFeatures(iCloud: _p.ios))
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(Icons.check_rounded, size: 18, color: c.gain),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(f, style: DuitfulType.label(c, size: 14.4)),
                    ),
                  ],
                ),
              ),
            const SizedBox(height: 12),
            Text(
              promo?.priceLabel ?? _p.priceLabel,
              key: const Key('paywall-price'),
              style: DuitfulType.title(c).copyWith(fontSize: 26),
            ),
            Text(
              promo != null
                  ? tr('{label} · one-time', {'label': promoLabelText(promo)})
                  : tr('one-time · no subscription'),
              style: DuitfulType.label(c, size: 13),
            ),
            const SizedBox(height: 14),
            DuitfulButton(
              key: const Key('paywall-buy'),
              label: promo != null
                  ? tr('Unlock Pro — {price}', {'price': promo.priceLabel})
                  : tr('Unlock Pro'),
              onPressed: _busy ? null : _buy,
            ),
            if (canStartTrial(_p.vault.state.raw)) ...[
              const SizedBox(height: 8),
              DuitfulButton(
                key: const Key('paywall-trial'),
                label: tr('Try Pro free for {n} days', {'n': kTrialDays}),
                look: ButtonLook.ghost,
                onPressed: _busy ? null : _trial,
              ),
            ],
            const SizedBox(height: 8),
            DuitfulButton(
              key: const Key('paywall-later'),
              label: tr('Maybe later'),
              look: ButtonLook.ghost,
              onPressed: () => Navigator.of(context).pop(),
            ),
            const SizedBox(height: 6),
            Wrap(
              alignment: WrapAlignment.center,
              children: [
                if (!_p.ios)
                  link(
                    _typed != null
                        ? tr('Remove {code}', {'code': _typed!.code})
                        : tr('Have a promo code?'),
                    const Key('paywall-code-toggle'),
                    () => setState(() {
                      if (_typed != null) {
                        _typed = null;
                        _status = null;
                      } else {
                        _codeOpen = !_codeOpen;
                      }
                    }),
                  ),
                link(
                  tr('Restore purchase'),
                  const Key('paywall-restore'),
                  _restore,
                ),
                // Apple 3.1.1: an iPhone app may not unlock with a license key.
                if (!_p.ios)
                  link(
                    tr('I have a license key'),
                    const Key('paywall-license'),
                    _license,
                  ),
              ],
            ),
            if (_codeOpen)
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      key: const Key('paywall-code'),
                      controller: _code,
                      textCapitalization: TextCapitalization.characters,
                      autocorrect: false,
                      decoration: fieldBox(c, hint: tr('Enter code')),
                      onSubmitted: (_) => _applyCode(),
                    ),
                  ),
                  const SizedBox(width: 8),
                  DuitfulButton(
                    key: const Key('paywall-code-apply'),
                    label: tr('Apply'),
                    onPressed: _applyCode,
                  ),
                ],
              ),
            if (_status != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Semantics(
                  liveRegion: true,
                  child: Text(
                    _status!,
                    key: const Key('paywall-status'),
                    style: DuitfulType.label(c, size: 13.5),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

/// openLicenseDialog: paste the key from the web checkout's email.
Future<bool> showLicenseSheet(BuildContext context, ProController pro) async {
  final ok = await showDuitfulSheet<bool>(
    context,
    (_) => _LicenseSheet(pro: pro),
  );
  if (ok == true && context.mounted) await showProWelcome(context);
  return ok == true;
}

class _LicenseSheet extends StatefulWidget {
  const _LicenseSheet({required this.pro});
  final ProController pro;
  @override
  State<_LicenseSheet> createState() => _LicenseSheetState();
}

class _LicenseSheetState extends State<_LicenseSheet> {
  final _key = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _key.dispose();
    super.dispose();
  }

  Future<void> _activate() async {
    final now = DateTime.now();
    try {
      final payload = verifyLicense(_key.text, now);
      final v = widget.pro.vault;
      applyLicense(v.state.raw, _key.text, payload, now);
      await v.save();
      if (mounted) Navigator.of(context).pop(true);
    } on LicenseError catch (e) {
      setState(() => _error = tr(e.message));
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = DuitfulColors.of(context);
    return SheetFrame(
      key: const Key('license-sheet'),
      title: tr('Activate Duitful Pro'),
      closeKey: const Key('license-x'),
      children: [
        Text(
          tr('Paste your license key.'),
          style: DuitfulType.label(c, size: 14),
        ),
        const SizedBox(height: 10),
        TextField(
          key: const Key('license-key'),
          controller: _key,
          maxLines: 3,
          minLines: 2,
          autocorrect: false,
          decoration: fieldBox(c),
        ),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              _error!,
              key: const Key('license-error'),
              style: DuitfulType.label(c, color: c.danger),
            ),
          ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          children: [
            DuitfulButton(
              key: const Key('license-paste'),
              label: tr('Paste'),
              look: ButtonLook.ghost,
              onPressed: () async {
                final d = await Clipboard.getData(Clipboard.kTextPlain);
                if (d?.text != null) _key.text = d!.text!.trim();
              },
            ),
            DuitfulButton(
              key: const Key('license-activate'),
              label: tr('Verify & unlock'),
              onPressed: _activate,
            ),
          ],
        ),
      ],
    );
  }
}

/// openProWelcome: once, after a genuinely new purchase or licence —
/// Kira dances and bows (ensureProCelebrateBlock).
Future<void> showProWelcome(BuildContext context) => showProCelebrate(context);

/// The Restore answer when the store had nothing (per store's account).
String noPurchaseText({required bool ios}) => ios
    ? tr(
        'No previous purchase found for this Apple ID. If you bought Pro '
        'with a different Apple ID, sign in with it in Settings → your name '
        '→ Media & Purchases, then try again.',
      )
    : tr(
        'No previous purchase found for this account. If you bought Pro on '
        'a different Google account, sign that account into the Play Store '
        'first.',
      );

/// The line under a free limit in an add sheet, with the way to Pro.
class GateNote extends StatelessWidget {
  const GateNote({
    super.key,
    required this.text,
    required this.feature,
    this.textKey,
  });
  final String text;
  final PaywallFeature feature;
  final Key? textKey;

  @override
  Widget build(BuildContext context) {
    final c = DuitfulColors.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 8,
        children: [
          Text(
            text,
            key: textKey,
            style: DuitfulType.label(c, color: c.warn),
          ),
          if (proHub != null)
            TextButton(
              key: const Key('gate-see-pro'),
              onPressed: () => openPaywall(context, feature),
              child: Text(
                tr('Unlock Pro'),
                style: DuitfulType.label(c, size: 14),
              ),
            ),
        ],
      ),
    );
  }
}

/// Settings → Duitful Pro (#pro-card).
class ProCard extends StatelessWidget {
  const ProCard({super.key, required this.pro, required this.now});
  final ProController pro;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: pro,
      builder: (context, _) {
        final c = DuitfulColors.of(context);
        final raw = pro.vault.state.raw;
        final paid = raw['pro'] == true;
        final trial = isTrialActive(raw, now.millisecondsSinceEpoch);
        final email = raw['license'] is Map
            ? '${(raw['license'] as Map)['email'] ?? ''}'
            : '';
        final status = paid
            ? tr('Pro unlocked — thanks for supporting Duitful!')
            : trial
            ? '${tr('Pro trial active')} · ${tr('{days} left.', {'days': trn(trialDaysLeft(raw, now), '{n} day', '{n} days')})}'
            : tr('Automatic backup, unlimited scans, budget pools. Pay once.');
        return LedgerCard(
          key: const Key('settings-pro'),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              CardHead(title: 'Duitful Pro', glyph: Glyph.sparkle),
              Text(
                status,
                key: const Key('pro-status'),
                style: DuitfulType.label(c, size: 14),
              ),
              if (paid && email.isNotEmpty)
                Text(
                  tr('Licensed to {email}', {'email': email}),
                  key: const Key('pro-watermark'),
                  style: DuitfulType.label(c, size: 13),
                ),
              if (!paid)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      DuitfulButton(
                        key: const Key('btn-pro-unlock'),
                        label: tr('Unlock Duitful Pro'),
                        onPressed: () => openPaywall(
                          context,
                          PaywallFeature.general,
                          pro: pro,
                        ),
                      ),
                      // Apple 3.1.1: no license keys in the iPhone app.
                      if (!pro.ios)
                        DuitfulButton(
                          key: const Key('btn-pro-activate'),
                          label: tr('Activate license'),
                          look: ButtonLook.ghost,
                          onPressed: () => showLicenseSheet(context, pro),
                        ),
                      DuitfulButton(
                        key: const Key('btn-pro-restore'),
                        label: tr('Restore'),
                        look: ButtonLook.ghost,
                        onPressed: () async {
                          final was = pro.pro;
                          await pro.restore();
                          if (!context.mounted) return;
                          _say(
                            context,
                            pro.vault.state.raw['pro'] == true && !was
                                ? tr('Pro restored. Welcome back!')
                                : noPurchaseText(ios: pro.ios),
                          );
                        },
                      ),
                    ],
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}
