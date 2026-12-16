// Home's dashboard cards beyond the balance, Today and Upcoming (renderHomeCats
// and hcBody in app/home-cards.js). Every figure comes from the function its
// own tab uses; no Kira and no forms on these cards: a tap opens the tab.
import 'package:material_ui/material_ui.dart';

import '../data/glance.dart' show monthYearOf, toSen;
import '../data/goals.dart' show goalCard;
import '../data/investments.dart' show investmentsTotals;
import '../data/js.dart';
import '../data/payoff.dart';
import '../data/pools.dart' show poolLimit, poolUsage;
import '../data/reports.dart' show homeCats, recapFacts, recapText;
import '../data/state.dart';
import '../data/streak.dart';
import '../data/wallets.dart' show activeWallets, walletBalance;
import '../dates.dart' show dayMonthYear;
import '../i18n.dart';
import '../money.dart';
import '../split/split_core.dart' show SplitBook;
import '../tax/tax_vault.dart';
import '../tax/tax_view.dart' show taxRulesFor, taxRegionOf;
import '../theme/theme.dart';
import '../theme/tokens.dart';
import '../widgets/ledger_card.dart';
import '../widgets/sub_page.dart' show LinkButton;
import 'home_layout.dart';

/// One row: a name, its figure, and a bar (0–1) when it has one.
typedef HomeCardRow = ({String name, String value, double? bar, bool over});

class HomeCardView {
  const HomeCardView({
    required this.title,
    this.sub = '',
    this.caption,
    this.figure,
    this.figureNeg = false,
    this.rows = const [],
    this.lines = const [],
    this.empty,
    this.link,
  });

  final String title;
  final String sub;

  /// A small word before the figure ("Claimed").
  final String? caption;
  final String? figure;
  final bool figureNeg;
  final List<HomeCardRow> rows;
  final List<String> lines;

  /// The card's one line when there is nothing to show.
  final String? empty;

  /// The link's words; null = the tab's name.
  final String? link;
}

String _rm(double x) => formatRm(toSen(x));
double _num(Object? v) => finiteOr0(v);
List<Json> _list(Json st, String k) => [
  for (final x in (st[k] is List ? st[k] as List : const []))
    if (x is Map) x.cast<String, dynamic>(),
];

/// The link under a card: which tab and its name.
String homeCardLinkLabel(String id) => switch (id) {
  'streak' => tr('Open streak'),
  'tax' => tr('Tax'),
  'debts' || 'owed' => tr('Debts'),
  'goal' || 'networth' => tr('Savings'),
  'report' || 'cats' => tr('Reports'),
  'wallets' => tr('Wallets'),
  'pools' => tr('Monthly'),
  _ => '',
};

String _debtEta(DuitfulState s, DateTime now) {
  final sim = simulatePayoff(s.debts, s.extraMonthly, s.payoffStrategy);
  return sim.infeasible
      ? portfolioTerm(s.debts, 'belowRate')
      : sim.months > 0
      ? tr('debt-free by {m}', {
          'm': monthYearOf(shiftMonth(monthIso(now), sim.months - 1)),
        })
      : tr('all paid off');
}

