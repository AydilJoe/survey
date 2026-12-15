// Import a statement (openStatementImport / renderStatementReview in
// app/statement.js): pick a PDF or photos (or scan the pages), a password if
// the PDF has one, then one review list. Card payments and moves between
// your accounts aren't counted, rows already in Duitful start unticked, debt
// and bill payments link to what they pay. A scan imports only once its
// figures add up. Nothing is uploaded; the password and the pictures are
// forgotten after reading.
import 'statement_device_ai.dart' show stmtDeviceSuggest;

import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../add/sheet_parts.dart';
import '../data/js.dart' show jsNumber;
import '../data/money_out.dart' show Choice;
import '../data/state.dart';
import '../data/tier.dart' show isPro;
import '../data/wallets.dart' show activeWallets, walletById;
import '../dates.dart';
import '../i18n.dart';
import '../money.dart';
import '../pro/ai_cloud.dart' show aiCloudAllowed;
import '../pro/ai_plus.dart' show AiPlusApi;
import '../pro/ai_plus_sheet.dart' show aiHub;
import '../pro/cat_pick.dart';
import '../scan/receipt_ai.dart' show receiptRetryAllowed;
import '../pro/paywall_sheet.dart' show openPaywall;
import '../pro/pro.dart' show PaywallFeature;
import '../scan/phone_kit.dart';
import '../theme/theme.dart';
import '../theme/tokens.dart';
import '../voice/voice_learn.dart' show scanAllCategories;
import '../widgets/buttons.dart';
import 'statement_ai.dart';
import 'statement_match.dart';
import 'statement_parse.dart';
import 'statement_read.dart';

/// A picked file: its path and whether it is a PDF (else a photo).
typedef StmtPicked = ({String path, bool pdf});
typedef StmtFilePicker = Future<List<StmtPicked>> Function();

/// The picker the sheet uses; tests put a fake here.
StmtFilePicker stmtFilePicker = _pickFiles;

/// The readers, so tests can hand the sheet lines without pdfium.
Future<StmtRead> Function(Uint8List data, {String? password}) stmtReadPdf =
    readStatementPdf;
Future<StmtRead> Function(
  Uint8List data, {
  String? password,
  void Function(int, int)? say,
})
stmtReadScanPdf = readStatementScanPdf;
Future<StmtRead> Function(List<String> paths, {void Function(int, int)? say})
stmtReadPhotos = readStatementPhotos;

/// Reads a picked file; tests skip the disk.
Future<Uint8List> Function(String path) stmtReadBytes = (p) =>
    File(p).readAsBytes();

Future<List<StmtPicked>> _pickFiles() async {
  final files = await openFiles(
    acceptedTypeGroups: const [
      XTypeGroup(
        label: 'statements',
        extensions: ['pdf', 'jpg', 'jpeg', 'png', 'heic', 'webp'],
        mimeTypes: ['application/pdf', 'image/*'],
        uniformTypeIdentifiers: ['com.adobe.pdf', 'public.image'],
      ),
    ],
  );
  return [
    for (final f in files)
      (
        path: f.path,
        pdf:
            f.path.toLowerCase().endsWith('.pdf') ||
            f.mimeType == 'application/pdf',
      ),
  ];
}

/// Opens the import. [walletId] (from a wallet's page) skips the wallet
/// question. Resolves with the toast to show, or null.
Future<String?> openStatementImport(
  BuildContext context, {
  required DuitfulState state,
  required DateTime Function() now,
  required void Function() save,
  String walletId = '',
  PhoneKit? kit,
  List<StmtPicked> initial = const [],
  AiPlusApi? api,
}) => showDuitfulSheet<String>(
  context,
  (_) => StatementSheet(
    state: state,
    now: now,
    save: save,
    walletId: walletId,
    kit: kit ?? phoneKit,
    initial: initial,
    api: api,
  ),
);

class StatementSheet extends StatefulWidget {
  const StatementSheet({
    super.key,
    required this.state,
    required this.now,
    required this.save,
    required this.walletId,
    required this.kit,
    this.initial = const [],
    this.api,
  });

  /// Kira AI+ (category suggestions); null uses the app's.
  final AiPlusApi? api;

  final DuitfulState state;
  final DateTime Function() now;
  final void Function() save;
  final String walletId;
  final PhoneKit kit;

  /// Files shared to Duitful: read at once, as if just picked.
  final List<StmtPicked> initial;

  @override
  State<StatementSheet> createState() => _StatementSheetState();
}

enum _Stage { pick, password, review }

class _StatementSheetState extends State<StatementSheet> {
  var _stage = _Stage.pick;
  String _status = '';
  bool _busy = false;
  Uint8List? _file;
  final _pw = TextEditingController();
  StmtParsed? _parsed;
  StmtRecon? _recon;
  StmtRead? _read;
  List<StmtItem> _items = [];
  List<StmtSub> _subs = [];
  String _wallet = '';
  bool _walletAuto = false;
  late final bool _fixed;

  // Several PDFs: read one after another, oldest first.
  final List<Uint8List> _queue = [];
  int _queueTotal = 0;
  int _queueAt = 0;

