/// "To review" on Home (#pending-card, renderPending in app/script.js):
/// what bank alerts and the quick-add notification found, newest first.
/// Spends, money in, moves between your own accounts and split
/// repayments; nothing is booked without a tap.
library;

import 'dart:async';
import 'dart:io' show Platform;

import 'package:intl/intl.dart' show NumberFormat;
import 'package:material_ui/material_ui.dart';

import '../add/income_sheet.dart';
import '../add/money_out_sheet.dart';
import '../data/js.dart';
import '../data/state.dart';
import '../haptics.dart';
import '../i18n.dart';
import '../money.dart' show formatRm;
import '../pro/ai_plus.dart' show AiPlusApi;
import '../pro/ai_plus_sheet.dart' show aiHub;
import '../pro/cat_pick.dart';
import '../shell/bottom_bar.dart' show Pressable;
import '../split/split_core.dart';
import '../theme/theme.dart';
import '../theme/tokens.dart';
import '../widgets/buttons.dart';
import '../widgets/glyphs.dart';
import '../widgets/ledger_card.dart';
import 'capture_drain.dart';
import 'capture_queue.dart';
import 'capture_rules.dart';
import 'capture_sheets.dart';

extension on String {
  String? get ifNotEmpty => isEmpty ? null : this;
}

/// "Wrong?" and sharing the wording: Android only (captureShareAllowed).
bool captureShareAllowed() => Platform.isAndroid;

class PendingCard extends StatefulWidget {
  const PendingCard({
    super.key,
    required this.state,
    required this.now,
    required this.onChanged,
    required this.say,
    this.sayHop,
    required this.onMoneyOut,
    this.shareAllowed,
    this.api,
  });

  final DuitfulState state;
  final DateTime now;
  final VoidCallback onChanged;
  final void Function(String text, {SnackBarAction? action}) say;

  /// A booked card's toast with Kira's hop (else [say]).
  final void Function(String text)? sayHop;

  /// Edit saved through the Money out sheet: the shell's own follow-up.
  final void Function(MoneyOutOutcome out) onMoneyOut;

  /// Tests: whether "Wrong?" shows (else Android only).
  final bool? shareAllowed;

  /// Kira AI+ (category suggestions); null uses the app's.
  final AiPlusApi? api;

  @override
  State<PendingCard> createState() => _PendingCardState();
}

class _PendingCardState extends State<PendingCard> {
  Timer? _hold;

  CaptureBook get _book => captureBookFor(widget.state, () => widget.now);

  bool get _share => widget.shareAllowed ?? captureShareAllowed();

  @override
  void dispose() {
    _hold?.cancel();
    super.dispose();
  }

  String _money(Object? v) => formatRm((jsNumber(v) * 100).round());

  /// The card's figure as the alert prints it: another currency keeps its own
  /// name, so SGD 12.70 is never shown as RM 12.70.
  String _figure(Json p) => _book.isForeign(p)
      ? '${jsString(p['currency'])} '
            '${NumberFormat('#,##0.00', 'en').format(jsNumber(p['amount'])).replaceFirst(RegExp(r'\.00$'), '')}'
      : _money(p['amount']);

  String? _foreignNote(Json p) => _book.isForeign(p)
      ? tr('Type what it came to in {cur}.', {'cur': widget.state.currency})
      : null;

  /* ---------- Kira suggests a category (catPickPendingRun) ---------- */
  bool _catBusy = false;

  bool _catOpen(Json p) {
    final cat = jsString(p['category']);
    return p['kind'] == null &&
        jsString(p['merchant']).isNotEmpty &&
        (cat.isEmpty || cat == 'Others');
  }

