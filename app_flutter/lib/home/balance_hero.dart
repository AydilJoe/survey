import 'package:material_ui/material_ui.dart';

import '../data/glance.dart';
import '../money.dart';
import '../theme/theme.dart';
import '../theme/tokens.dart';
import '../widgets/bubbles.dart';
import '../widgets/glyphs.dart';
import '../widgets/motion.dart';
import '../i18n.dart';
import '../kira/kira_moments.dart';

/// The first thing on Home (`#home-hero`): the month, the balance (green
/// when positive, red when negative), the spend bar, the per-day figure and
/// the debt glance, under the ledger's red margin rule.
class BalanceHero extends StatelessWidget {
  const BalanceHero({
    super.key,
    required this.glance,
    this.debts = true,
    this.kira = true,
  });

  final HomeGlance glance;

  /// False while "Left to pay in December" above it holds the total.
  final bool debts;

  /// False while Kira is in the water above it.
  final bool kira;

  @override
  Widget build(BuildContext context) {
    final c = DuitfulColors.of(context);
    final g = glance;
    final over = g.over;

    // Soft (2.0): one filled card in the theme's balance colour, no washes.
    // Classic: the original sheet with its two soft washes.
    return Container(
      key: const Key('home-hero'),
      margin: EdgeInsets.only(bottom: c.classic ? 13.6 : 12),
      decoration: c.classic
          ? BoxDecoration(
              color: c.cardStrong,
              borderRadius: DuitfulRadii.mdAll,
              border: Border.all(color: c.border, width: hairline),
              boxShadow: const [
                BoxShadow(
                  color: Color(0x0D000000),
                  offset: Offset(0, 1),
                  blurRadius: 2,
                ),
              ],
            )
          : BoxDecoration(
              color: c.cardStrong,
              borderRadius: DuitfulRadii.lgAll,
            ),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        children: [
          if (c.classic) ...[
            // The two soft washes behind the figures (.hero-card::before/after).
            Positioned(
              top: -110,
              right: -90,
              child: _Wash(
                size: 220,
                color: DuitfulColors.tint(c.primary, 0.18),
              ),
            ),
            Positioned(
              bottom: -70,
              right: -60,
              child: _Wash(
                size: 160,
                color: DuitfulColors.tint(c.accent, 0.22),
              ),
            ),
          ],
          Padding(
            padding: c.classic
                ? const EdgeInsets.fromLTRB(17.6, 20, 17.6, 16)
                : const EdgeInsets.fromLTRB(20, 20, 20, 20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        c.classic
                            ? tr('Balance left this month').toUpperCase()
                            : tr('Balance left this month'),
                        style: c.classic
                            ? DuitfulType.label(
                                c,
                                size: 10.9,
                                weight: FontWeight.w500,
                                color: c.ink2,
                              ).copyWith(letterSpacing: 1.5)
                            : DuitfulType.label(
                                c,
                                size: 13,
                                weight: FontWeight.w500,
                                color: c.ink2,
                              ),
                      ),
                    ),
                    if (c.classic)
                      Text(
                        monthYear(g.today),
                        style: DuitfulType.label(c, weight: FontWeight.w500),
                      )
                    else
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: DuitfulColors.tint(c.card, 0.75),
                          borderRadius: DuitfulRadii.pillAll,
                        ),
                        child: Text(
                          monthYear(g.today),
                          style: DuitfulType.label(
                            c,
                            size: 12.5,
                            weight: FontWeight.w600,
                            color: c.ink2,
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                RollingSen(
                  sen: g.balanceSen,
                  wait: true,
                  builder: (_, shown) =>
                      BalanceFigure(sen: g.balanceSen, shown: shown),
                ),
                const SizedBox(height: 16),
                _SpendBar(share: g.spentShare, over: over, income: g.hasIncome),
                const SizedBox(height: 8),
                DefaultTextStyle(
                  style: DuitfulType.label(
                    c,
                    size: 12.5,
                  ).copyWith(fontFeatures: kTabular),
                  // Full width, so the day sits at the right edge and wraps
                  // under the spend line on a narrow phone (.hero-meta).
                  child: SizedBox(
                    width: double.infinity,
                    child: Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      spacing: 12,
                      children: [
                        Text(spendLine(g)),
                        Text(
                          tr('Day {d}/{n}', {
                            'd': g.today.day,
                            'n': g.daysInMonth,
                          }),
                        ),
                      ],
                    ),
                  ),
                ),
                if (g.hasIncome) ...[
                  const SizedBox(height: 12),
                  if (c.classic)
                    _TargetLine(glance: g)
                  else
                    _Tile(
                      glyph: Glyph.monthly,
                      child: _TargetLine(glance: g),
                    ),
                ],
                // Over for the month: one kind line under the target line,
                // never on the figures (#hero-kira-note).
                if (g.kiraOver)
                  KiraNote(
                    key: const Key('hero-kira-note'),
                    text: tr('A bit over this month. It happens.'),
                    kira: kira,
                  ),
                if (debts) _DebtGlance(glance: g),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// RM | 1,234 | .56: currency at half size and raised, cents at 0.38 in a
/// dimmed tone of the same colour.
class BalanceFigure extends StatelessWidget {
  const BalanceFigure({super.key, required this.sen, this.shown});

  final int sen;

  /// The figure on screen while it rolls to [sen]. The size, the colour and
  /// what a screen reader says are [sen]'s from the start.
  final int? shown;

  @override
  Widget build(BuildContext context) {
    final c = DuitfulColors.of(context);
    final parts = MoneyParts.of(shown ?? sen);
    final digits = MoneyParts.of(sen).whole.replaceAll(',', '').length;
    // Steps down for 7 and 10 digit figures (2.15rem, 1.6rem).
    final size = digits >= 10 ? 25.6 : (digits >= 7 ? 34.4 : 44.0);
    final colour = sen > 0 ? c.gain : (sen < 0 ? c.danger : c.text);
    final base = DuitfulType.display(c).copyWith(fontSize: size, color: colour);

    return Semantics(
      container: true,
      label: '${tr('Balance left this month')} ${formatRm(sen)}',
      excludeSemantics: true,
      child: Text.rich(
        key: const Key('hero-balance'),
        TextSpan(
          style: base,
          children: [
            WidgetSpan(
              alignment: PlaceholderAlignment.baseline,
              baseline: TextBaseline.alphabetic,
              child: Transform.translate(
                offset: Offset(0, -0.45 * size * 0.5),
                child: Padding(
                  padding: const EdgeInsets.only(right: 2),
                  child: Text(
                    parts.prefix.trim(),
                    style: base.copyWith(
                      fontSize: size * 0.5,
                      letterSpacing: 0,
                    ),
                  ),
                ),
              ),
            ),
            TextSpan(text: parts.whole),
            TextSpan(
              text: parts.cents,
              style: TextStyle(
                fontSize: size * 0.38,
                letterSpacing: 0,
                color: sen == 0
                    ? DuitfulColors.tint(c.text, 0.45)
                    : DuitfulColors.tint(colour, 0.55),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SpendBar extends StatelessWidget {
  const _SpendBar({
    required this.share,
    required this.over,
    required this.income,
  });

  final double share;
  final bool over;

  /// Without income the bar shows how far through the month we are.
  final bool income;

  @override
  Widget build(BuildContext context) {
    final c = DuitfulColors.of(context);
    final pct = (share * 100).round();
    return Semantics(
      label: !income
          ? tr('{p}% of the month gone', {'p': pct})
          : over
          ? tr('Over budget, {p}% of income spent', {'p': pct})
          : tr('{p}% of income spent', {'p': pct}),
      excludeSemantics: true,
      child: Container(
        height: c.classic ? 6 : 12,
        decoration: BoxDecoration(
          color: c.classic ? c.cardSoft : DuitfulColors.tint(c.card, 0.75),
          borderRadius: DuitfulRadii.pillAll,
        ),
        alignment: Alignment.centerLeft,
        child: Glide(
          value: share,
          wait: true,
          builder: (context, shown) => FractionallySizedBox(
            widthFactor: shown,
            heightFactor: 1,
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: DuitfulRadii.pillAll,
                color: c.classic ? null : (over ? c.danger : c.primary),
                gradient: c.classic
                    ? LinearGradient(
                        colors: over
                            ? [c.accent3, c.danger]
                            : [c.accent, c.primary],
                      )
                    : null,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Total debt and the debt-free date, under a hairline. Debt is not an
/// error, so the total is plain ink (DESIGN.md, "The Trouble Rule").
class _DebtGlance extends StatelessWidget {
  const _DebtGlance({required this.glance});

  final HomeGlance glance;

  @override
  Widget build(BuildContext context) {
    final c = DuitfulColors.of(context);
    final g = glance;
    if (g.debtCount == 0) return const SizedBox.shrink();
    if (!c.classic) {
      return Padding(
        padding: const EdgeInsets.only(top: 8),
        child: _Tile(
          glyph: Glyph.debts,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  Expanded(
                    child: Text(
                      tr('Total debt'),
                      style: DuitfulType.body(
                        c,
                        size: 14.5,
                      ).copyWith(fontWeight: FontWeight.w500),
                    ),
                  ),
                  RollingMoney(
                    sen: g.debtSen,
                    wait: true,
                    style: DuitfulType.figure(
                      c,
                      size: 16.5,
                      weight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
              Text(g.debtMeta, style: DuitfulType.label(c, size: 12)),
            ],
          ),
        ),
      );
    }
    return Container(
      margin: const EdgeInsets.only(top: DuitfulSpace.s8),
      padding: const EdgeInsets.only(
        top: DuitfulSpace.s12,
        bottom: DuitfulSpace.s4,
      ),
      decoration: BoxDecoration(
        border: Border(
          top: BorderSide(color: c.line, width: hairline),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Expanded(
                child: Text(
                  tr('Total debt'),
                  style: DuitfulType.body(
                    c,
                    size: 14.1,
                  ).copyWith(color: c.ink2, fontWeight: FontWeight.w500),
                ),
              ),
              RollingMoney(
                sen: g.debtSen,
                wait: true,
                style: DuitfulType.figure(
                  c,
                  size: 16.8,
                  weight: FontWeight.w600,
                ),
              ),
            ],
          ),
          const SizedBox(height: 2),
          Text(g.debtMeta, style: DuitfulType.label(c, size: 12)),
        ],
      ),
    );
  }
}

/// "Spent RM x of RM y · 62%", with "· over by RM z" when over; without
/// income this month, the nudge to add it (renderDashboard).
String spendLine(HomeGlance g) {
  if (!g.hasIncome) {
    return tr('Add income this month to see your spend-vs-budget');
  }
  final pct = (g.hero.totalOut / g.hero.income * 100).round();
  final over = g.over
      ? ' · ${tr('over by {a}', {'a': formatRm(g.outSen - g.incomeSen)})}'
      : '';
  return '${tr('Spent {a} of {b}', {'a': formatRm(g.outSen), 'b': formatRm(g.incomeSen)})}'
      ' · $pct%$over';
}

/// "About RM x/day to stay on track", or "RM x over this month", with the
/// days left (today counts).
class _TargetLine extends StatelessWidget {
  const _TargetLine({required this.glance});

  final HomeGlance glance;

  @override
  Widget build(BuildContext context) {
    final c = DuitfulColors.of(context);
    final g = glance;
    final strong = TextStyle(
      color: c.text,
      fontWeight: FontWeight.w600,
      fontFeatures: kTabular,
    );
    final left = trn(g.daysLeft, '{n} day left', '{n} days left');
    final meta = DuitfulType.label(c, size: 12.5);
    return Text.rich(
      key: const Key('hero-target'),
      TextSpan(
        style: DuitfulType.body(c, size: 14.7).copyWith(color: c.ink2),
        children: [
          for (final (text, bold)
              in g.balanceSen <= 0
                  ? trParts('<strong>{a} over</strong> this month', {
                      'a': formatRm(-g.balanceSen),
                    })
                  : trParts('About <strong>{a}</strong> to stay on track', {
                      'a': '${formatRm(g.perDaySen)}${tr('/day')}',
                    }))
            TextSpan(text: text, style: bold ? strong : null),
          const TextSpan(text: '  '),
          TextSpan(text: left, style: meta),
        ],
      ),
    );
  }
}

class _Wash extends StatelessWidget {
  const _Wash({required this.size, required this.color});

  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: RadialGradient(
            colors: [color, color.withValues(alpha: 0)],
            stops: const [0, 0.65],
          ),
        ),
      ),
    );
  }
}

/// Soft: a white-ish tile inside the balance card, a glyph bubble on the
/// left.
class _Tile extends StatelessWidget {
  const _Tile({required this.glyph, required this.child});

  final Glyph glyph;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final c = DuitfulColors.of(context);
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: DuitfulColors.tint(c.card, 0.75),
        borderRadius: DuitfulRadii.mdAll,
      ),
      child: Row(
        children: [
          GlyphBubble(
            glyph: glyph,
            fill: c.cardStrong,
            ink: c.primary,
            size: 36,
          ),
          const SizedBox(width: 12),
          Expanded(child: child),
        ],
      ),
    );
  }
}
