// "Welcome to Duitful 2.0" (#welcome2-dialog in app/kira-bubble.js): one
// sheet, once per device, for someone who used Duitful before the new shell
// and has data. Three swipeable cards (four on Free: what Pro and Kira AI+
// add, with the trial only on tap). A brand-new vault never sees it: the
// first-run setup covers new people.
import 'package:material_ui/material_ui.dart';

import '../add/sheet_parts.dart' show showDuitfulSheet;
import '../data/js.dart';
import '../data/offered.dart';
import '../data/state.dart';
import '../haptics.dart';
import '../i18n.dart';
import '../kira/kira.dart';
import '../theme/theme.dart';
import '../theme/tokens.dart';
import '../widgets/buttons.dart';
import '../widgets/glyphs.dart';

const kWelcome2Key = 'duitful.welcome2';

bool welcome2HasData(Json st) {
  int n(String k) => st[k] is List ? (st[k] as List).length : 0;
  return n('income') +
          n('expenses') +
          n('dailyExpenses') +
          n('debts') +
          n('savings') +
          n('investments') >
      0;
}

/// welcome2Due: not seen on this device ('x'), and the vault has data. A
/// first-run setup marks it seen before there is any data.
bool welcome2Due(Json st, String stored) =>
    stored != 'x' && welcome2HasData(st);

/// The offer, as welcome2Offer: the tier, else "try" (never trialled) or
/// "buy".
typedef Welcome2Offer = ({
  String tier,
  bool canTry,
  String status,
  String aiPrice,
});

Future<void> showWelcome2(
  BuildContext context, {
  required Welcome2Offer offer,
  required bool backup,
  bool Function()? onTrial,
  Future<void> Function(BuildContext context)? onAiPlus,
}) => showDuitfulSheet<void>(
  context,
  (_) => Welcome2Sheet(
    offer: offer,
    backup: backup,
    onTrial: onTrial,
    onAiPlus: onAiPlus,
  ),
);

class Welcome2Sheet extends StatefulWidget {
  const Welcome2Sheet({
    super.key,
    required this.offer,
    required this.backup,
    this.onTrial,
    this.onAiPlus,
  });

  final Welcome2Offer offer;
  final bool backup;
  final bool Function()? onTrial;
  final Future<void> Function(BuildContext context)? onAiPlus;

  @override
  State<Welcome2Sheet> createState() => _Welcome2SheetState();
}

class _Welcome2SheetState extends State<Welcome2Sheet> {
  final _pages = PageController();
  int _i = 0;
  late final bool _plus = widget.offer.tier == 'free';
  bool _trialOn = false;

