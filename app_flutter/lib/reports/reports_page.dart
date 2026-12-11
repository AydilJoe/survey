/// Reports (#tab-reports, renderReports in app/reports.js): the monthly
/// recap, the filters, the headline, spending by category, the trend and
/// the top 5 entries. Every figure and word comes from reportsView and
/// recapFacts in lib/data/reports.dart; this file only draws them.
library;

import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../data/monthly.dart' show dayTitle;
import '../data/reports.dart';
import '../data/state.dart';
import '../theme/theme.dart';
import '../theme/tokens.dart';
import '../widgets/ledger_card.dart';
import '../widgets/sub_page.dart';

class ReportsPage extends StatefulWidget {
  const ReportsPage({
    super.key,
    required this.state,
    required this.now,
    this.onEdit,
    this.onFilter,
    this.filter = const ReportsFilter(),
  });

  final DuitfulState state;
  final DateTime now;

  /// A Top 5 row: the entry's edit sheet. Returns once it closes.
  final Future<void> Function(String id)? onEdit;

  /// Each filter change, for the shell to keep.
  final ValueChanged<ReportsFilter>? onFilter;

  /// The filter to open with (kept for the session by the shell).
  final ReportsFilter filter;

  @override
  State<ReportsPage> createState() => _ReportsPageState();
}

class _ReportsPageState extends State<ReportsPage> {
  late ReportsFilter _f = widget.filter;

  Json get _raw => widget.state.raw;

  @override
  void setState(VoidCallback fn) {
    super.setState(fn);
    widget.onFilter?.call(_f);
  }

  Future<void> _pickDay(bool start) async {
    final (a, b) = reportsRange(_f, widget.now);
    final cur = DateTime.parse(start ? a : b);
    final picked = await showDatePicker(
      context: context,
      initialDate: cur,
      firstDate: DateTime(2000),
      lastDate: DateTime(widget.now.year + 1, 12, 31),
    );
    if (picked == null || !mounted) return;
    setState(
      () => _f = start
          ? _f.copyWith(customStart: dayIso(picked))
          : _f.copyWith(customEnd: dayIso(picked)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = DuitfulColors.of(context);
    final v = reportsView(_raw, _f, widget.now);
    final recap = recapFacts(_raw, dayIso(widget.now));
    return SubPage(
      title: 'Reports',
      children: [
        if (recap != null)
          LedgerCard(
            key: const Key('recap-card'),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                CardHead(title: recap.title),
                Text(
                  recapText(recap),
                  key: const Key('recap-text'),
                  style: DuitfulType.body(c, size: 15),
                ),
              ],
            ),
          ),
        _filters(c, v),
        _headline(c, v),
        _pie(c, v),
        _trend(c, v),
        _top(c, v),
      ],
    );
  }

