// The Borang EA scanner (taxOpenEa and the ea-* parts of app/tax.js): a PDF,
// photos or the phone's document scanner, read on the phone with the
// statement readers; each printed figure in a box to check, then Save puts
// the total, PCB and EPF into that year's details and SOCSO / EIS into one
// claim. Only printed figures fill; a total that isn't its items says Check
// and is never adjusted. Free, no scan quota; nothing read is kept.
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../add/sheet_parts.dart';
import '../data/glance.dart' show toSen;
import '../data/js.dart' show jsRound;
import '../data/money_out.dart' show Choice;
import '../data/state.dart' hide Json;
import '../i18n.dart';
import '../capture/transfer_read.dart' show aiCloudImage;
import '../money.dart';
import '../pro/ai_cloud.dart' show aiCloudAllowed;
import '../pro/ai_plus.dart' show AiPlusApi;
import '../scan/receipt_ai.dart' show receiptPhotoBytes, receiptRetryAllowed;
import '../scan/phone_kit.dart';
import '../statement/statement_read.dart';
import '../statement/statement_sheet.dart'
    show
        stmtFilePicker,
        stmtReadBytes,
        stmtReadPdf,
        stmtReadScanPdf,
        stmtReadPhotos;
import '../theme/theme.dart';
import '../theme/tokens.dart';
import '../widgets/buttons.dart';
import 'ea_ai.dart';
import 'ea_extract.dart';
import 'tax_rules.dart';
import 'tax_vault.dart';
import 'tax_view.dart';

/// Which saved figure each EA box fills (EA_TO_FIGURE).
const kEaToFigure = {'bTotal': 'income', 'd1': 'pcb', 'e1': 'epf'};

/// Printed on the form, not used by the estimate yet (EA_UNUSED).
const kEaUnused = ['d2', 'd3', 'd4', 'd5'];

String _rm(double x) => formatRm(toSen(x));

/// "B1(a) Salary".
String eaLabel(String id) {
  final f = eaField(id);
  return f == null ? id : '${f.code} ${tr(f.label)}'.trim();
}

/// taxEaYears: the years the rules have figures for, from the year before
/// the first (last year's EA arrives in the new year) to this year, plus the
/// year on screen. Newest first.
List<int> taxEaYears(TaxRules rules, int onScreen, DateTime now) {
  final ys = <int>{};
  final s = rules.schedule;
  if (s?['income_tax_by_ya'] case final Map by) {
    for (final k in by.keys) {
      final y = int.tryParse('$k') ?? 0;
      if (y != 0) ys.add(y);
    }
  }
  if (s?['tax_relief_categories'] case final List cats) {
    for (final cat in cats) {
      if (cat is! Map || cat['items'] is! List) continue;
      for (final it in cat['items'] as List) {
        ys.addAll(taxLimitYears(it));
      }
    }
  }
  final known = ys.toList()..sort();
  final out = <int>{onScreen};
  if (known.isNotEmpty) {
    final last = now.year < known.last ? now.year : known.last;
    for (var y = known.first - 1; y <= last; y++) {
      out.add(y);
    }
  }
  return out.toList()..sort((a, b) => b - a);
}

/// The SOCSO / EIS claim an earlier EA made for [year] (taxEaSocsoClaim).
Map? taxEaSocsoClaim(Json st, int year) {
  for (final c in (taxStateMut(st)['claims'] as List)) {
    if (c is Map &&
        c['relief'] == 'socso' &&
        (c['entryId'] ?? '') == '' &&
        c['note'] == 'Borang EA' &&
        '${c['date']}'.startsWith('$year-')) {
      return c;
    }
  }
  return null;
}

