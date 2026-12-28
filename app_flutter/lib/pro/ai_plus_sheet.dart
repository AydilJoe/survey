/// The Kira AI+ sheet (#ai-plus-dialog) and its part of Settings.
library;

import 'package:material_ui/material_ui.dart';

import '../add/sheet_parts.dart' show SheetFrame, SwitchRow, showDuitfulSheet;
import '../data/tier.dart';
import '../i18n.dart';
import '../data/js.dart' show jsTruthy;
import '../kira/kira_thanks.dart';
import '../settings/settings_page.dart' show linkOpener;
import 'pro_store.dart' show BuyResult;
import '../theme/theme.dart';
import '../theme/tokens.dart';
import '../widgets/buttons.dart';
import '../widgets/glyphs.dart';
import '../widgets/ledger_card.dart';
import 'ai_cloud.dart';
import 'ai_cloud_ui.dart';
import 'ai_plus.dart';
import 'paywall_sheet.dart' show noPurchaseText;
import '../usage/usage.dart' show track;

/// The app's AI+, set in main; null in tests that don't need it.
AiPlusController? aiHub;

void _say(BuildContext context, String text) {
  ScaffoldMessenger.maybeOf(context)
    ?..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text)));
}

/// openAiPaywall. Resolves once the sheet closes.
Future<void> openAiPaywall(BuildContext context, {AiPlusController? ai}) async {
  final a = ai ?? aiHub;
  if (a == null) return;
  track('paywall_open', {'feature': 'ai_plus'});
  if (a.offers.isEmpty) a.loadOffers();
  await showDuitfulSheet<void>(context, (_) => AiPlusSheet(ai: a));
}

class AiPlusSheet extends StatefulWidget {
  const AiPlusSheet({super.key, required this.ai});
  final AiPlusController ai;

  @override
  State<AiPlusSheet> createState() => _AiPlusSheetState();
}

class _AiPlusSheetState extends State<AiPlusSheet> {
  AiPlusController get _a => widget.ai;
  bool _busy = false;
  String? _error;

  Future<void> _buy(String plan) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    final wait = KiraWait.show(context);
    track('purchase_start', {'product': 'aiplus'});
    final BuyResult r;
    try {
      r = await _a.buy(plan);
    } finally {
      wait.close();
    }
    if (r.ok) {
      track('purchase_done', {'product': 'aiplus'});
    } else if (!r.cancelled) {
      track('purchase_fail', {'product': 'aiplus'});
    }
    if (!mounted) return;
    setState(() => _busy = false);
    if (r.ok) {
      final nav = Navigator.of(context);
      final root = nav.context;
      nav.pop();
      // Paying didn't switch AI+ on: the thanks card asks (web 1.80.0).
      final offer = !jsTruthy(_a.vault.state.raw['aiPlusEnabled']);
      if (!root.mounted) return;
      await showKiraThanks(
        root,
        offerTurnOn: offer,
        turnOn: () => _a.setCloud(true),
      );
    } else if (!r.cancelled) {
      setState(() => _error = r.message);
    }
  }

  Future<void> _restore() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    await _a.restore();
    if (!mounted) return;
    setState(() => _busy = false);
    if (_a.active) {
      Navigator.of(context).pop();
      _say(context, tr('Kira AI+ restored.'));
    } else {
      setState(
        () => _error = _a.lastError.isNotEmpty
            ? aiVerifyErrorText(_a.lastError)
            : noPurchaseText(ios: _a.ios),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = DuitfulColors.of(context);
    return ListenableBuilder(
      listenable: _a,
      builder: (context, _) => SheetFrame(
        key: const Key('ai-plus'),
        title: tr('Duitful AI+ (cloud)'),
        closeKey: const Key('ai-plus-close'),
        children: [
          Text(
            tr('Smarter cloud reading + Duitful Pro included'),
            style: DuitfulType.label(c, size: 14),
          ),
          const SizedBox(height: 12),
          for (final f in [
            tr('100 receipt, statement, Borang EA & loan scans / month'),
            tr('1,000 voice, split & cleaner payee actions / month'),
            tr('All Duitful Pro features included while active'),
            _a.ios
                // Apple 2.3.10: the iPhone app names no other platform.
                ? tr('Pair up to 3 devices')
                : tr('Pair up to 3 devices (iPhone, Android & Web)'),
            tr('Redacted on-device · never sends your vault · no training'),
          ])
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '✓ ',
                    style: DuitfulType.body(c).copyWith(color: c.gain),
                  ),
                  Expanded(child: Text(f, style: DuitfulType.body(c))),
                ],
              ),
            ),
          if (_a.proOwner)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                // The App Store sells one price: no loyalty rate there.
                _a.ios
                    ? tr('Cancelling AI+ never removes your Lifetime Pro.')
                    : tr(
                        'Lifetime Pro loyalty rate applied. Cancelling AI+ '
                        'never removes your Lifetime Pro.',
                      ),
                key: const Key('ai-plus-loyalty'),
                style: DuitfulType.label(c, size: 13),
              ),
            ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: _PlanCard(
                  key: const Key('ai-plus-buy-yearly'),
                  name: tr('Annual'),
                  price: _a.priceLabel('yearly'),
                  sub: tr('Best value'),
                  pill: tr('Save 2 months'),
                  onTap: _busy ? null : () => _buy('yearly'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _PlanCard(
                  key: const Key('ai-plus-buy-monthly'),
                  name: tr('Monthly'),
                  price: _a.priceLabel('monthly'),
                  sub: tr('Cancel anytime'),
                  onTap: _busy ? null : () => _buy('monthly'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Center(
            child: TextButton(
              key: const Key('ai-plus-restore'),
              onPressed: _busy ? null : _restore,
              child: Text(tr('Restore purchases')),
            ),
          ),
          Text(
            _a.ios
                ? tr(
                    'Renews automatically at the price shown until you cancel. Cancel at least 24 hours before the period ends, in your Apple Account settings.',
                  )
                : tr(
                    'Renews automatically at the price shown until you cancel, any time in Google Play.',
                  ),
            key: const Key('ai-plus-renews'),
            textAlign: TextAlign.center,
            style: DuitfulType.label(c, size: 13),
          ),
          // Apple 3.1.2: both links beside every auto-renewing plan.
          Wrap(
            alignment: WrapAlignment.center,
            children: [
              TextButton(
                key: const Key('ai-plus-terms'),
                onPressed: () =>
                    linkOpener(Uri.parse('https://duitful.app/terms/')),
                child: Text(tr('Terms of Use')),
              ),
              TextButton(
                key: const Key('ai-plus-privacy'),
                onPressed: () =>
                    linkOpener(Uri.parse('https://duitful.app/privacy/')),
                child: Text(tr('Privacy policy')),
              ),
            ],
          ),
          if (_busy)
            const Padding(
              padding: EdgeInsets.only(top: 4),
              child: Center(child: CircularProgressIndicator()),
            ),
          if (_error != null)
            Text(
              _error!,
              key: const Key('ai-plus-err'),
              style: DuitfulType.label(c, size: 13).copyWith(color: c.danger),
            ),
        ],
      ),
    );
  }
}