  Widget _filters(DuitfulColors c, ReportsView v) {
    final (a, b) = reportsRange(_f, widget.now);
    return LedgerCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final (p, label) in kReportsPresets)
                ChoiceChip(
                  key: Key('reports-preset-$p'),
                  label: Text(label),
                  selected: _f.preset == p,
                  showCheckmark: false,
                  onSelected: (_) =>
                      setState(() => _f = _f.pick(p, widget.now)),
                ),
            ],
          ),
          if (_f.preset == 'custom') ...[
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: _dateButton(c, 'From', a, 'reports-from', true),
                ),
                const SizedBox(width: 8),
                Expanded(child: _dateButton(c, 'To', b, 'reports-to', false)),
              ],
            ),
          ],
          const SizedBox(height: 12),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final (k, label) in kReportsKinds)
                FilterChip(
                  key: Key('reports-kind-$k'),
                  label: Text(label),
                  selected: _f.kinds.contains(k),
                  onSelected: (on) => setState(() {
                    final next = {..._f.kinds};
                    on ? next.add(k) : next.remove(k);
                    _f = _f.copyWith(kinds: next);
                  }),
                ),
            ],
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            key: const Key('reports-category'),
            initialValue: v.category,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Category'),
            items: [
              const DropdownMenuItem(value: '', child: Text('All categories')),
              for (final cat in v.categories)
                DropdownMenuItem(value: cat, child: Text(cat)),
            ],
            onChanged: (x) =>
                setState(() => _f = _f.copyWith(category: x ?? '')),
          ),
        ],
      ),
    );
  }

  Widget _dateButton(
    DuitfulColors c,
    String label,
    String iso,
    String key,
    bool start,
  ) => OutlinedButton(
    key: Key(key),
    onPressed: () => _pickDay(start),
    style: OutlinedButton.styleFrom(
      minimumSize: const Size(44, 48),
      alignment: Alignment.centerLeft,
    ),
    child: Text(
      '$label · ${dayTitle(iso, widget.now)}',
      style: DuitfulType.label(c, size: 14, color: c.text),
      overflow: TextOverflow.ellipsis,
    ),
  );

  Widget _headline(DuitfulColors c, ReportsView v) {
    Widget stat(String label, String value, {String? sub, String? key}) =>
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: DuitfulType.label(c, size: 12)),
            Text(
              value,
              key: key == null ? null : Key(key),
              style: DuitfulType.figure(c, size: 17, weight: FontWeight.w600),
            ),
            if (sub != null) Text(sub, style: DuitfulType.label(c, size: 12)),
          ],
        );
    final vs = v.vs;
    return LedgerCard(
      key: const Key('reports-headline'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            v.range,
            key: const Key('reports-range'),
            style: DuitfulType.label(c, size: 14, color: c.text),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(child: stat('Total', v.total, key: 'reports-total')),
              Expanded(child: stat('Avg / day', v.avg)),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: stat(
                  'Entries',
                  '${v.count}',
                  sub: v.countSub,
                  key: 'reports-count',
                ),
              ),
              Expanded(child: stat('Biggest day', v.biggest)),
            ],
          ),
          if (vs != null) ...[
            const SizedBox(height: 10),
            Text.rich(
              key: const Key('reports-mom'),
              TextSpan(
                style: DuitfulType.label(c, size: 13),
                children: [
                  TextSpan(text: vs.text),
                  if (vs.change.isNotEmpty)
                    TextSpan(
                      text: ' ${vs.change}',
                      semanticsLabel: vs.title.isEmpty ? null : vs.title,
                      style: TextStyle(
                        fontWeight: FontWeight.w600,
                        color: vs.up
                            ? c.danger
                            : vs.down
                            ? c.gain
                            : c.muted,
                      ),
                    ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _pie(DuitfulColors c, ReportsView v) {
    return LedgerCard(
      key: const Key('reports-pie'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CardHead(
            title: 'Spending by category',
            trailing: v.spendTotal.isEmpty
                ? null
                : Text(v.spendTotal, style: DuitfulType.label(c, size: 12)),
          ),
          if (v.kindNote)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(
                'Pie always shows expenses — debt & savings are separate '
                'kinds.',
                key: const Key('reports-kind-note'),
                style: DuitfulType.label(c, size: 12),
              ),
            ),
          if (v.slices.isEmpty)
            Text(
              'No categorized spending in this period.',
              key: const Key('reports-pie-empty'),
              style: DuitfulType.label(c, size: 14),
            )
          else
            LayoutBuilder(
              builder: (context, box) {
                final pie = Semantics(
                  image: true,
                  label: v.slices
                      .map((s) => '${s.name} ${s.amount}, ${s.pct}')
                      .join('; '),
                  child: SizedBox.square(
                    dimension: 150,
                    child: CustomPaint(painter: _PiePainter(v.slices, c.card)),
                  ),
                );
                final legend = Column(
                  children: [for (final s in v.slices) _legendRow(c, s)],
                );
                return box.maxWidth >= 420
                    ? Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          pie,
                          const SizedBox(width: 16),
                          Expanded(child: legend),
                        ],
                      )
                    : Column(
                        children: [pie, const SizedBox(height: 12), legend],
                      );
              },
            ),
        ],
      ),
    );
  }

  Widget _legendRow(DuitfulColors c, PieSlice s) => Padding(
    key: Key('reports-legend-${s.name}'),
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Row(
      children: [
        Container(
          width: 10,
          height: 10,
          decoration: BoxDecoration(
            color: Color(kChartColors[s.colour]),
            borderRadius: BorderRadius.circular(3),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                s.name,
                style: DuitfulType.label(c, size: 14, color: c.text),
              ),
              Text(
                '${s.pct} · ${s.count}',
                style: DuitfulType.label(c, size: 12),
              ),
            ],
          ),
        ),
        Text(s.amount, style: DuitfulType.figure(c, size: 14)),
      ],
    ),
  );

  Widget _trend(DuitfulColors c, ReportsView v) {
    const chart = 120.0;
    return LedgerCard(
      key: const Key('reports-trend'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CardHead(title: 'Trend'),
          Text(
            v.trendHint,
            key: const Key('reports-trend-hint'),
            style: DuitfulType.label(c, size: 12),
          ),
          const SizedBox(height: 10),
          if (v.trend.isEmpty)
            Text(
              'Nothing logged in this period.',
              style: DuitfulType.label(c, size: 14),
            )
          else
            SizedBox(
              height: chart + 40,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  for (final (i, b) in v.trend.indexed)
                    Expanded(
                      child: Semantics(
                        label: '${b.label}: ${b.total}',
                        excludeSemantics: true,
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: [
                            if (b.value.isNotEmpty)
                              FittedBox(
                                child: Text(
                                  b.value,
                                  style: DuitfulType.label(c, size: 10),
                                ),
                              ),
                            Container(
                              margin: const EdgeInsets.symmetric(horizontal: 1),
                              height: b.height > 0
                                  ? math.max(2, b.height * chart)
                                  : 0,
                              decoration: BoxDecoration(
                                color: c.brand,
                                borderRadius: const BorderRadius.vertical(
                                  top: Radius.circular(3),
                                ),
                              ),
                            ),
                            const SizedBox(height: 4),
                            SizedBox(
                              height: 16,
                              child:
                                  !v.dense ||
                                      i == 0 ||
                                      i == v.trend.length - 1 ||
                                      i % 7 == 0
                                  ? FittedBox(
                                      child: Text(
                                        b.label,
                                        style: DuitfulType.label(c, size: 10),
                                      ),
                                    )
                                  : null,
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _top(DuitfulColors c, ReportsView v) {
    return LedgerCard(
      key: const Key('reports-top'),
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CardHead(title: 'Top 5 entries'),
          if (v.top.isEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(
                'Nothing logged in this period.',
                style: DuitfulType.label(c, size: 14),
              ),
            ),
          for (final r in v.top)
            Material(
              type: MaterialType.transparency,
              child: ListTile(
                key: Key('reports-top-${r.id}'),
                contentPadding: EdgeInsets.zero,
                title: Text(
                  r.name,
                  style: DuitfulType.label(c, size: 15, color: c.text),
                ),
                subtitle: Text(r.meta, style: DuitfulType.label(c, size: 12)),
                trailing: Text(
                  r.amount,
                  style: DuitfulType.figure(c, weight: FontWeight.w600),
                ),
                onTap: widget.onEdit == null
                    ? null
                    : () async {
                        await widget.onEdit!(r.id);
                        if (mounted) setState(() {});
                      },
              ),
            ),
        ],
      ),
    );
  }
}

/// The doughnut: one arc per slice, a card-coloured hole.
class _PiePainter extends CustomPainter {
  _PiePainter(this.slices, this.hole);
  final List<PieSlice> slices;
  final Color hole;

  @override
  void paint(Canvas canvas, Size size) {
    final total = slices.fold(0.0, (s, x) => s + x.value);
    if (total <= 0) return;
    final rect = Offset.zero & size;
    var a = -math.pi / 2;
    final p = Paint()..style = PaintingStyle.fill;
    for (final s in slices) {
      final sweep = s.value / total * math.pi * 2;
      p.color = Color(kChartColors[s.colour]);
      canvas.drawArc(rect, a, sweep, true, p);
      a += sweep;
    }
    canvas.drawCircle(
      rect.center,
      size.shortestSide * 0.3,
      Paint()..color = hole,
    );
  }

  @override
  bool shouldRepaint(_PiePainter old) =>
      old.slices != slices || old.hole != hole;
}