  Json get _st => widget.state.raw;

  @override
  void initState() {
    super.initState();
    _fixed =
        widget.walletId.isNotEmpty && walletById(_st, widget.walletId) != null;
    if (_fixed) _wallet = widget.walletId;
    if (widget.initial.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _open(widget.initial);
      });
    }
  }

  @override
  void dispose() {
    _pw.dispose();
    super.dispose();
  }

  void _say(String s) => setState(() => _status = s);
  void _pageSay(int n, int of) =>
      _say(tr('Reading page {n} of {m} on your phone…', {'n': n, 'm': of}));

  static const _noText =
      "Couldn't read any text on these pages. Try a sharper photo, or download the statement as a PDF from your bank's app.";

  Future<void> _choose() async {
    final files = await stmtFilePicker();
    if (!mounted || files.isEmpty) return;
    return _open(files);
  }

  Future<void> _open(List<StmtPicked> files) async {
    final pdfs = [
      for (final f in files)
        if (f.pdf) f.path,
    ];
    final photos = [
      for (final f in files)
        if (!f.pdf) f.path,
    ];
    if (pdfs.length > 1) return _startQueue(pdfs);
    if (pdfs.isNotEmpty) return _fromFile(await stmtReadBytes(pdfs.first));
    if (photos.isNotEmpty) return _fromPhotos(photos);
  }

  Future<void> _scan() async {
    final out = await widget.kit.scanDocument(pages: kStmtScanMaxPages);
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
        _say(tr("Couldn't read this PDF."));
        return;
      }
    } catch (_) {
      if (!mounted) return;
      setState(() => _busy = false);
      _say(tr("Couldn't read this PDF."));
      return;
    }
    if (!mounted) return;
    _show(read);
  }

  Future<void> _fromPhotos(List<String> paths) async {
    _file = null;
    setState(() => _busy = true);
    try {
      final read = await stmtReadPhotos(paths, say: _pageSay);
      if (!mounted) return;
      if (read.lines.isEmpty) {
        setState(() => _busy = false);
        _say(tr(_noText));
        return;
      }
      _show(read);
    } catch (_) {
      if (!mounted) return;
      setState(() => _busy = false);
      _say(tr("Couldn't read these photos."));
    }
  }

  Future<void> _startQueue(List<String> paths) async {
    setState(() {
      _busy = true;
      _status = tr('Reading on your phone…');
    });
    // Oldest first, by the rows each holds; one that needs a password or a
    // scan goes last and is read when its turn comes.
    final dated = <(String, Uint8List)>[];
    for (final p in paths) {
      final data = await stmtReadBytes(p);
      var first = '9999';
      try {
        final read = await stmtReadPdf(data);
        final dates = [
          for (final r in parseStatement(read.lines).rows)
            if (r.date.isNotEmpty) r.date,
        ]..sort();
        if (dates.isNotEmpty) first = dates.first;
      } catch (_) {}
      dated.add((first, data));
    }
    if (!mounted) return;
    dated.sort((a, b) => a.$1.compareTo(b.$1));
    _queue
      ..clear()
      ..addAll(dated.map((d) => d.$2));
    _queueTotal = _queue.length;
    _queueAt = 0;
    await _next();
  }

  Future<void> _next() async {
    if (_queue.isEmpty) return;
    _queueAt++;
    setState(() {
      _stage = _Stage.pick;
      _parsed = null;
      _items = [];
    });
    await _fromFile(_queue.removeAt(0));
  }

  void _show(StmtRead read) {
    final parsed = parseStatement(read.lines, scanned: read.scanned);
    final recon = reconcileStatement(parsed);
    _read = read;
    _parsed = parsed;
    _recon = recon;
    _items = statementItems(parsed, recon, _st);
    _resolveWallet(parsed);
    _busy = false;
    if (parsed.rows.isEmpty) {
      _stage = _Stage.pick;
      _say(tr('No transactions found in this statement.'));
      return;
    }
    _status = '';
    _stage = _Stage.review;
    _refreshSubs();
    setState(() {});
    _runAi();
  }

  /// AI+ names first (when on), then Kira's category suggestions.
  Future<void> _runAi() async {
    final api = _api;
    final items = _items;
    if (api != null &&
        aiCloudAllowed(_st, widget.now().millisecondsSinceEpoch)) {
      try {
        await stmtCloudPayees(
          context,
          state: widget.state,
          api: api,
          items: items,
          now: widget.now(),
          save: widget.save,
          alive: () => mounted && identical(items, _items),
          onAnswer: (_) => setState(() {}),
        );
      } catch (_) {
        // The review stays as the phone read it.
      }
    }
    if (mounted && identical(items, _items)) {
      await stmtDeviceSuggest(
        _st,
        items,
        alive: () => mounted && identical(items, _items),
        onAnswer: (_) => setState(() {}),
      );
    }
    if (mounted && identical(items, _items)) _catPick();
  }

  /* ---------- Read again with Kira AI+ (statement-read) ---------- */
  bool _cloudBusy = false;

  /// While the phone's read doesn't check out, or its layout is unknown.
  bool get _cloudShown {
    final p = _parsed, r = _recon, read = _read;
    if (p == null || r == null || read == null || p.aiPlus) return false;
    final unsure = r.status != 'ok' || p.layout == 'generic';
    return unsure &&
        _api != null &&
        receiptRetryAllowed(_st, widget.now()) &&
        stmtReadText(read).trim().isNotEmpty;
  }

  Future<void> _cloudRead() async {
    final api = _api, read = _read, prev = _parsed;
    if (_cloudBusy || api == null || read == null || prev == null) return;
    setState(() {
      _cloudBusy = true;
      _status = tr('Reading with Duitful AI+ (cloud)…');
    });
    final parsed = await stmtCloudRead(
      context,
      state: widget.state,
      api: api,
      read: read,
      prev: prev,
      now: widget.now(),
      save: widget.save,
    );
    if (!mounted) return;
    _cloudBusy = false;
    if (!identical(read, _read)) return;
    final recon = parsed == null ? null : reconcileStatement(parsed);
    // Never worse than today: a read that doesn't check out replaces
    // nothing that had rows.
    if (parsed == null ||
        recon == null ||
        !(recon.status == 'ok' || prev.rows.isEmpty)) {
      _say(tr("Duitful AI+ couldn't read this one. Your review is unchanged."));
      return;
    }
    final before = _items;
    _parsed = parsed;
    _recon = recon;
    if (!_fixed && _wallet.isEmpty) _resolveWallet(parsed);
    _items = statementItems(parsed, recon, _st);
    for (final it in _items) {
      it.aiPlus = true;
    }
    stmtCarryEdits(before, _items);
    _status = '';
    _stage = _Stage.review;
    _refreshSubs();
    setState(() {});
    _runAi();
  }

  List<Widget> _cloudBox(DuitfulColors c) => [
    const SizedBox(height: 10),
    DuitfulButton(
      key: const Key('stmt-cloud-read'),
      label: 'AI+ · ${tr('Read again with Kira AI+')}',
      look: ButtonLook.ghost,
      onPressed: _cloudBusy ? null : _cloudRead,
    ),
    Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Text(
        tr(
          "Sends this statement's text to Duitful AI+, with account numbers, phone numbers and emails removed first. The figures must still add up before anything imports.",
        ),
        style: DuitfulType.label(c, size: 12),
      ),
    ),
  ];

  /* ---------- Kira suggests a category (cat-pick) ---------- */
  bool _catBusy = false;
  AiPlusApi? get _api => widget.api ?? aiHub?.api;

  List<StmtItem> get _catRows => [
    for (final it in _items)
      if (it.kind == 'spend' &&
          it.category.isEmpty &&
          !it.userCat &&
          it.payee.isNotEmpty)
        it,
  ];

  /// The quiet ask: on, not automatic yet, and a row not asked before.
  bool get _catAskShown =>
      catPickOn(_st, widget.now()) &&
      !catPickAuto(_st, widget.now()) &&
      _catRows.any((it) => !catPickAsked(_st, it.payee));

  Future<void> _catPick({bool tap = false}) async {
    final api = _api;
    final now = widget.now();
    if (_catBusy || api == null) return;
    if (!tap && !catPickAuto(_st, now)) return;
    final items = _items;
    final rows = _catRows;
    if (rows.isEmpty) return;
    setState(() => _catBusy = true);
    var n = 0;
    try {
      n = await catPickAsk(
        context,
        state: widget.state,
        api: api,
        texts: [for (final it in rows) it.payee],
        now: now,
        save: widget.save,
        tap: tap,
      );
    } finally {
      if (mounted) setState(() => _catBusy = false);
    }
    if (!mounted || !identical(items, _items)) return;
    if (tap && n == 0) _say(tr('Kira AI+ had no suggestions this time.'));
  }

  void _catUse(StmtItem it, String category) {
    if (it.category.isNotEmpty || it.userCat) return;
    setState(() {
      it.category = category;
      it.userCat = true;
    });
    catPickLearn(_st, it.payee, category, widget.now());
    widget.save();
  }

  void _resolveWallet(StmtParsed parsed) {
    if (_fixed) return;
    final key = stmtKeyOf(parsed);
    final last = _st['statementLast'];
    Json? rec;
    if (last is List) {
      for (final x in last) {
        if (x is Map && x['key'] == key) rec = x.cast<String, dynamic>();
      }
    }
    final remembered = rec != null ? walletById(_st, rec['wallet']) : null;
    if (remembered != null && remembered['archived'] != true) {
      _wallet = '${remembered['id']}';
      _walletAuto = false;
      return;
    }
    final auto = stmtAutoMatchWallet(parsed, activeWallets(_st));
    _wallet = auto?.id ?? '';
    _walletAuto = auto != null;
  }

  void _refreshSubs() {
    final off = coerceStmtSubsOff(_st['stmtSubsOff']);
    _subs = _parsed == null
        ? []
        : stmtSubscriptions(
            _items,
            widget.state.dailyExpenses,
            widget.state.expenses,
            off,
          );
  }

  void _subAdd(StmtSub sub) {
    stmtSubAddBill(_st, sub, uid());
    final before = _items;
    _items = statementItems(_parsed!, _recon, _st);
    for (final it in _items) {
      it.aiPlus = _parsed!.aiPlus;
    }
    stmtCarryEdits(before, _items);
    widget.save();
    _refreshSubs();
    setState(() {});
    _snack(tr('Added {name} as a Monthly bill', {'name': sub.name}));
  }

  void _subOff(StmtSub sub) {
    stmtSubTurnOff(_st, sub);
    widget.save();
    setState(_refreshSubs);
  }

  void _snack(String text) => ScaffoldMessenger.maybeOf(context)
    ?..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text)));

  bool get _scanBlocked =>
      _parsed != null && _parsed!.scanned && _recon?.status != 'ok';

  void _recheck() {
    _recon = reconcileStatement(_parsed!);
    for (final it in _items) {
      it.flagged = _recon!.badRows.contains(it.row);
    }
  }

  Future<void> _import() async {
    final parsed = _parsed;
    if (parsed == null || _scanBlocked) return;
    final now = widget.now();
    final pro = isPro(_st, now.millisecondsSinceEpoch);
    if (!canImportStatement(_st, now, pro: pro)) {
      await openPaywall(context, PaywallFeature.statements);
      return;
    }
    final res = importStatementItems(
      _st,
      _items,
      parsed.bank,
      _wallet,
      newId: uid,
      nowMs: now.millisecondsSinceEpoch,
    );
    final total = res.spends + res.incomes + res.debts + res.bills;
    if (total == 0) return;
    trackStatementImport(_st, now, pro: pro);
    rememberStatement(_st, parsed, _wallet);
    widget.save();
    HapticFeedback.lightImpact();
    String toast;
    if (res.debts > 0 || res.bills > 0) {
      final parts = [
        if (res.spends > 0) trn(res.spends, '{n} spend', '{n} spends'),
        if (res.debts > 0) trn(res.debts, '{n} debt paid', '{n} debts paid'),
        if (res.bills > 0) trn(res.bills, '{n} bill paid', '{n} bills paid'),
        if (res.incomes > 0) trn(res.incomes, '{n} income', '{n} incomes'),
      ];
      toast = tr('Reconciled from statement: {summary}', {
        'summary': parts.join(', '),
      });
    } else {
      toast = trn(
        total,
        '{n} row imported from the statement',
        '{n} rows imported from the statement',
      );
    }
    if (_queue.isNotEmpty) {
      _snack(toast);
      await _next();
      return;
    }
    if (mounted) Navigator.of(context).pop(toast);
  }

  @override
  Widget build(BuildContext context) {
    final c = DuitfulColors.of(context);
    return SheetFrame(
      key: const Key('stmt-sheet'),
      title: tr('Import a statement'),
      closeKey: const Key('stmt-close'),
      children: [
        Text(
          tr('Read on your phone. Nothing is uploaded.'),
          style: DuitfulType.label(c),
        ),
        if (_queueTotal > 1) ...[
          const SizedBox(height: 4),
          Text(
            tr('Statement {n} of {m}', {'n': _queueAt, 'm': _queueTotal}),
            key: const Key('stmt-queue'),
            style: DuitfulType.label(c, weight: FontWeight.w600, color: c.ink2),
          ),
        ],
        const SizedBox(height: 14),
        if (_stage == _Stage.pick) ..._pick(c),
        if (_stage == _Stage.password) ..._password(c),
        if (_status.isNotEmpty) ...[
          const SizedBox(height: 10),
          Semantics(
            liveRegion: true,
            child: Text(
              _status,
              key: const Key('stmt-status'),
              style: DuitfulType.label(c, color: c.ink2),
            ),
          ),
        ],
        if (_cloudShown) ..._cloudBox(c),
        if (_stage == _Stage.review) ..._review(c),
      ],
    );
  }

  List<Widget> _pick(DuitfulColors c) => [
    DuitfulButton(
      key: const Key('stmt-choose'),
      label: tr('Choose PDF or photos'),
      busy: _busy,
      onPressed: _busy ? null : _choose,
    ),
    const SizedBox(height: 8),
    DuitfulButton(
      key: const Key('stmt-scan'),
      label: tr('Scan pages'),
      look: ButtonLook.ghost,
      onPressed: _busy ? null : _scan,
    ),
  ];

  List<Widget> _password(DuitfulColors c) => [
    FieldLabel(tr('This PDF has a password')),
    TextField(
      key: const Key('stmt-pw'),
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
      key: const Key('stmt-pw-open'),
      label: tr('Open'),
      busy: _busy,
      onPressed: _busy ? null : _openWithPassword,
    ),
  ];

  void _openWithPassword() {
    final value = _pw.text;
    _pw.clear(); // never kept
    if (_file != null && value.isNotEmpty) _fromFile(_file!, password: value);
  }

  String _fmtDate(String iso) {
    final d = DateTime.tryParse(iso);
    if (d == null) return '—';
    return d.year != widget.now().year ? dayMonthYear(d) : dayMonth(d);
  }

  String _summary() {
    final p = _parsed!;
    final dates = [
      for (final x in p.rows)
        if (x.date.isNotEmpty) x.date,
    ]..sort();
    final span = dates.isEmpty
        ? ''
        : '${_fmtDate(dates.first)} – ${_fmtDate(dates.last)}';
    final what = p.bank.isNotEmpty
        ? tr(p.kind == 'card' ? '{bank} card' : '{bank} account', {
            'bank': p.bank,
          })
        : tr('Statement');
    return [
      what,
      span,
      if (p.scanned) tr('Read from a scan'),
    ].where((s) => s.isNotEmpty).join(' · ');
  }

  String _checkText() {
    final r = _recon!;
    final page = r.problems.isNotEmpty ? r.problems.first.page : null;
    return switch (r.status) {
      'ok' => tr('Checks out ✓'),
      'none' => tr(
        _parsed!.scanned
            ? "No balances printed to check, so a scan can't be imported"
            : 'No balances printed to check',
      ),
      _ =>
        page != null
            ? tr("Doesn't add up on page {n} — check the rows", {'n': page})
            : tr("Doesn't add up — check the rows"),
    };
  }

  List<Widget> _review(DuitfulColors c) {
    final on = _items.where((x) => x.on && x.kind != 'move').length;
    final allOn = _items.every((x) => x.on || x.kind == 'move');
    final ok = _recon!.status == 'ok';
    final wallets = activeWallets(_st);
    final fixedWallet = _fixed ? walletById(_st, _wallet) : null;
    final pro = isPro(_st, widget.now().millisecondsSinceEpoch);
    final free = statementFreeCount(_st, widget.now(), pro: pro);
    return [
      Text(
        _summary(),
        key: const Key('stmt-summary'),
        style: DuitfulType.body(c, size: 15),
      ),
      const SizedBox(height: 6),
      Align(
        alignment: Alignment.centerLeft,
        child: Container(
          key: const Key('stmt-check'),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          decoration: BoxDecoration(
            color: DuitfulColors.tint(ok ? c.gain : c.warn, 0.12),
            borderRadius: DuitfulRadii.pillAll,
          ),
          child: Text(
            _checkText(),
            style: DuitfulType.label(
              c,
              weight: FontWeight.w600,
              color: ok ? c.gain : c.warn,
            ),
          ),
        ),
      ),
      const SizedBox(height: 12),
      if (fixedWallet != null)
        Text(
          tr('Into {name}', {'name': '${fixedWallet['name']}'}),
          key: const Key('stmt-wallet-fixed'),
          style: DuitfulType.label(c, color: c.ink2),
        )
      else if (wallets.isNotEmpty) ...[
        FieldLabel(tr('Into which wallet?')),
        ChoiceField(
          key: const Key('stmt-wallet'),
          value: _wallet,
          options: [
            Choice('', tr('No wallet')),
            for (final w in wallets) Choice('${w['id']}', '${w['name']}'),
          ],
          onChanged: (v) => setState(() {
            _wallet = v;
            _walletAuto = false;
          }),
        ),
        if (_walletAuto && _wallet.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              tr('Matched to {bank} — change if needed', {
                'bank': _parsed!.bank.isNotEmpty
                    ? _parsed!.bank
                    : '${walletById(_st, _wallet)?['name']}',
              }),
              key: const Key('stmt-wallet-hint'),
              style: DuitfulType.label(c),
            ),
          ),
      ],
      if (_catAskShown)
        Padding(
          padding: const EdgeInsets.only(top: 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              DuitfulButton(
                key: const Key('stmt-catpick-ask'),
                label: 'AI+ · ${tr('Ask Kira AI+ for categories')}',
                look: ButtonLook.ghost,
                onPressed: _catBusy ? null : () => _catPick(tap: true),
              ),
              Text(
                tr(
                  'Sends only the payee names of rows with no category, with your category and wallet names. Never amounts or balances.',
                ),
                style: DuitfulType.label(c, size: 12.5),
              ),
            ],
          ),
        ),
      for (final sub in _subs)
        _SubCard(
          sub: sub,
          onAdd: () => _subAdd(sub),
          onOff: () => _subOff(sub),
        ),
      const SizedBox(height: 10),
      Row(
        children: [
          TextButton(
            key: const Key('stmt-all'),
            onPressed: () => setState(() {
              for (final it in _items) {
                if (it.kind != 'move' && it.date.isNotEmpty) {
                  it.on = !allOn;
                  it.userOn = true;
                }
              }
            }),
            child: Text(allOn ? tr('Untick all') : tr('Select all')),
          ),
          const Spacer(),
          Flexible(
            child: Text(
              _scanBlocked
                  ? tr("Fix the figures that don't match the scan to import")
                  : tr('{n} to import', {'n': on}),
              key: const Key('stmt-count'),
              textAlign: TextAlign.end,
              style: DuitfulType.label(c),
            ),
          ),
        ],
      ),
      for (var i = 0; i < _items.length; i++)
        _Row(
          key: ValueKey(_items[i].id),
          it: _items[i],
          st: _st,
          scanned: _parsed!.scanned,
          date: _fmtDate(_items[i].date),
          onChanged: () => setState(() {}),
          onFigures: () => setState(_recheck),
          suggest:
              _items[i].kind == 'spend' &&
                  _items[i].category.isEmpty &&
                  !_items[i].userCat &&
                  catPickOn(_st, widget.now())
              ? catPickFor(_st, _items[i].payee)?.category
              : null,
          onUse: (cat) => _catUse(_items[i], cat),
        ),
      if (free != null) ...[
        const SizedBox(height: 8),
        Text(free, key: const Key('stmt-free'), style: DuitfulType.label(c)),
      ],
      const SizedBox(height: 14),
      Row(
        children: [
          if (_queue.isNotEmpty) ...[
            Expanded(
              child: DuitfulButton(
                key: const Key('stmt-skip'),
                label: tr('Skip this one'),
                look: ButtonLook.ghost,
                onPressed: _next,
              ),
            ),
            const SizedBox(width: 8),
          ],
          Expanded(
            child: DuitfulButton(
              key: const Key('stmt-import'),
              label: on > 0 ? tr('Import {n}', {'n': on}) : tr('Import'),
              onPressed: on == 0 || _scanBlocked ? null : _import,
            ),
          ),
        ],
      ),
    ];
  }
}