/// eaSave: the figures into [year], one SOCSO / EIS claim, and the page
/// moves to that year. Returns the toast.
String eaSave(
  Json st,
  TaxRules rules,
  DateTime now,
  int year,
  Map<String, double?> v, {
  String Function()? newId,
}) {
  for (final e in kEaToFigure.entries) {
    final x = v[e.key];
    if (x != null) taxSetFigure(st, e.value, x, year);
  }
  final socso = jsRound(((v['e2'] ?? 0) + (v['eis'] ?? 0)) * 100) / 100;
  if (socso > 0 && rules.reliefFor(year, 'socso') != null) {
    final old = taxEaSocsoClaim(st, year);
    if (old != null) {
      old['amount'] = socso;
    } else {
      final c = taxClaimRecord(
        rules,
        id: (newId ?? uid)(),
        entryId: '',
        relief: 'socso',
        sub: '',
        amount: socso,
        date: '$year-12-31',
        note: 'Borang EA',
      );
      if (c != null) taxPutClaim(st, c);
    }
  }
  final moved = year != taxYearOf(rules, st, now);
  if (moved) taxStateMut(st)['year'] = year;
  return moved
      ? tr('EA form saved to {ya}', {'ya': rules.yearLabel(year)})
      : tr('EA form saved');
}

/// Opens the scanner; resolves with the toast after a save, else null.
Future<String?> openEaSheet(
  BuildContext context, {
  required DuitfulState state,
  required TaxRules rules,
  required DateTime now,
  required void Function() save,
  PhoneKit? kit,
  AiPlusApi? api,
}) => showDuitfulSheet<String>(
  context,
  (_) => EaSheet(
    state: state,
    rules: rules,
    now: now,
    save: save,
    kit: kit ?? phoneKit,
    api: api,
  ),
);

class EaSheet extends StatefulWidget {
  const EaSheet({
    super.key,
    required this.state,
    required this.rules,
    required this.now,
    required this.save,
    required this.kit,
    this.api,
  });

  final DuitfulState state;
  final TaxRules rules;
  final DateTime now;
  final void Function() save;
  final PhoneKit kit;

  /// Kira AI+ (tests); else the app's own.
  final AiPlusApi? api;

  @override
  State<EaSheet> createState() => _EaSheetState();
}

enum _Stage { pick, password, review }

class _EaSheetState extends State<EaSheet> {
  var _stage = _Stage.pick;
  String _status = '';
  bool _busy = false;
  Uint8List? _file;
  final _pw = TextEditingController();
  EaResult? _res;
  final Map<String, double?> _values = {};
  final Map<String, TextEditingController> _boxes = {};
  int _printedYear = 0;
  int _year = 0;

  // Kira AI+ (ea-read): the phone's text, page 1 of a photo, the boxes it
  // filled and the boxes the person typed in.
  String _text = '';
  String? _photo;
  bool _assisting = false, _retried = false;
  final Set<String> _ai = {};
  final Set<String> _typedIds = {};

  AiPlusApi? get _api => widget.api ?? eaAiApi();

  Json get _st => widget.state.raw;
  int get _onScreen => taxYearOf(widget.rules, _st, widget.now);
  late final List<int> _years = taxEaYears(widget.rules, _onScreen, widget.now);

  @override
  void dispose() {
    _pw.dispose();
    for (final b in _boxes.values) {
      b.dispose();
    }
    super.dispose();
  }

  static const _noText = "Couldn't read any text on this. Try a sharper photo.";

  void _say(String s) => setState(() => _status = s);
  void _pageSay(int n, int of) =>
      _say(tr('Reading page {n} of {m} on your phone…', {'n': n, 'm': of}));

  Future<void> _choose() async {
    final files = await stmtFilePicker();
    if (!mounted || files.isEmpty) return;
    final pdf = files.where((f) => f.pdf).firstOrNull;
    if (pdf != null) return _fromFile(await stmtReadBytes(pdf.path));
    await _fromPhotos([for (final f in files) f.path]);
  }

  Future<void> _scan() async {
    final out = await widget.kit.scanDocument(pages: 2);
    if (!mounted) return;
    switch (out) {
      case ScanPages(:final paths) when paths.isNotEmpty:
        await _fromPhotos(paths);
      case ScanUnavailable():
        await _choose();
      default:
        break;
    }
  }

