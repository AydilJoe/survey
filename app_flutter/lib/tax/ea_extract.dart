/// Reading a Borang EA (C.P.8A), the yearly statement of remuneration a
/// Malaysian employer gives each employee: app/ea-extract.js, golden-tested
/// against it (tool/tax/gen_ea_golden.mjs).
///
/// Pure functions over text lines. Nothing here guesses: a figure is filled
/// only when the form prints it on a labelled line, and the Section B total
/// is only CHECKED against the items, never adjusted. Labels are matched in
/// Malay and English, since employers use either form.
library;

import '../data/js.dart' show jsRound;

part 'ea_tables.g.dart';

class EaField {
  const EaField(
    this.id,
    this.sec,
    this.code,
    this.label,
    this.reSrc, {
    this.not,
    this.sameLine = false,
  });
  final String id;

  /// The form's section letters the label is looked for in.
  final String sec;
  final String code;

  /// English label, translated where shown.
  final String label;
  final String reSrc;
  final String? not;
  final bool sameLine;
}

RegExp _re(String s) => RegExp(s, caseSensitive: false);

final List<(EaField, RegExp, RegExp?)> _fields = [
  for (final f in kEaFieldsSrc)
    (f, _re(f.reSrc), f.not == null ? null : _re(f.not!)),
];
final Map<String, RegExp> _sections = {
  for (final e in kEaSectionsSrc.entries) e.key: _re(e.value),
};

List<EaField> get kEaFields => kEaFieldsSrc;

/// The items that make up the Section B (and C) total.
const kEaIncomeParts = [
  'b1a', 'b1b', 'b1c', 'b1d', 'b1e', 'b1f', 'arrears', //
  'b2', 'b3', 'b4', 'b5', 'c1', 'c2',
];

EaField? eaField(String id) =>
    kEaFieldsSrc.where((f) => f.id == id).firstOrNull;

// One money figure: 1,234.56 / 1234.56 / RM1,234.56. Two decimals required,
// so dates, IC numbers and counts never read as money.
final _money = RegExp(r'(?<![\d.,])(\d{1,3}(?:,\d{3})+|\d+)\.(\d{2})(?![\d.])');

List<double> eaMoneyIn(String text) => [
  for (final m in _money.allMatches(text))
    jsRound(
          double.parse('${m.group(1)!.replaceAll(',', '')}.${m.group(2)}') *
              100,
        ) /
        100,
];

final _yearEnded = _re(
  r'(?:tahun berakhir|year ended)\s*31\s*(?:disember|december)\s*(20\d{2})',
);
final _yearField = _re(
  r'(?:tahun|year)\s*(?:saraan|of remuneration)?\s*[:.]?\s*(20\d{2})\b',
);

int eaFindYear(List<String> texts) {
  final all = texts.join('\n');
  final m = _yearEnded.firstMatch(all) ?? _yearField.firstMatch(all);
  return m == null ? 0 : int.parse(m.group(1)!);
}

Map<String, (int, int)> _ranges(List<String> texts) {
  final at = <String, int>{};
  for (var i = 0; i < texts.length; i++) {
    for (final e in _sections.entries) {
      if (!at.containsKey(e.key) && e.value.hasMatch(texts[i])) at[e.key] = i;
    }
  }
  final order = [
    for (final k in ['B', 'C', 'D', 'E', 'F'])
      if (at.containsKey(k)) k,
  ]..sort((a, b) => at[a]!.compareTo(at[b]!));
  return {
    for (var i = 0; i < order.length; i++)
      order[i]: (
        at[order[i]]!,
        i + 1 < order.length ? at[order[i + 1]]! : texts.length,
      ),
  };
}

class EaFigure {
  EaFigure(this.value, this.line, {this.ai = false});
  double value;
  final String line;
  final bool ai;
  Map<String, Object?> toJson() => {'value': value, 'line': line};
}

class EaResult {
  EaResult({
    required this.year,
    required this.fields,
    required this.sumB,
    required this.parts,
    required this.totalCheck,
  });

  /// Year of remuneration, or 0.
  int year;

  /// Only the figures the form prints, in form order.
  final Map<String, EaFigure> fields;

  /// The B (and C) items that were found, added.
  double sumB;
  List<String> parts;

  /// 'ok', 'mismatch' or 'none'.
  String totalCheck;

  Map<String, Object?> toJson() => {
    'year': year,
    'fields': {for (final e in fields.entries) e.key: e.value.toJson()},
    'sumB': sumB,
    'parts': parts,
    'totalCheck': totalCheck,
  };
}

EaResult eaExtract(List<String> texts) {
  final ranges = _ranges(texts);
  (int, int) span(String sec) {
    final parts = [for (final k in sec.split('')) ?ranges[k]];
    if (parts.isEmpty) return (0, texts.length);
    return (
      parts.map((p) => p.$1).reduce((a, b) => a < b ? a : b),
      parts.map((p) => p.$2).reduce((a, b) => a > b ? a : b),
    );
  }

  bool isLabel(String t, EaField self) => _fields.any(
    (f) =>
        f.$1 != self &&
        f.$2.hasMatch(t) &&
        !(f.$3 != null && f.$3!.hasMatch(t)),
  );
  final fields = <String, EaFigure>{};
  final used = <int>{};
  for (final (f, re, not) in _fields) {
    var (from, to) = span(f.sec);
    // The total sits under Section B/C, before D.
    if (f.id == 'bTotal' && ranges['D'] != null) {
      to = to < ranges['D']!.$1 ? to : ranges['D']!.$1;
    }
    for (var i = from; i < to && !fields.containsKey(f.id); i++) {
      final t = texts[i];
      if (!re.hasMatch(t) ||
          (not != null && not.hasMatch(t)) ||
          used.contains(i)) {
        continue;
      }
      // A heading line names the section, not a figure.
      if (f.id != 'bTotal' &&
          _sections.values.any((s) => s.hasMatch(t)) &&
          eaMoneyIn(t).isEmpty) {
        continue;
      }
      var money = eaMoneyIn(t);
      var at = i;
      // The figure on the next line or two, unless that line is another
      // item's label.
      for (
        var j = i + 1;
        money.isEmpty && !f.sameLine && j <= i + 2 && j < to;
        j++
      ) {
        if (isLabel(texts[j], f)) break;
        money = eaMoneyIn(texts[j]);
        at = j;
      }
      if (money.isEmpty) continue;
      used.add(at);
      fields[f.id] = EaFigure(money.last, texts[at].trim());
    }
  }
  final res = EaResult(
    year: eaFindYear(texts),
    fields: fields,
    sumB: 0,
    parts: const [],
    totalCheck: 'none',
  );
  eaRecheck(res);
  return res;
}

/// sumB, parts and the total check from the figures there now (a printed
/// total is never changed).
void eaRecheck(EaResult res) {
  final f = res.fields;
  final parts = [
    for (final id in kEaIncomeParts)
      if (f.containsKey(id)) id,
  ];
  var s = 0.0;
  for (final id in parts) {
    s += f[id]!.value * 100;
  }
  res.parts = parts;
  res.sumB = jsRound(s) / 100;
  res.totalCheck = f['bTotal'] == null || parts.isEmpty
      ? 'none'
      : (f['bTotal']!.value - res.sumB).abs() < 0.005
      ? 'ok'
      : 'mismatch';
}