  int get _n => _plus ? 4 : 3;

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  void _go(int i) {
    final to = i.clamp(0, _n - 1);
    final reduce = MediaQuery.of(context).disableAnimations;
    if (reduce) {
      _pages.jumpToPage(to);
    } else {
      _pages.animateToPage(
        to,
        duration: const Duration(milliseconds: 280),
        curve: Curves.easeOutCubic,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = DuitfulColors.of(context);
    final paid = widget.offer.tier != 'free' || _trialOn;
    final cards = <Widget>[
      _card(
        c,
        0,
        art: const Kira(key: Key('welcome2-kira'), mood: 'happy', width: 84),
        line: tr('Meet Kira, your money helper'),
        sub: paid && aiPlusOffered
            ? tr(
                'Kira AI+ helps you log spending, track debts, keep statements and tax claims — easier.',
              )
            : tr(
                'Log spending, track debts, keep statements and tax claims in one place.',
              ),
        status: _trialOn
            ? tr('Kira is on — {n} days left', {'n': 14})
            : widget.offer.status,
      ),
      _card(
        c,
        1,
        art: Container(
          width: 76,
          height: 76,
          decoration: BoxDecoration(color: c.primary, shape: BoxShape.circle),
          child: Center(child: GlyphIcon(Glyph.plus, size: 34, color: c.card)),
        ),
        line: tr('Just tap or talk'),
        sub: tr('Tap the bubble to add, hold it to tell Kira.'),
      ),
      _card(
        c,
        2,
        art: Container(
          width: 76,
          height: 76,
          decoration: BoxDecoration(
            color: c.card,
            borderRadius: DuitfulRadii.mdAll,
            border: Border.all(color: c.line, width: hairline),
          ),
          child: Center(child: GlyphIcon(Glyph.menu, size: 34, color: c.text)),
        ),
        line: tr('Everything else is in ☰'),
      ),
      if (_plus) _plusCard(c),
    ];
    return Container(
      key: const Key('welcome2'),
      constraints: const BoxConstraints(maxWidth: 460),
      margin: const EdgeInsets.fromLTRB(8, 0, 8, 8),
      padding: const EdgeInsets.fromLTRB(20, 12, 12, 16),
      decoration: BoxDecoration(
        color: c.card,
        borderRadius: const BorderRadius.all(Radius.circular(24)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Semantics(
                  header: true,
                  child: Text(
                    tr('Welcome to Duitful 2.0'),
                    style: DuitfulType.title(c).copyWith(fontSize: 21),
                  ),
                ),
              ),
              TextButton(
                key: const Key('welcome2-skip'),
                onPressed: () => Navigator.of(context).pop(),
                child: Text(tr('Skip'), style: DuitfulType.label(c, size: 14)),
              ),
            ],
          ),
          SizedBox(
            height: 300,
            child: PageView(
              controller: _pages,
              onPageChanged: (i) => setState(() => _i = i),
              children: cards,
            ),
          ),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              for (var d = 0; d < _n; d++)
                Semantics(
                  button: true,
                  selected: d == _i,
                  label: tr('Card {x} of {n}', {'x': d + 1, 'n': _n}),
                  excludeSemantics: true,
                  child: InkWell(
                    key: Key('welcome2-dot-$d'),
                    onTap: () => _go(d),
                    customBorder: const CircleBorder(),
                    child: SizedBox(
                      width: 28,
                      height: 44,
                      child: Center(
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 200),
                          width: d == _i ? 18 : 8,
                          height: 8,
                          decoration: BoxDecoration(
                            color: d == _i ? c.primary : c.line,
                            borderRadius: DuitfulRadii.pillAll,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 4),
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: DuitfulButton(
              key: const Key('welcome2-next'),
              big: true,
              label: _i >= _n - 1 ? tr('Got it') : tr('Next'),
              onPressed: () {
                Haptics.light();
                if (_i >= _n - 1) {
                  Navigator.of(context).pop();
                } else {
                  _go(_i + 1);
                }
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _card(
    DuitfulColors c,
    int i, {
    required Widget art,
    required String line,
    String? sub,
    String status = '',
  }) => Semantics(
    container: true,
    label: tr('Card {x} of {n}', {'x': i + 1, 'n': _n}),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          ExcludeSemantics(child: art),
          const SizedBox(height: 18),
          Text(
            line,
            key: Key('welcome2-line-$i'),
            textAlign: TextAlign.center,
            style: DuitfulType.title(c).copyWith(fontSize: 19),
          ),
          if (sub != null) ...[
            const SizedBox(height: 8),
            Text(
              sub,
              textAlign: TextAlign.center,
              style: DuitfulType.label(c, size: 14.4),
            ),
          ],
          if (status.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text(
              status,
              key: const Key('welcome2-status'),
              textAlign: TextAlign.center,
              style: DuitfulType.label(
                c,
                size: 14,
                weight: FontWeight.w600,
                color: c.gain,
              ),
            ),
          ],
        ],
      ),
    ),
  );

  Widget _plusCard(DuitfulColors c) {
    final o = widget.offer;
    final rows = <(String, String)>[
      if (aiPlusOffered) (tr('Ask Kira about your money'), 'Kira AI+'),
      (tr('Unlimited debts, goals and receipt scans'), 'Pro'),
      if (widget.backup) (tr('Automatic backup'), 'Pro'),
      (tr('More wallets and budget pools, and other currencies'), 'Pro'),
    ];
    return Semantics(
      container: true,
      label: tr('Card {x} of {n}', {'x': 4, 'n': 4}),
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 8),
        child: Column(
          key: const Key('welcome2-plus'),
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              aiPlusOffered
                  ? tr('What Pro and Kira AI+ add')
                  : tr('What Pro adds'),
              textAlign: TextAlign.center,
              style: DuitfulType.title(c).copyWith(fontSize: 19),
            ),
            const SizedBox(height: 8),
            for (final (text, tag) in rows)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  children: [
                    GlyphIcon(Glyph.check, size: 16, color: c.gain),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(text, style: DuitfulType.body(c, size: 14)),
                    ),
                    Text(
                      tag,
                      style: DuitfulType.label(
                        c,
                        size: 12,
                        weight: FontWeight.w600,
                        color: c.brandInk,
                      ),
                    ),
                  ],
                ),
              ),
            const SizedBox(height: 6),
            Text(
              tr('Free stays free. Add these any time.'),
              textAlign: TextAlign.center,
              style: DuitfulType.label(c, size: 13.6),
            ),
            if (_trialOn)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  tr('Kira is on — {n} days left', {'n': 14}),
                  textAlign: TextAlign.center,
                  style: DuitfulType.label(
                    c,
                    size: 14,
                    weight: FontWeight.w600,
                    color: c.gain,
                  ),
                ),
              )
            else if (o.canTry && widget.onTrial != null)
              TextButton(
                key: const Key('welcome2-trial'),
                onPressed: () {
                  if (widget.onTrial!()) setState(() => _trialOn = true);
                },
                child: Text(
                  aiPlusOffered
                      ? tr('Try Kira free for {n} days', {'n': 14})
                      : tr('Try Pro free for {n} days', {'n': 14}),
                ),
              )
            else if (o.aiPrice.isNotEmpty && widget.onAiPlus != null)
              TextButton(
                key: const Key('welcome2-upsell'),
                onPressed: () async {
                  final nav = Navigator.of(context);
                  final outer = nav.context;
                  nav.pop();
                  await widget.onAiPlus!(outer);
                },
                child: Text(
                  '${tr('Get Kira AI+')} · ${tr('From {price}', {'price': o.aiPrice})}',
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// What card 1 says for a paid tier (welcome2Fill).
String welcome2Status(String tier, {int trialDays = 0, double? quota}) =>
    switch (tier) {
      'aiplus' => tr('Kira AI+ is on'),
      'pro_taste' =>
        quota != null && quota > 0
            ? tr('Kira is on — {n} a month included', {'n': jsNumStr(quota)})
            : tr('Kira is on'),
      'trial' =>
        trialDays > 0
            ? trn(
                trialDays,
                'Kira is on — {n} day left',
                'Kira is on — {n} days left',
              )
            : tr('Kira is on'),
      _ => '',
    };