  Future<void> _fromFile(Uint8List data, {String? password}) async {
    _file = data;
    _photo = null;
    setState(() {
      _busy = true;
      _status = tr('Reading on your phone…');
    });
    StmtRead read;
    try {
      read = await stmtReadPdf(data, password: password);
    } on StmtReadError catch (e) {
      if (!mounted) return;
      if (e.code == 'password' || e.code == 'wrong-password') {
        setState(() {
          _busy = false;
          _stage = _Stage.password;
          _status = e.code == 'wrong-password'
              ? tr("That password didn't open it.")
              : '';
        });
        return;
      }
      if (e.code != 'scanned') {
        setState(() => _busy = false);
        _say(tr("Couldn't read this PDF."));
        return;
      }
      try {
        read = await stmtReadScanPdf(data, password: password, say: _pageSay);
      } catch (_) {
        if (!mounted) return;
        setState(() => _busy = false);
        _say(tr(_noText));
        return;
      }
    } catch (_) {
      if (!mounted) return;
      setState(() => _busy = false);
      _say(tr("Couldn't read this PDF."));
      return;
    }
    if (!mounted) return;
    _file = null;
    _show(read);
  }

  Future<void> _fromPhotos(List<String> paths) async {
    _file = null;
    _photo = paths.isEmpty ? null : paths.first;
    setState(() => _busy = true);
    try {
      final read = await stmtReadPhotos(paths, say: _pageSay);
      if (!mounted) return;
      _show(read);
    } catch (_) {
      if (!mounted) return;
      setState(() => _busy = false);
      _say(tr(_noText));
    }
  }

  void _show(StmtRead read) {
    final texts = [for (final l in read.lines) l.text];
    final res = eaExtract(texts);
    _text = texts.join('\n');
    _retried = false;
    _ai.clear();
    _typedIds.clear();
    _res = null;
    _showRes(res);
    if (eaWantsCloud(res)) _assist(res);
  }

  void _showRes(EaResult res) {
    setState(() {
      _busy = false;
      if (res.fields.isEmpty) {
        _stage = _Stage.pick;
        _status = tr('No EA figures found. Is this a Borang EA?');
        return;
      }
      _res = res;
      _printedYear = res.year;
      _year = _years.contains(res.year) ? res.year : 0;
      _values
        ..clear()
        ..addAll({for (final e in res.fields.entries) e.key: e.value.value});
      for (final b in _boxes.values) {
        b.dispose();
      }
      _boxes.clear();
      _stage = _Stage.review;
      _status = '';
    });
  }

  /// The text-only check (eaCloudAssist), once per read.
  Future<void> _assist(EaResult res) async {
    final api = _api;
    if (api == null ||
        _text.trim().isEmpty ||
        !aiCloudAllowed(_st, widget.now.millisecondsSinceEpoch)) {
      return;
    }
    final wasEmpty = res.fields.isEmpty;
    setState(() {
      _assisting = true;
      _status = tr('Double-checking with Duitful AI+ (cloud)…');
    });
    final text = _text;
    final ai = await eaCloudRead(
      context,
      state: widget.state,
      api: api,
      text: text,
      now: widget.now,
      save: widget.save,
    );
    if (!mounted || text != _text) return;
    _assisting = false;
    _merge(res, ai, wasEmpty: wasEmpty, image: false, text: text);
  }

  bool get _retryShown =>
      _photo != null &&
      !_assisting &&
      !_retried &&
      _api != null &&
      (_res == null || eaWantsCloud(_res!)) &&
      receiptRetryAllowed(_st, widget.now);

  Future<void> _retry() async {
    final api = _api, path = _photo;
    if (api == null || path == null || _retried || _assisting) return;
    final res =
        _res ??
        EaResult(
          year: 0,
          fields: {},
          sumB: 0,
          parts: const [],
          totalCheck: 'none',
        );
    final wasEmpty = res.fields.isEmpty;
    setState(() {
      _retried = true;
      _assisting = true;
    });
    List<int>? bytes;
    try {
      bytes = await receiptPhotoBytes(path);
    } catch (_) {
      bytes = null;
    }
    if (!mounted) return;
    final text = _text;
    final ai = await eaCloudRead(
      context,
      state: widget.state,
      api: api,
      text: text,
      photo: bytes == null ? null : aiCloudImage(bytes),
      now: widget.now,
      save: widget.save,
    );
    if (!mounted || text != _text) return;
    _assisting = false;
    final added = _merge(res, ai, wasEmpty: wasEmpty, image: true, text: text);
    _say(
      added
          ? tr(
              'Kira AI+ filled what the form prints. Check each figure before you save.',
            )
          : tr("Kira AI+ couldn't read this one. Nothing was changed."),
    );
  }