  /// Automatic only (after the "category" preview): payees not asked yet.
  void _catRun(List<Json> items) {
    final st = widget.state.raw;
    final api = widget.api ?? aiHub?.api;
    if (_catBusy || api == null || !catPickAuto(st, widget.now)) return;
    final texts = [
      for (final p in items)
        if (_catOpen(p) && !catPickAsked(st, p['merchant'])) p['merchant'],
    ];
    if (texts.isEmpty) return;
    _catBusy = true;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      try {
        final n = await catPickAsk(
          context,
          state: widget.state,
          api: api,
          texts: texts,
          now: widget.now,
          save: widget.onChanged,
        );
        if (n > 0 && mounted) setState(() {});
      } finally {
        _catBusy = false;
      }
    });
  }

  void _catUse(Json p, String category) {
    p['category'] = category;
    catPickLearn(widget.state.raw, p['merchant'], category, widget.now);
    widget.onChanged();
    setState(() {});
  }

  /// A lone transfer out waits out of sight; repaint when its wait ends.
  void _armHold(CaptureBook b) {
    _hold?.cancel();
    final nowMs = widget.now.millisecondsSinceEpoch;
    int? next;
    for (final p in b.pending) {
      if (jsTruthy(p['kind']) ||
          !jsTruthy(p['transfer']) ||
          jsTruthy(p['noPair'])) {
        continue;
      }
      final left = kPendingHoldMs - (nowMs - jsNumber(p['createdAt']).toInt());
      if (left > 0 && (next == null || left < next)) next = left;
    }
    if (next == null) return;
    _hold = Timer(Duration(milliseconds: next + 50), () {
      if (mounted) setState(() {});
    });
  }

  String _short(Object? half) {
    if (half is! Map) return '';
    final pr = providerById(jsString(half['providerId']));
    final s = pr?.short ?? pr?.name ?? jsString(half['providerName']);
    return s.isNotEmpty ? s : jsString(half['pkg']);
  }

  void _done(
    VoidCallback change,
    String? toast, {
    bool hop = true,
    bool kira = false,
  }) {
    change();
    if (hop) Haptics.light();
    widget.onChanged();
    if (toast == null) return;
    final sayHop = widget.sayHop;
    if (kira && sayHop != null) {
      sayHop(toast);
    } else {
      widget.say(toast);
    }
  }

  void _accept(Json p) {
    final id = jsString(p['id']);
    _done(
      () => _book.acceptSpend(id),
      '${tr('Spending added')} · ${_money(p['amount'])}',
      kira: true,
    );
  }

  /// Money in from abroad: the income sheet, waiting for the amount.
  Future<void> _foreignIncome(Json p) async {
    final who = _firstText([p['sender'], p['label'], p['providerName']]);
    final got = await showIncomeSheet(
      context,
      state: widget.state,
      now: widget.now,
      source: [who, _figure(p)].where((x) => x.isNotEmpty).join(' · '),
    );
    if (!mounted || got == null) return;
    _done(() => _book.dismiss(jsString(p['id'])), got.toast);
  }

  static String _firstText(List<Object?> xs) =>
      xs.map(jsString).firstWhere((x) => x.isNotEmpty, orElse: () => '');

  void _acceptIncome(Json p) {
    if (_book.isForeign(p)) {
      _foreignIncome(p);
      return;
    }
    final id = jsString(p['id']);
    _done(
      () => _book.acceptIncome(id),
      tr('{a} added to income', {'a': _money(p['amount'])}),
      kira: true,
    );
  }

  void _acceptMove(Json p) {
    _done(
      () => _book.acceptMove(jsString(p['id'])),
      tr('Moved between your accounts — not counted as spending or income.'),
    );
  }

  void _splitMove(Json p) =>
      _done(() => _book.splitMove(jsString(p['id'])), null, hop: false);

  void _own(Json p) {
    var name = '';
    _done(() => name = _book.markOwnAccount(jsString(p['id'])), null);
    if (name.isNotEmpty) {
      widget.say(
        tr('Saved. Transfers to {name} count as moves.', {'name': name}),
      );
    }
  }

  /// Better than the web: a dismissed card can come back (Undo).
  void _dismiss(Json p) {
    final b = _book;
    final i = b.pending.indexWhere((x) => x['id'] == p['id']);
    if (i < 0) return;
    final kept = b.pending[i];
    b.dismiss(jsString(kept['id']));
    widget.onChanged();
    widget.say(
      tr('Dismissed'),
      action: SnackBarAction(
        label: tr('Undo'),
        onPressed: () {
          final list = captureBookFor(widget.state, () => widget.now).pending;
          if (list.any((x) => x['id'] == kept['id'])) return;
          list.insert(i.clamp(0, list.length), kept);
          widget.onChanged();
        },
      ),
    );
  }

  /// Edit opens Money out pre-filled. Better than the web: the card stays
  /// until the spend is saved, so closing the sheet loses nothing.
  Future<void> _edit(Json p) async {
    final w = _book.walletForPkg(p['pkg']);
    final cat = jsString(p['category']);
    final out = await showMoneyOutSheet(
      context,
      state: widget.state,
      now: widget.now,
      amount: _book.isForeign(p)
          ? null
          : jsNumber(p['amount']).toStringAsFixed(2),
      note: _book.isForeign(p)
          ? [
              jsString(p['merchant']),
              _figure(p),
            ].where((x) => x.isNotEmpty).join(' · ')
          : jsString(p['merchant']),
      category: cat.isNotEmpty
          ? cat
          : jsString(p['providerName']).isNotEmpty
          ? jsString(p['providerName'])
          : 'Card',
      wallet: w == null ? null : jsString(w['id']),
    );
    if (!mounted || out == null) return;
    _book.dismiss(jsString(p['id']));
    widget.onMoneyOut(out);
  }

  void _settle(Json p, String personId) {
    final w = _book.walletForPkg(p['pkg']);
    final res = SplitBook(widget.state, now: widget.now).settleFromPayment(
      personId,
      jsNumber(p['amount']),
      dayIso(widget.now),
      walletId: w == null ? null : jsString(w['id']),
    );
    _book.dismiss(jsString(p['id']));
    if (res == null) {
      _done(() {}, tr('That request is no longer open.'), hop: false);
      return;
    }
    final name = jsString(res.person['name']);
    _done(
      () {},
      res.settled
          ? res.recurring
                ? tr('{name} paid {a} · settled', {
                    'name': name,
                    'a': _money(res.amount),
                  })
                : res.onlyMine
                ? tr('{name} settled · {a} paid back', {
                    'name': name,
                    'a': _money(res.amount),
                  })
                : tr('{name} settled — {a} logged as income', {
                    'name': name,
                    'a': _money(res.amount),
                  })
          : tr('{a} recorded · {b} still owed', {
              'a': _money(res.amount),
              'b': _money(res.remaining),
            }),
    );
  }

  void _wrong(Json p) {
    final src = p['kind'] == 'move'
        ? (p['from'] is Map ? p['from'] : p['to']) as Map?
        : p;
    showCaptureShareSheet(
      context,
      kind: 'misread',
      pkg: jsString(src?['pkg']),
      text: jsString(src?['raw']),
    );
  }

  Widget _closeBtn(DuitfulColors c, Json p) => Semantics(
    button: true,
    label: tr('Dismiss'),
    excludeSemantics: true,
    child: Pressable(
      key: Key('pending-dismiss-${p['id']}'),
      onTap: () => _dismiss(p),
      child: SizedBox(
        width: 44,
        height: 44,
        child: Center(child: GlyphIcon(Glyph.close, size: 16, color: c.ink2)),
      ),
    ),
  );

  Widget _quiet(DuitfulColors c, String label, Key key, VoidCallback onTap) =>
      Semantics(
        button: true,
        child: Pressable(
          key: key,
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 2),
            child: Text(
              label,
              style: DuitfulType.label(
                c,
                size: 13,
                color: c.ink2,
              ).copyWith(decoration: TextDecoration.underline),
            ),
          ),
        ),
      );

  Widget _row(
    DuitfulColors c,
    Json p, {
    required String name,
    required String amount,
    Color? amountColor,
    required String source,
    String? sub,
    required List<Widget> actions,
    List<Widget> quiet = const [],
  }) {
    final ai =
        jsTruthy(p['ai']) ||
        (p['from'] is Map && jsTruthy((p['from'] as Map)['ai'])) ||
        (p['to'] is Map && jsTruthy((p['to'] as Map)['ai']));
    return Padding(
      key: Key('pending-${p['id']}'),
      padding: const EdgeInsets.only(top: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Text(
                  name,
                  style: DuitfulType.body(
                    c,
                    size: 15.2,
                  ).copyWith(fontWeight: FontWeight.w600),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                amount,
                style: DuitfulType.figure(c, size: 16, color: amountColor),
              ),
            ],
          ),
          Text(source, style: DuitfulType.label(c)),
          if (sub != null)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(sub, style: DuitfulType.label(c, color: c.ink2)),
            ),
          if (ai)
            Text(
              tr("Read by your phone's AI"),
              style: DuitfulType.label(c, size: 12),
            ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              ...quiet,
              if (_share && p['kind'] != 'split-match')
                _quiet(
                  c,
                  tr('Wrong?'),
                  Key('pending-wrong-${p['id']}'),
                  () => _wrong(p),
                ),
            ],
          ),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              _closeBtn(c, p),
              const SizedBox(width: 4),
              Flexible(
                child: Wrap(
                  alignment: WrapAlignment.end,
                  spacing: 8,
                  runSpacing: 8,
                  children: actions,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget? _catChip(Json p) {
    final s = catPickFor(widget.state.raw, p['merchant']);
    if (s == null) return null;
    return CatPickChip(
      key: Key('pending-catpick-${p['id']}'),
      category: s.category,
      onUse: () => _catUse(p, s.category),
    );
  }

  Widget _spend(DuitfulColors c, Json p) {
    final merchant = jsString(p['merchant']);
    final cat = jsString(p['category']);
    final src = jsString(p['providerName']).isNotEmpty
        ? jsString(p['providerName'])
        : jsString(p['pkg']).isNotEmpty
        ? jsString(p['pkg'])
        : tr('Notification');
    return _row(
      c,
      p,
      name: merchant.isNotEmpty ? merchant : tr('Unknown'),
      amount: _figure(p),
      sub: _foreignNote(p),
      source: cat.isNotEmpty ? '$src · $cat' : src,
      quiet: [
        if (_catOpen(p) && catPickOn(widget.state.raw, widget.now))
          ?_catChip(p),
        if (jsTruthy(p['transfer']) && merchant.isNotEmpty)
          _quiet(
            c,
            tr('This is my account'),
            Key('pending-own-${p['id']}'),
            () => _own(p),
          ),
      ],
      actions: [
        if (!_book.isForeign(p))
          DuitfulButton(
            key: Key('pending-edit-${p['id']}'),
            label: tr('Edit'),
            look: ButtonLook.ghost,
            onPressed: () => _edit(p),
          ),
        DuitfulButton(
          key: Key('pending-accept-${p['id']}'),
          label: tr('Add'),
          onPressed: () => _book.isForeign(p) ? _edit(p) : _accept(p),
        ),
      ],
    );
  }

  Widget _income(DuitfulColors c, Json p) {
    final label = jsString(p['label']);
    final sender = jsString(p['sender']);
    final name = label.isNotEmpty
        ? '$label${sender.isNotEmpty ? ' · $sender' : ''}'
        : (sender.isNotEmpty ? sender : tr('Money in'));
    final src = jsString(p['providerName']).isNotEmpty
        ? jsString(p['providerName'])
        : jsString(p['pkg']).isNotEmpty
        ? jsString(p['pkg'])
        : tr('Notification');
    return _row(
      c,
      p,
      name: name,
      amount: '+${_figure(p)}',
      sub: _foreignNote(p),
      amountColor: c.gain,
      source: tr('{source} · Income', {'source': src}),
      quiet: [
        if (sender.isNotEmpty && label.isEmpty)
          _quiet(
            c,
            tr('This is my account'),
            Key('pending-own-${p['id']}'),
            () => _own(p),
          ),
      ],
      actions: [
        DuitfulButton(
          key: Key('pending-income-accept-${p['id']}'),
          label: tr('Add income'),
          look: ButtonLook.gain,
          onPressed: () => _acceptIncome(p),
        ),
      ],
    );
  }

  Widget _move(DuitfulColors c, Json p) {
    final from = p['from'] is Map
        ? _short(p['from'])
        : tr('Your other account');
    final to = p['to'] is Map ? _short(p['to']) : tr('your other account');
    final undo = p['from'] is Map && p['to'] is Map
        ? tr('Not a move')
        : p['from'] is Map
        ? tr('It was a spend')
        : tr('It was income');
    return _row(
      c,
      p,
      name: tr('Moved'),
      amount: _figure(p),
      amountColor: c.ink2,
      source: '$from → $to',
      sub: _firstText([
        if (p['from'] is Map) (p['from'] as Map)['merchant'],
        if (p['to'] is Map) (p['to'] as Map)['sender'],
      ]).ifNotEmpty,
      actions: [
        DuitfulButton(
          key: Key('pending-move-split-${p['id']}'),
          label: undo,
          look: ButtonLook.ghost,
          onPressed: () => _splitMove(p),
        ),
        DuitfulButton(
          key: Key('pending-move-accept-${p['id']}'),
          label: tr('Confirm'),
          onPressed: () => _acceptMove(p),
        ),
      ],
    );
  }

  Widget? _splitMatch(DuitfulColors c, Json p) {
    final matches = [
      for (final m in (p['matches'] is List ? p['matches'] as List : const []))
        if (m is Map) m.cast<String, dynamic>(),
    ];
    if (matches.isEmpty) return null;
    final ambiguous = p['match'] == 'ambiguous';
    final m = matches.first;
    final gap =
        ((jsNumber(m['remaining']) - jsNumber(p['amount'])) * 100).round() /
        100;
    String sub;
    if (ambiguous) {
      sub = tr('Matches {n} open requests — who paid?', {'n': matches.length});
    } else {
      sub = tr('Settle {name}\'s share of {title}?', {
        'name': jsString(m['name']),
        'title': jsString(m['title']),
      });
      if (gap.abs() > 0.005) {
        sub +=
            ' ${gap > 0 ? tr('{a} owed — {b} short', {'a': _money(m['remaining']), 'b': _money(gap)}) : tr('{a} owed — {b} over', {'a': _money(m['remaining']), 'b': _money(-gap)})}';
      }
    }
    final src = [
      p['providerName'],
      p['sender'],
      p['pkg'],
    ].map(jsString).firstWhere((x) => x.isNotEmpty, orElse: () => '');
    return _row(
      c,
      p,
      name: tr('{a} received', {'a': _money(p['amount'])}),
      amount: _money(p['amount']),
      amountColor: c.gain,
      source: src.isNotEmpty ? src : tr('Notification'),
      sub: sub,
      actions: ambiguous
          ? [
              for (final x in matches)
                DuitfulButton(
                  key: Key('pending-settle-${p['id']}-${x['personId']}'),
                  label: jsString(x['name']),
                  look: ButtonLook.ghost,
                  onPressed: () => _settle(p, jsString(x['personId'])),
                ),
            ]
          : [
              DuitfulButton(
                key: Key('pending-settle-${p['id']}-${m['personId']}'),
                label: tr('Settle {name}', {'name': jsString(m['name'])}),
                onPressed: () => _settle(p, jsString(m['personId'])),
              ),
            ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final b = _book;
    _armHold(b);
    final items = b.visible()
      ..sort(
        (x, y) => jsNumber(y['createdAt']).compareTo(jsNumber(x['createdAt'])),
      );
    if (items.isEmpty) return const SizedBox.shrink();
    _catRun(items);
    final c = DuitfulColors.of(context);
    final rows = <Widget>[
      for (final p in items)
        ?switch (p['kind']) {
          'split-match' => _splitMatch(c, p),
          'income' => _income(c, p),
          'move' => _move(c, p),
          _ => _spend(c, p),
        },
    ];
    return LedgerCard(
      key: const Key('pending-card'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Expanded(
                child: Semantics(
                  header: true,
                  child: Text(
                    tr('To check'),
                    style: DuitfulType.title(c).copyWith(fontSize: 17),
                  ),
                ),
              ),
              Text(
                tr('{n} to review', {'n': items.length}),
                key: const Key('pending-sub'),
                style: DuitfulType.label(c),
              ),
            ],
          ),
          for (var i = 0; i < rows.length; i++) ...[
            if (i > 0) Divider(height: 20, color: c.line),
            rows[i],
          ],
          const SizedBox(height: 8),
          Text(
            tr(
              "Spotted from bank / e-wallet notifications. Review before they're added.",
            ),
            style: DuitfulType.label(c, size: 12.5),
          ),
        ],
      ),
    );
  }
}