/// hcBody: what an optional card shows.
HomeCardView homeCardView(DuitfulState s, Map c, DateTime now) {
  final st = s.raw;
  final id = '${c['id']}';
  final label = homeCardLabel(id);
  final today = streakIso(now);
  switch (id) {
    case 'tax':
      final rules = taxRulesFor(st, region: taxRegionOf(s.currency));
      final on =
          jsTruthy(taxStateOf(st)['enabled']) &&
          rules.readyFor(s.currency) &&
          !rules.vaultOnly;
      if (!on) {
        return HomeCardView(
          title: label,
          empty: tr('Not tracking tax relief yet.'),
          link: tr('Start tracking tax'),
        );
      }
      final year = taxYearOf(rules, st, now);
      final sum = taxSummary(rules, st, year);
      final fd = rules.filingFor(year);
      String whole(num n) => taxWhole(rules, n, vaultCurrency: s.currency);
      final cap = sum.overallCap;
      final reliefs = [
        for (final r in rules.reliefsFor(year))
          if ((sum.used[r.id] ?? 0) > 0) r,
      ]..sort((a, b) => sum.used[b.id]!.compareTo(sum.used[a.id]!));
      return HomeCardView(
        title: label,
        sub: rules.yearLabel(year),
        caption: tr('Claimed'),
        figure: cap != null && cap > 0
            ? '${_rm(sum.claimedTotal)} ${tr('of {cap}', {'cap': whole(cap)})}'
            : _rm(sum.claimedTotal),
        rows: [
          for (final r in reliefs.take(3))
            (
              name: taxShort(r.label),
              value: r.pctOfIncomeCap > 0 || !(r.cap > 0)
                  ? _rm(sum.used[r.id]!)
                  : '${_rm(sum.used[r.id]!)} ${tr('of {cap}', {'cap': whole(r.cap)})}',
              bar: r.pctOfIncomeCap > 0 || !(r.cap > 0)
                  ? null
                  : (sum.used[r.id]! / r.cap).clamp(0.0, 1.0),
              over: false,
            ),
        ],
        lines: [
          if (sum.income > 0)
            '${sum.balance < 0 ? tr('Tax still to pay') : tr('Estimated refund')} ${_rm(sum.balance.abs())}',
          tr('Filing deadline {date}', {'date': dayMonthYear(fd.deadline)}),
        ],
      );
    case 'debts':
      final n = s.debts.length;
      if (n == 0) return HomeCardView(title: label, empty: tr('No debts yet'));
      return HomeCardView(
        title: tr('Total debt'),
        figure: _rm(debtTotals(s.debts).total),
        lines: ['${trn(n, '{n} debt', '{n} debts')} · ${_debtEta(s, now)}'],
      );
    case 'goal':
      final g = homeGoalFor(st, c);
      if (g == null) {
        return HomeCardView(title: label, empty: tr('No savings goals yet'));
      }
      final v = goalCard(g);
      return HomeCardView(
        title: label,
        rows: [(name: v.name, value: v.pct ?? '', bar: v.fill, over: false)],
        lines: [v.saved, v.left],
      );
    case 'report':
      final f = recapFacts(st, today);
      if (f == null) {
        return HomeCardView(
          title: label,
          empty: tr('Nothing spent this month yet.'),
        );
      }
      // The words only: Home never asks the on-device AI.
      return HomeCardView(title: f.title, lines: [recapText(f)]);
    case 'wallets':
      final list = activeWallets(st);
      if (list.isEmpty) {
        return HomeCardView(title: label, empty: tr('No wallets yet'));
      }
      return HomeCardView(
        title: label,
        rows: [
          for (final w in list.take(5))
            (
              name: jsString(w['name']),
              value: _rm(walletBalance(st, w, today)),
              bar: null,
              over: false,
            ),
        ],
        lines: [
          if (list.length > 5) tr('+{n} more', {'n': list.length - 5}),
        ],
      );
    case 'pools':
      final hasDebts = s.debts.isNotEmpty;
      final pools =
          [
            for (final p in _list(st, 'budgetPools'))
              if (p['system'] != 'debt' || hasDebts) p,
          ]..sort((a, b) {
            if (a['system'] == 'debt') return -1;
            if (b['system'] == 'debt') return 1;
            return _num(a['createdAt']).compareTo(_num(b['createdAt']));
          });
      if (pools.isEmpty) {
        return HomeCardView(title: label, empty: tr('No budget pools yet'));
      }
      final m = monthIso(now);
      return HomeCardView(
        title: label,
        sub: monthYearOf(m),
        rows: [
          for (final p in pools)
            () {
              final usage = poolUsage(st, jsString(p['id']), m);
              final limit = poolLimit(st, p, m);
              final over = limit > 0 && usage > limit;
              return (
                name: p['system'] == 'debt'
                    ? tr(jsString(p['name']))
                    : jsString(p['name']),
                value: over
                    ? tr('over by {a}', {'a': _rm(usage - limit)})
                    : tr('{a} left', {
                        'a': _rm(limit - usage > 0 ? limit - usage : 0),
                      }),
                bar: limit > 0 ? (usage / limit).clamp(0.0, 1.0) : 0.0,
                over: over,
              );
            }(),
        ],
      );
    case 'streak':
      final info = computeStreak(st, today);
      if (!info.enabled) {
        return HomeCardView(title: label, empty: tr('Streaks are off.'));
      }
      return HomeCardView(
        title: label,
        figure: trn(info.current, '{n} day', '{n} days'),
        lines: [
          tr('Longest streak: {d}', {
            'd': trn(info.best, '{n} day', '{n} days'),
          }),
        ],
      );
    case 'owed':
      final t = SplitBook(s, now: now).totals();
      if (t.openOut == 0) {
        return HomeCardView(
          title: label,
          empty: tr('Nobody owes you right now.'),
        );
      }
      return HomeCardView(
        title: label,
        figure: _rm(t.owedToYou),
        lines: [trn(t.openOut, '{n} open request', '{n} open requests')],
      );
    case 'networth':
      double r2(double x) => (x * 100).roundToDouble() / 100;
      final savings = r2(
        _list(st, 'savings').fold(0.0, (a, g) => a + _num(g['current'])),
      );
      final invest = r2(investmentsTotals(st, now).total);
      final wallets = r2(
        activeWallets(st).fold(0.0, (a, w) => a + walletBalance(st, w, today)),
      );
      final debts = r2(debtTotals(s.debts).total);
      final net = r2(savings + invest + wallets - debts);
      return HomeCardView(
        title: label,
        figure: _rm(net),
        figureNeg: net < 0,
        lines: [tr('Savings, investments and wallets, minus debts.')],
        rows: [
          (
            name: tr('Savings goals'),
            value: _rm(savings),
            bar: null,
            over: false,
          ),
          (name: tr('Investments'), value: _rm(invest), bar: null, over: false),
          (name: tr('Wallets'), value: _rm(wallets), bar: null, over: false),
          (name: tr('Debts'), value: '− ${_rm(debts)}', bar: null, over: false),
        ],
      );
  }
  return HomeCardView(title: label);
}