  /// Puts an answer into empty boxes; true when anything was added.
  bool _merge(
    EaResult res,
    Json? ai, {
    required bool wasEmpty,
    required bool image,
    required String text,
  }) {
    final m = ai == null
        ? (ids: <String>{}, year: 0)
        : eaMergeAi(res, ai, text, image: image, typed: _typedIds);
    if (m.ids.isEmpty && m.year == 0) {
      setState(
        () => _status = wasEmpty
            ? tr('No EA figures found. Is this a Borang EA?')
            : '',
      );
      return false;
    }
    _ai.addAll(m.ids);
    if (wasEmpty || _res == null) {
      _showRes(res);
      _ai.addAll(m.ids);
      return true;
    }
    setState(() {
      for (final id in m.ids) {
        _values[id] = res.fields[id]!.value;
        _boxes.remove(id)?.dispose();
      }
      if (m.year != 0) {
        _printedYear = m.year;
        if (_year == 0 && _years.contains(m.year)) _year = m.year;
      }
      _status = '';
    });
    return true;
  }

  void _openWithPassword() {
    final value = _pw.text;
    _pw.clear(); // never kept
    if (_file != null && value.isNotEmpty) _fromFile(_file!, password: value);
  }

  TextEditingController _box(String id) => _boxes.putIfAbsent(id, () {
    final v = _values[id];
    return TextEditingController(text: v == null ? '' : _plain(v));
  });

  static String _plain(double v) =>
      v == v.roundToDouble() ? v.toStringAsFixed(0) : '$v';

  void _typed(String id, String t) {
    _typedIds.add(id);
    final n = t.trim().isEmpty ? null : double.tryParse(t.trim());
    setState(
      () => _values[id] = n != null && n.isFinite && n >= 0
          ? jsRound(n * 100) / 100
          : null,
    );
  }

  double get _sum {
    var s = 0.0;
    for (final id in _res!.parts) {
      s += (_values[id] ?? 0) * 100;
    }
    return jsRound(s) / 100;
  }

  /// eaPaint: the tags beside one box.
  List<(String, _Tag)> _tags(String id) {
    final y = _year;
    final before = y != 0
        ? taxFiguresOf(_st, y)
        : (pcb: 0.0, epf: 0.0, income: 0.0);
    final out = <(String, _Tag)>[];
    final v = _values[id];
    if (_ai.contains(id) && v == _res?.fields[id]?.value) {
      out.add(('AI+', _Tag.plain));
    }
    if (id == 'bTotal') {
      final parts = _res!.parts;
      if (v == null) {
        out.add((tr('Not printed'), _Tag.missing));
      } else if (parts.isNotEmpty && (v - _sum).abs() >= 0.005) {
        out.add((tr('Check'), _Tag.check));
        out.add((tr('items add up to {a}', {'a': _rm(_sum)}), _Tag.plain));
      }
    }
    if (id == 'e2') {
      final socso =
          jsRound(((_values['e2'] ?? 0) + (_values['eis'] ?? 0)) * 100) / 100;
      final old = y != 0 ? taxEaSocsoClaim(_st, y) : null;
      if (v == null) out.add((tr('Not found'), _Tag.missing));
      if (socso > 0 && y != 0 && widget.rules.reliefFor(y, 'socso') != null) {
        final oldAmt = (old?['amount'] as num?)?.toDouble();
        if (oldAmt != null && (oldAmt - socso).abs() >= 0.005) {
          out.add((tr('Replaces {a}', {'a': _rm(oldAmt)}), _Tag.plain));
        } else if (old == null) {
          out.add((tr('Adds a SOCSO / EIS claim'), _Tag.plain));
        }
      }
      return out;
    }
    final key = kEaToFigure[id];
    if (key == null) return out;
    if (id != 'bTotal' && v == null) out.add((tr('Not found'), _Tag.missing));
    final b = switch (key) {
      'income' => before.income,
      'pcb' => before.pcb,
      _ => before.epf,
    };
    if (v != null && b > 0 && (b - v).abs() >= 0.005) {
      out.add((tr('Replaces {a}', {'a': _rm(b)}), _Tag.plain));
    }
    return out;
  }