class _SubCard extends StatelessWidget {
  const _SubCard({required this.sub, required this.onAdd, required this.onOff});
  final StmtSub sub;
  final VoidCallback onAdd, onOff;

  @override
  Widget build(BuildContext context) {
    final c = DuitfulColors.of(context);
    return Container(
      key: Key('stmt-sub-${sub.key}'),
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: c.cardSoft,
        borderRadius: DuitfulRadii.mdAll,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(tr('Looks like a subscription'), style: DuitfulType.label(c)),
          Text.rich(
            TextSpan(
              children: [
                TextSpan(
                  text: sub.name,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                TextSpan(
                  text:
                      ' ${tr('{a} monthly', {'a': formatRm((sub.amount * 100).round())})}',
                ),
              ],
            ),
            style: DuitfulType.body(c, size: 15),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: DuitfulButton(
                  key: Key('stmt-sub-add-${sub.key}'),
                  label: tr('Add as Monthly bill'),
                  look: ButtonLook.ghost,
                  onPressed: onAdd,
                ),
              ),
              TextButton(
                key: Key('stmt-sub-off-${sub.key}'),
                onPressed: onOff,
                child: Text(tr('Not a bill')),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// One review row: tick, payee (editable), amount; the date, what it is,
/// its category; a link line when it pays a debt or a bill.
class _Row extends StatelessWidget {
  const _Row({
    super.key,
    required this.it,
    required this.st,
    required this.scanned,
    required this.date,
    required this.onChanged,
    required this.onFigures,
    this.suggest,
    required this.onUse,
  });

  /// Kira AI+'s suggested category for this row, if any.
  final String? suggest;
  final ValueChanged<String> onUse;

  final StmtItem it;
  final Json st;
  final bool scanned;
  final String date;
  final VoidCallback onChanged;
  final VoidCallback onFigures;

  List<Json> _list(String k) => [
    for (final x in (st[k] is List ? st[k] as List : const []))
      if (x is Map) x.cast<String, dynamic>(),
  ];

  @override
  Widget build(BuildContext context) {
    final c = DuitfulColors.of(context);
    final debts = _list('debts');
    final bills = _list('expenses');
    final sign = it.kind == 'income'
        ? '+'
        : (it.kind == 'spend' || it.kind == 'debt' || it.kind == 'bill')
        ? '−'
        : '';
    final amtColor = it.kind == 'income'
        ? c.gain
        : it.kind == 'move'
        ? c.muted
        : c.text;
    final cats = scanAllCategories(st);
    final tag = it.note.isNotEmpty
        ? it.note
        : it.flagged
        ? tr('Check this row')
        : '';
    Widget? link;
    if (it.kind == 'debt' && debts.isNotEmpty) {
      final d = debts.where((x) => x['id'] == it.debtId).firstOrNull;
      link = _LinkLine(
        text: d != null
            ? tr('Reconciles debt: {name}', {'name': '${d['name']}'})
            : tr('Pay debt'),
        mark: '↓',
        target: ChoiceField(
          key: Key('stmt-target-${it.id}'),
          value: it.debtId,
          options: [
            for (final x in debts) Choice('${x['id']}', '${x['name']}'),
          ],
          onChanged: (v) {
            it.debtId = v;
            it.userTarget = true;
            onChanged();
          },
        ),
        overrideKey: Key('stmt-override-${it.id}'),
        onOverride: _logAsSpend,
      );
    } else if (it.kind == 'bill' && bills.isNotEmpty) {
      final ym = it.date.length >= 7 ? it.date.substring(0, 7) : '';
      final inMonth = stmtBillsForMonth(bills, ym).bills;
      final opts = inMonth.isNotEmpty ? inMonth : bills;
      final b =
          opts.where((x) => x['id'] == it.billId).firstOrNull ??
          bills.where((x) => x['id'] == it.billId).firstOrNull;
      final planned = b != null
          ? jsNumber(b['plannedAmount'] ?? b['amount'])
          : (it.billPlanned ?? double.nan);
      final diff = planned.isFinite && (planned - it.amount).abs() >= 0.01
          ? ' · ${tr('this month only (template stays {a})', {'a': formatRm((planned * 100).round())})}'
          : '';
      link = _LinkLine(
        text: b != null
            ? '${tr('Marks bill paid: {name}', {'name': '${b['name']}'})}$diff'
            : tr('Mark bill paid'),
        mark: '✓',
        target: ChoiceField(
          key: Key('stmt-target-${it.id}'),
          value: it.billId,
          options: [for (final x in opts) Choice('${x['id']}', '${x['name']}')],
          onChanged: (v) {
            it.billId = v;
            it.userTarget = true;
            final nb = bills.where((x) => x['id'] == v).firstOrNull;
            if (nb != null) {
              it.billName = '${nb['name']}';
              it.billPlanned = jsNumber(nb['plannedAmount'] ?? nb['amount']);
            }
            onChanged();
          },
        ),
        overrideKey: Key('stmt-override-${it.id}'),
        onOverride: _logAsSpend,
      );
    }
    return Opacity(
      opacity: it.on || it.kind == 'move' ? 1 : 0.62,
      child: Container(
        key: Key('stmt-row-${it.id}'),
        margin: const EdgeInsets.only(top: 8),
        padding: const EdgeInsets.fromLTRB(4, 8, 10, 10),
        decoration: BoxDecoration(
          color: it.flagged ? DuitfulColors.tint(c.warn, 0.08) : c.cardSoft,
          borderRadius: DuitfulRadii.mdAll,
          border: it.flagged
              ? Border.all(color: DuitfulColors.tint(c.warn, 0.5))
              : null,
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Checkbox(
              key: Key('stmt-on-${it.id}'),
              value: it.on,
              onChanged: it.kind == 'move'
                  ? null
                  : (v) {
                      it.on = v ?? false;
                      it.userOn = true;
                      onChanged();
                    },
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: KeyedSubtree(
                          key: ValueKey('payee-${it.id}-${it.aiPlus}-${it.ai}'),
                          child: TextFormField(
                            key: Key('stmt-payee-${it.id}'),
                            initialValue: it.payee,
                            maxLength: 60,
                            style: DuitfulType.body(c, size: 15),
                            decoration: const InputDecoration(
                              isDense: true,
                              counterText: '',
                              border: InputBorder.none,
                              contentPadding: EdgeInsets.symmetric(vertical: 6),
                            ),
                            onChanged: (v) {
                              it.payee = v.trim();
                              it.userPayee = true;
                            },
                          ),
                        ),
                      ),
                      if (it.ai && !it.aiPlus && !it.userPayee)
                        Tooltip(
                          message: tr("Suggested by your phone's AI"),
                          child: Text(
                            'AI',
                            key: Key('stmt-ai-${it.id}'),
                            style: DuitfulType.label(
                              c,
                              size: 11,
                              weight: FontWeight.w700,
                              color: c.ink2,
                            ),
                          ),
                        ),
                      if (it.aiPlus && !it.userPayee)
                        Tooltip(
                          message: tr('Suggested by Duitful AI+ (cloud)'),
                          child: Text(
                            'AI+',
                            key: Key('stmt-aiplus-${it.id}'),
                            style: DuitfulType.label(
                              c,
                              size: 11,
                              weight: FontWeight.w700,
                              color: c.ink2,
                            ),
                          ),
                        ),
                      const SizedBox(width: 8),
                      if (scanned)
                        SizedBox(
                          width: 96,
                          child: TextFormField(
                            key: Key('stmt-amt-${it.id}'),
                            initialValue: it.amount.toStringAsFixed(2),
                            textAlign: TextAlign.end,
                            keyboardType: const TextInputType.numberWithOptions(
                              decimal: true,
                            ),
                            style: DuitfulType.figure(c, color: amtColor),
                            decoration: fieldBox(c),
                            onChanged: (t) {
                              final v = t.trim().isEmpty
                                  ? double.nan
                                  : stmtMoney(t);
                              if (v.isFinite && v >= 0) {
                                it.amount = v;
                                it.row.amount = v;
                                onFigures();
                              }
                            },
                          ),
                        )
                      else
                        Text(
                          '$sign${formatRm((it.amount * 100).round())}',
                          key: Key('stmt-amt-${it.id}'),
                          style: DuitfulType.figure(c, color: amtColor),
                        ),
                    ],
                  ),
                  ?link,
                  const SizedBox(height: 4),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(date, style: DuitfulType.label(c)),
                      _Mini(
                        key: Key('stmt-kind-${it.id}'),
                        value: it.kind,
                        options: [
                          Choice('spend', tr('Spend')),
                          if (debts.isNotEmpty || it.kind == 'debt')
                            Choice('debt', tr('Pay debt')),
                          if (bills.isNotEmpty || it.kind == 'bill')
                            Choice('bill', tr('Mark bill paid')),
                          Choice('income', tr('Income')),
                          Choice('move', tr('Not counted')),
                        ],
                        onChanged: (v) => _setKind(v, debts, bills),
                      ),
                      if (it.kind == 'spend')
                        _Mini(
                          key: Key('stmt-cat-${it.id}'),
                          value: it.category,
                          options: [
                            Choice('', tr('Category')),
                            for (final cat in cats) Choice(cat, cat),
                          ],
                          onChanged: (v) {
                            it.category = v;
                            it.userCat = true;
                            onChanged();
                          },
                        ),
                      if (suggest != null)
                        CatPickChip(
                          key: Key('stmt-catpick-${it.id}'),
                          category: suggest!,
                          onUse: () => onUse(suggest!),
                        ),
                      if (tag.isNotEmpty)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: DuitfulColors.tint(
                              it.flagged && it.note.isEmpty ? c.warn : c.muted,
                              0.14,
                            ),
                            borderRadius: DuitfulRadii.pillAll,
                          ),
                          child: Text(
                            tag,
                            key: Key('stmt-tag-${it.id}'),
                            style: DuitfulType.label(
                              c,
                              size: 12,
                              color: it.flagged && it.note.isEmpty
                                  ? c.warn
                                  : c.ink2,
                            ),
                          ),
                        ),
                    ],
                  ),
                  if (scanned && it.flagged && it.row.balance != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Row(
                        children: [
                          Text(tr('Balance'), style: DuitfulType.label(c)),
                          const SizedBox(width: 8),
                          SizedBox(
                            width: 110,
                            child: TextFormField(
                              key: Key('stmt-bal-${it.id}'),
                              initialValue: it.row.balance!.toStringAsFixed(2),
                              keyboardType:
                                  const TextInputType.numberWithOptions(
                                    decimal: true,
                                  ),
                              decoration: fieldBox(c),
                              onChanged: (t) {
                                final v = t.trim().isEmpty
                                    ? double.nan
                                    : stmtMoney(t);
                                if (v.isFinite && v >= 0) {
                                  it.row.balance = v;
                                  onFigures();
                                }
                              },
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _logAsSpend() {
    it.kind = 'spend';
    it.userKind = true;
    it.debtId = '';
    it.billId = '';
    it.autoMatched = '';
    if (!it.dup) it.on = true;
    onChanged();
  }

  void _setKind(String v, List<Json> debts, List<Json> bills) {
    it.kind = v;
    it.userKind = true;
    if (v == 'debt' && it.debtId.isEmpty && debts.isNotEmpty) {
      it.debtId = '${debts.first['id']}';
    } else if (v == 'bill' && it.billId.isEmpty && bills.isNotEmpty) {
      final ym = it.date.length >= 7 ? it.date.substring(0, 7) : '';
      final inMonth = stmtBillsForMonth(bills, ym).bills;
      final pick = inMonth.isNotEmpty ? inMonth.first : bills.first;
      it.billId = '${pick['id']}';
      it.billName = '${pick['name']}';
      it.billPlanned = jsNumber(pick['plannedAmount'] ?? pick['amount']);
    }
    if (v == 'move') {
      it.on = false;
    } else if (!it.dup) {
      it.on = true;
    }
    onChanged();
  }
}

class _LinkLine extends StatelessWidget {
  const _LinkLine({
    required this.text,
    required this.mark,
    required this.target,
    required this.overrideKey,
    required this.onOverride,
  });
  final String text, mark;
  final Widget target;
  final Key overrideKey;
  final VoidCallback onOverride;

  @override
  Widget build(BuildContext context) {
    final c = DuitfulColors.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '$mark $text',
                  style: DuitfulType.label(
                    c,
                    weight: FontWeight.w600,
                    color: c.gain,
                  ),
                ),
              ),
              TextButton(
                key: overrideKey,
                onPressed: onOverride,
                child: Text(tr('Log as spend')),
              ),
            ],
          ),
          target,
        ],
      ),
    );
  }
}

/// A small select chip: tap for the system menu.
class _Mini extends StatelessWidget {
  const _Mini({
    super.key,
    required this.value,
    required this.options,
    required this.onChanged,
  });
  final String value;
  final List<Choice> options;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final c = DuitfulColors.of(context);
    final cur =
        options.where((o) => o.value == value).firstOrNull ?? options.first;
    return PopupMenuButton<String>(
      tooltip: '',
      initialValue: cur.value,
      onSelected: onChanged,
      itemBuilder: (_) => [
        for (final o in options)
          PopupMenuItem(value: o.value, child: Text(o.text)),
      ],
      child: Container(
        constraints: const BoxConstraints(minHeight: 32),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
          color: c.card,
          borderRadius: DuitfulRadii.pillAll,
          border: Border.all(color: c.line),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(cur.text, style: DuitfulType.label(c, color: c.ink2)),
            const SizedBox(width: 4),
            Icon(Icons.expand_more, size: 16, color: c.muted),
          ],
        ),
      ),
    );
  }
}