/// Top spending (#home-cats): the month's three biggest categories as bars.
HomeCardView? topSpendingView(DuitfulState s, DateTime now) {
  final d = homeCats(s.raw, now);
  if (d == null) return null;
  return HomeCardView(
    title: tr('Top spending'),
    sub: d.sub,
    rows: [
      for (final r in d.rows)
        (name: r.name, value: r.amount, bar: r.share, over: false),
    ],
  );
}

/// A dashboard card on Home.
class HomeDashCard extends StatelessWidget {
  const HomeDashCard({
    super.key,
    required this.view,
    required this.linkLabel,
    required this.onOpen,
  });

  final HomeCardView view;
  final String linkLabel;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final c = DuitfulColors.of(context);
    final v = view;
    return LedgerCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          CardHead(
            title: v.title,
            trailing: v.sub.isEmpty
                ? null
                : Text(v.sub, style: DuitfulType.label(c, size: 13)),
          ),
          if (v.empty != null)
            Text(v.empty!, style: DuitfulType.label(c, size: 14.4)),
          if (v.figure != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Text.rich(
                TextSpan(
                  children: [
                    if (v.caption != null)
                      TextSpan(
                        text: '${v.caption} ',
                        style: DuitfulType.label(c, size: 13),
                      ),
                    TextSpan(
                      text: v.figure,
                      style: DuitfulType.figure(
                        c,
                        weight: FontWeight.w600,
                        size: 22,
                        color: v.figureNeg ? c.danger : null,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          for (final r in v.rows) _Row(row: r),
          for (final l in v.lines)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(l, style: DuitfulType.label(c, size: 13.6)),
            ),
          Align(
            alignment: Alignment.centerLeft,
            child: Padding(
              padding: const EdgeInsets.only(top: 6),
              child: LinkButton(label: linkLabel, onTap: onOpen),
            ),
          ),
        ],
      ),
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({required this.row});
  final HomeCardRow row;

  @override
  Widget build(BuildContext context) {
    final c = DuitfulColors.of(context);
    final bar = row.bar;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  row.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: DuitfulType.body(c, size: 14.5),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                row.value,
                style: DuitfulType.figure(
                  c,
                  weight: FontWeight.w600,
                  size: 14.5,
                  color: row.over ? c.danger : null,
                ),
              ),
            ],
          ),
          if (bar != null) ...[
            const SizedBox(height: 5),
            ClipRRect(
              borderRadius: DuitfulRadii.pillAll,
              child: SizedBox(
                height: 6,
                child: Stack(
                  children: [
                    Positioned.fill(
                      child: ColoredBox(
                        color: DuitfulColors.tint(c.primary, 0.1),
                      ),
                    ),
                    FractionallySizedBox(
                      widthFactor: bar.clamp(0.0, 1.0),
                      child: ColoredBox(
                        color: row.over ? c.danger : c.primary,
                        child: const SizedBox.expand(),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