  String _yearNote() {
    final y = _year;
    if (y == 0) {
      return tr('The form says {year}. Pick the year it is for.', {
        'year': _printedYear != 0 ? _printedYear : '—',
      });
    }
    if (y != _onScreen) {
      return tr('Saves to {ya}, not {now} on screen.', {
        'ya': widget.rules.yearLabel(y),
        'now': widget.rules.yearLabel(_onScreen),
      });
    }
    if (_printedYear != 0 && y != _printedYear) {
      return tr('The form says {year}.', {'year': _printedYear});
    }
    return '';
  }

  void _save() {
    if (_year == 0 || _res == null) return;
    final toast = eaSave(_st, widget.rules, widget.now, _year, _values);
    widget.save();
    HapticFeedback.lightImpact();
    Navigator.of(context).pop(toast);
  }

  @override
  Widget build(BuildContext context) {
    final c = DuitfulColors.of(context);
    return SheetFrame(
      key: const Key('ea-sheet'),
      title: tr('EA form'),
      closeKey: const Key('ea-close'),
      children: [
        Text(
          _retryShown
              ? tr(
                  'Read on your phone. Read again sends a smaller copy of page 1 to Kira AI+.',
                )
              : tr('Read on your phone. Nothing is uploaded.'),
          key: const Key('ea-privacy'),
          style: DuitfulType.label(c),
        ),
        const SizedBox(height: 14),
        if (_stage == _Stage.pick) ...[
          DuitfulButton(
            key: const Key('ea-choose'),
            label: tr('Choose PDF or photo'),
            busy: _busy,
            onPressed: _busy ? null : _choose,
          ),
          const SizedBox(height: 8),
          DuitfulButton(
            key: const Key('ea-scan'),
            label: tr('Scan pages'),
            look: ButtonLook.ghost,
            onPressed: _busy ? null : _scan,
          ),
        ],
        if (_stage == _Stage.password) ...[
          FieldLabel(tr('This PDF has a password')),
          TextField(
            key: const Key('ea-pw'),
            controller: _pw,
            obscureText: true,
            autofocus: true,
            autocorrect: false,
            enableSuggestions: false,
            decoration: fieldBox(c),
            onSubmitted: (_) => _openWithPassword(),
          ),
          const SizedBox(height: 10),
          DuitfulButton(
            key: const Key('ea-pw-open'),
            label: tr('Open'),
            busy: _busy,
            onPressed: _busy ? null : _openWithPassword,
          ),
        ],
        if (_status.isNotEmpty) ...[
          const SizedBox(height: 10),
          Semantics(
            liveRegion: true,
            child: Text(
              _status,
              key: const Key('ea-status'),
              style: DuitfulType.label(c, color: c.ink2),
            ),
          ),
        ],
        if (_retryShown) ...[
          const SizedBox(height: 10),
          DuitfulButton(
            key: const Key('ea-ai-retry'),
            label: 'AI+ · ${tr('Read again with Kira AI+')}',
            look: ButtonLook.ghost,
            onPressed: _retry,
          ),
        ],
        if (_stage == _Stage.review) ..._review(c),
      ],
    );
  }