class _PlanCard extends StatelessWidget {
  const _PlanCard({
    super.key,
    required this.name,
    required this.price,
    required this.sub,
    this.pill,
    this.onTap,
  });
  final String name;
  final String price;
  final String sub;
  final String? pill;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = DuitfulColors.of(context);
    return Material(
      color: c.card,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: pill != null ? c.gain : c.line, width: 1.5),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (pill != null)
                Text(
                  pill!,
                  style: DuitfulType.label(c, size: 12).copyWith(color: c.gain),
                ),
              Text(name, style: DuitfulType.label(c, size: 14)),
              Text(price, style: DuitfulType.title(c).copyWith(fontSize: 17)),
              Text(sub, style: DuitfulType.label(c, size: 12)),
            ],
          ),
        ),
      ),
    );
  }
}

/// Settings → Kira AI+: what the subscription is doing, or the way in.
class AiPlusCard extends StatelessWidget {
  const AiPlusCard({super.key, required this.ai, required this.now});
  final AiPlusController ai;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: ai,
      builder: (context, _) {
        final c = DuitfulColors.of(context);
        final raw = ai.vault.state.raw;
        final on = aiSubIsActive(raw['aiSub'], now.millisecondsSinceEpoch);
        final quota = kiraQuota(raw, now);
        final sub = raw['aiSub'] is Map ? raw['aiSub'] as Map : const {};
        final plan = '${sub['plan'] ?? ''}'.contains('yearly')
            ? tr('Annual')
            : tr('Monthly');
        return LedgerCard(
          key: const Key('settings-ai-plus'),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              CardHead(title: 'Kira AI+', glyph: Glyph.sparkle),
              Text(
                on
                    ? tr('Kira AI+ is on · {plan}', {'plan': plan})
                    : tr('From {price}', {'price': ai.priceLabel('monthly')}),
                key: const Key('ai-plus-status'),
                style: DuitfulType.label(c, size: 14),
              ),
              if (on && quota != null)
                Text(
                  tr('Kira this month: {n} of {m} left', {
                    'n': _n(quota.left),
                    'm': _n(quota.limit),
                  }),
                  key: const Key('ai-plus-meter'),
                  style: DuitfulType.label(c, size: 13),
                ),
              if (aiCloudHasEntitlement(raw, now.millisecondsSinceEpoch)) ...[
                const SizedBox(height: 8),
                SwitchRow(
                  key: const Key('ai-cloud-toggle'),
                  label: tr('Use AI+'),
                  value: raw['aiPlusEnabled'] == true,
                  onChanged: (v) async {
                    if (v && !await showAiDisclosure(context)) return;
                    await ai.setCloud(v);
                  },
                ),
                if (raw['aiPlusEnabled'] == true) ...[
                  const SizedBox(height: 6),
                  Text(tr('Kira model'), style: DuitfulType.label(c, size: 13)),
                  const SizedBox(height: 4),
                  AiQualityPicker(
                    value: aiCloudQuality(raw),
                    onChanged: ai.setQuality,
                  ),
                ],
              ],
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    if (!on)
                      DuitfulButton(
                        key: const Key('btn-ai-plus-get'),
                        label: tr('Get Kira AI+'),
                        onPressed: () => openAiPaywall(context, ai: ai),
                      ),
                    DuitfulButton(
                      key: const Key('btn-ai-plus-restore'),
                      label: tr('Restore purchases'),
                      look: ButtonLook.ghost,
                      onPressed: () async {
                        await ai.restore();
                        if (!context.mounted) return;
                        _say(
                          context,
                          ai.active
                              ? tr('Kira AI+ restored.')
                              : ai.lastError.isNotEmpty
                              ? aiVerifyErrorText(ai.lastError)
                              : noPurchaseText(ios: ai.ios),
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

  static String _n(double v) {
    final i = v.round();
    final s = i.toString();
    return s.replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => ',');
  }
}
