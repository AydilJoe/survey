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
import '../widgets/glyphs.dart';
import '../widgets/ledger_card.dart';
import '../widgets/sub_page.dart';
import '../i18n.dart';
import '../pro/ai_plus.dart' show AiPlusApi;
import '../pro/ai_plus_sheet.dart' show aiHub;
import '../pro/recap_ai.dart';
import '../widgets/buttons.dart';
import '../story/story_facts.dart';
import '../story/story_page.dart';
import '../milestones/milestone_ui.dart';

class ReportsPage extends StatefulWidget {
  const ReportsPage({
    super.key,
    required this.state,
    required this.now,
    this.onEdit,
    this.onFilter,
    this.filter = const ReportsFilter(),
    this.api,
    this.onChanged,
    this.say,
  });

  /// Kira AI+ (tests); else the app's own.
  final AiPlusApi? api;

  /// Saves the vault (the recap cache).
  final VoidCallback? onChanged;

  /// A toast.
  final ValueChanged<String>? say;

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

  bool _recapBusy = false;
  String _recapAsked = '';

  AiPlusApi? get _api => widget.api ?? aiHub?.api;

  void _save() => widget.onChanged?.call();

  /// Automatic Kira AI+ recap: once the preview was agreed to, once a day.
  void _recapAuto(RecapFacts f) {
    final lines = recapFactLines(f);
    if (_recapBusy || _recapAsked == lines || _api == null) return;
    if (!recapCloudDue(_raw, f, widget.now)) return;
    _recapAsked = lines;
    _recapBusy = true;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      try {
        await recapAskCloud(
          context,
          state: widget.state,
          api: _api!,
          facts: f,
          now: widget.now,
          save: _save,
        );
      } finally {
        _recapBusy = false;
      }
      if (mounted) super.setState(() {});
    });
  }

  Future<void> _recapTap(RecapFacts f) async {
    final api = _api;
    if (_recapBusy || api == null) return;
    super.setState(() => _recapBusy = true);
    var text = '';
    try {
      text = await recapAskCloud(
        context,
        state: widget.state,
        api: api,
        facts: f,
        now: widget.now,
        save: _save,
        tap: true,
      );
    } finally {
      _recapBusy = false;
    }
    if (!mounted) return;
    super.setState(() {});
    if (text.isEmpty && aiKindPreviewed(_raw, 'recap-write')) {
      widget.say?.call(recapCloudFailed);
    }
  }

  /// The phone's own rewording, once known; asks once per set of facts.
  String? _recapDevice(RecapFacts f) {
    final key = '${recapFactLines(f)}|$appLang';
    final had = recapDeviceCache[key];
    if (had != null) return had.isEmpty ? null : had;
    recapAskDevice(_raw, f).then((text) {
      if (text.isNotEmpty && mounted) super.setState(() {});
    });
    return null;
  }

  Widget _recap(DuitfulColors c, RecapFacts recap) {
    final cloudOn = recapCloudOn(_raw, widget.now);
    final cloud = cloudOn ? recapCloudText(_raw, recap) : null;
    if (cloudOn && cloud == null) _recapAuto(recap);
    final ask =
        cloudOn && cloud == null && !aiKindPreviewed(_raw, 'recap-write');
    final device = cloudOn ? null : _recapDevice(recap);
    return LedgerCard(
      key: const Key('recap-card'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CardHead(title: recap.title, glyph: Glyph.sparkle),
          Text(
            cloud ?? device ?? recapText(recap),
            key: const Key('recap-text'),
            style: DuitfulType.body(c, size: 15),
          ),
          if (cloud != null) ...[
            const SizedBox(height: 6),
            Text(
              'AI+ · ${tr("Written by Kira AI+ from your month's totals only.")}',
              key: const Key('recap-tag-cloud'),
              style: DuitfulType.body(c, size: 13).copyWith(color: c.ink2),
            ),
          ],
          if (device != null) ...[
            const SizedBox(height: 6),
            Text(
              tr(
                "Written by your phone's AI from your own figures. "
                'Nothing left your phone.',
              ),
              key: const Key('recap-tag'),
              style: DuitfulType.body(c, size: 13).copyWith(color: c.ink2),
            ),
          ],
          if (ask) ...[
            const SizedBox(height: 8),
            DuitfulButton(
              key: const Key('recap-ai-btn'),
              label: 'AI+ · ${tr('Write it with Kira AI+')}',
              look: ButtonLook.ghost,
              onPressed: _recapBusy ? null : () => _recapTap(recap),
            ),
          ],
        ],
      ),
    );
  }

  /// Kira's story: last month, and the year in December and January.
  Widget? _story(DuitfulColors c) {
    final today = dayIso(widget.now);
    final month = storyForMonth(_raw, storyLastMonth(today), today);
    final y = storyYearOnOffer(today);
    final year = y == null ? null : storyForYear(_raw, y, today);
    final showMonth = storyHasData(month);
    final showYear = year != null && storyHasData(year);
    if (!showMonth && !showYear) return null;
    return LedgerCard(
      key: const Key('story-card'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CardHead(title: tr("Kira's story"), glyph: Glyph.sparkle),
          Text(
            tr(
              'A few slides about how it went. Percentages only, so you can share them.',
            ),
            style: DuitfulType.body(c, size: 15),
          ),
          const SizedBox(height: DuitfulSpace.s12),
          Wrap(
            spacing: DuitfulSpace.s8,
            runSpacing: DuitfulSpace.s8,
            children: [
              if (showYear)
                DuitfulButton(
                  key: const Key('story-open-year'),
                  label: tr('Your {period}', {'period': year.label}),
                  onPressed: () => openStory(context, year),
                ),
              if (showMonth)
                DuitfulButton(
                  key: const Key('story-open-month'),
                  label: tr('Your {period}', {'period': month.label}),
                  look: showYear ? ButtonLook.ghost : ButtonLook.primary,
                  onPressed: () => openStory(context, month),
                ),
            ],
          ),
        ],
      ),
    );
  }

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
      title: tr('Reports'),
      children: [
        ?_story(c),
        MilestonesCard(raw: _raw, today: dayIso(widget.now)),
        if (recap != null) _recap(c, recap),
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
            decoration: InputDecoration(labelText: tr('Category')),
            items: [
              DropdownMenuItem(value: '', child: Text(tr('All categories'))),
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
              Expanded(child: stat(tr('Avg / day'), v.avg)),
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
              Expanded(child: stat(tr('Biggest day'), v.biggest)),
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
            title: tr('Spending by category'),
            glyph: Glyph.tag,
            trailing: v.spendTotal.isEmpty
                ? null
                : Text(v.spendTotal, style: DuitfulType.label(c, size: 12)),
          ),
          if (v.kindNote)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(
                tr(
                  'This list always shows spending — debt payments and savings '
                  'are separate kinds.',
                ),
                key: const Key('reports-kind-note'),
                style: DuitfulType.label(c, size: 12),
              ),
            ),
          if (v.slices.isEmpty)
            Text(
              tr('No categorized spending in this period.'),
              key: const Key('reports-pie-empty'),
              style: DuitfulType.label(c, size: 14),
            )
          else
            Semantics(
              container: true,
              label: v.slices
                  .map((s) => '${s.name} ${s.amount}, ${s.pct}')
                  .join('; '),
              child: ExcludeSemantics(
                child: Column(
                  children: [
                    for (final (i, s) in v.slices.indexed)
                      _legendRow(c, s, max: v.slices.first.value, top: i == 0),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }

  /// 2.0: a ranked list, biggest first. One accent: only the top
  /// category's bar is ink blue; the rest are quiet grey.
  Widget _legendRow(
    DuitfulColors c,
    PieSlice s, {
    required double max,
    required bool top,
  }) => Padding(
    key: Key('reports-legend-${s.name}'),
    padding: const EdgeInsets.symmetric(vertical: 8),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            Expanded(
              child: Text(
                s.name,
                style: DuitfulType.label(c, size: 14, color: c.text),
              ),
            ),
            Text(
              '${s.pct} · ${s.count}  ',
              style: DuitfulType.label(c, size: 12),
            ),
            Text(s.amount, style: DuitfulType.figure(c, size: 14)),
          ],
        ),
        const SizedBox(height: 4),
        LayoutBuilder(
          builder: (context, box) => Align(
            alignment: Alignment.centerLeft,
            child: Container(
              height: 4,
              width: max <= 0
                  ? 0
                  : (box.maxWidth * s.value / max).clamp(2.0, box.maxWidth),
              decoration: BoxDecoration(
                color: top ? c.primary : DuitfulColors.tint(c.muted, 0.45),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
        ),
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
          CardHead(title: tr('Trend'), glyph: Glyph.reports),
          Text(
            v.trendHint,
            key: const Key('reports-trend-hint'),
            style: DuitfulType.label(c, size: 12),
          ),
          const SizedBox(height: 10),
          if (v.trend.isEmpty)
            Text(
              tr('Nothing logged in this period.'),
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
          CardHead(title: tr('Top 5 entries'), glyph: Glyph.moneyOut),
          if (v.top.isEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(
                tr('Nothing logged in this period.'),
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