  List<Widget> _review(DuitfulColors c) {
    final res = _res!;
    final income = [
      for (final id in kEaIncomeParts)
        if ((res.fields[id]?.value ?? 0) > 0) id,
    ];
    final deduct = ['d1', 'e1', 'e2', if (res.fields.containsKey('eis')) 'eis'];
    final unused = [
      for (final id in kEaUnused)
        if ((res.fields[id]?.value ?? 0) > 0) id,
    ];
    final note = _yearNote();
    Widget group(String t) => Padding(
      padding: const EdgeInsets.only(top: 16, bottom: 6),
      child: Text(t, style: DuitfulType.title(c).copyWith(fontSize: 16)),
    );
    return [
      FieldLabel(tr('Year of income')),
      ChoiceField(
        key: const Key('ea-year'),
        value: _year == 0 ? '' : '$_year',
        options: [
          if (!_years.contains(_year) || _year == 0)
            Choice('', tr('Pick a year')),
          for (final y in _years) Choice('$y', widget.rules.yearLabel(y)),
        ],
        onChanged: (v) => setState(() => _year = int.tryParse(v) ?? 0),
      ),
      if (note.isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Text(
            note,
            key: const Key('ea-year-note'),
            style: DuitfulType.label(c, color: c.ink2),
          ),
        ),
      group(tr('Income')),
      for (final id in income) _row(c, id),
      _row(c, 'bTotal', total: true),
      if (_values['bTotal'] == null && _sum > 0)
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton(
            key: const Key('ea-use-sum'),
            onPressed: () => setState(() {
              _values['bTotal'] = _sum;
              _box('bTotal').text = _plain(_sum);
            }),
            child: Text(tr('Use the items: {a}', {'a': _rm(_sum)})),
          ),
        ),
      group(tr('Deductions')),
      for (final id in deduct) _row(c, id),
      if (unused.isNotEmpty) ...[
        group(tr('Not used yet')),
        for (final id in unused)
          Padding(
            key: Key('ea-unused-$id'),
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    eaLabel(id),
                    style: DuitfulType.body(c, size: 14),
                  ),
                ),
                Text(
                  _rm(res.fields[id]!.value),
                  style: DuitfulType.figure(c, size: 14),
                ),
              ],
            ),
          ),
      ],
      const SizedBox(height: 12),
      Text(
        tr('Check each figure against your form.'),
        style: DuitfulType.label(c),
      ),
      const SizedBox(height: 16),
      DuitfulButton(
        key: const Key('ea-save'),
        label: tr('Save'),
        onPressed: _year == 0 ? null : _save,
      ),
    ];
  }

  Widget _row(DuitfulColors c, String id, {bool total = false}) {
    final tags = _tags(id);
    return Padding(
      key: Key('ea-row-$id'),
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  total ? tr('Total income') : eaLabel(id),
                  style: DuitfulType.body(
                    c,
                    size: 14,
                  ).copyWith(fontWeight: total ? FontWeight.w600 : null),
                ),
              ),
              const SizedBox(width: 8),
              SizedBox(
                width: 128,
                child: TextField(
                  key: Key('ea-in-$id'),
                  controller: _box(id),
                  textAlign: TextAlign.end,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  inputFormatters: [
                    FilteringTextInputFormatter.allow(RegExp(r'[0-9.]')),
                  ],
                  style: DuitfulType.figure(c, size: 15),
                  decoration: fieldBox(c, hint: '—'),
                  onChanged: (t) => _typed(id, t),
                ),
              ),
            ],
          ),
          if (tags.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Wrap(
                key: Key('ea-tags-$id'),
                spacing: 6,
                runSpacing: 4,
                children: [for (final (t, k) in tags) _chip(c, t, k)],
              ),
            ),
        ],
      ),
    );
  }

  Widget _chip(DuitfulColors c, String text, _Tag kind) {
    final color = switch (kind) {
      _Tag.check => c.warn,
      _Tag.missing => c.ink2,
      _Tag.plain => c.ink2,
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: kind == _Tag.check
            ? DuitfulColors.tint(c.warn, 0.12)
            : c.cardSoft,
        borderRadius: DuitfulRadii.pillAll,
      ),
      child: Text(text, style: DuitfulType.label(c, size: 12, color: color)),
    );
  }
}

enum _Tag { check, missing, plain }
