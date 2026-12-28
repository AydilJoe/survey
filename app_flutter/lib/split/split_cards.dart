// The split cards on Debts (renderSplit in split.js): "Owed to you" (a bill
// of two or more people under one "1 of 3 paid" bar; requests and loans as
// plain rows), "You owe", and the "Split a bill" start card. Plus the two
// small sheets they open: add a request someone sent you, and the
// "they say they paid" confirm.
import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../add/sheet_parts.dart';
import '../data/coerce.dart' show round2;
import '../data/js.dart';
import '../data/money_out.dart' show moneyOutShowsWallets, moneyOutWallets;
import '../data/state.dart';
import '../i18n.dart';
import '../money.dart';
import '../theme/theme.dart';
import '../theme/tokens.dart';
import '../widgets/buttons.dart';
import '../widgets/ledger_card.dart';
import '../debts/debt_side.dart' show DebtSide;
import 'split_compose.dart' show SplitMode, SplitSaved;
import 'split_core.dart';
import 'split_mine.dart' show isMine, mineAllowed;
import 'rs_sheet.dart';
import 'split_pick.dart';
import 'split_recurring.dart';
import 'split_relay.dart';
import 'split_share_sheet.dart';
import 'split_sheet.dart';

String _rm(double v) => formatRm((v * 100).round());

class SplitSection extends StatefulWidget {
  const SplitSection({
    super.key,
    required this.state,
    required this.now,
    required this.onChanged,
    required this.say,
    this.side,
    this.onOweByHand,
  });
  final DuitfulState state;
  final DateTime now;
  final VoidCallback onChanged;
  final void Function(String text, {SnackBarAction? action}) say;

  /// Which half to show; null shows both.
  final DebtSide? side;

  /// "Add by hand" under what you owe: a friend's name and an amount.
  final VoidCallback? onOweByHand;

  @override
  State<SplitSection> createState() => _SplitSectionState();
}

class _SplitSectionState extends State<SplitSection> {
  SplitBook get _b => SplitBook(widget.state, now: widget.now);

  /// Which row has its panel open: `repay:<personId>` or `settle:<recId>`.
  String _panel = '';
  final _repay = TextEditingController();
  final _settleCat = TextEditingController();
  String _date = '';
  String _wallet = '';

  /// Bills that became fully paid while on screen keep one moment.
  final Set<String> _justSettled = {};
  Map<String, int>? _openSnapshot;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _relayTick());
  }

  /// Upload changed boxes, then collect "I've paid" (splitRelaySync +
  /// splitRelayPoll). Offline or no relay: nothing happens, links still work.
  Future<void> _relayTick({bool force = false}) async {
    final b = _b;
    var changed = await splitRelay.sync(b);
    final r = await splitRelay.poll(b, force: force);
    changed = changed || r.changed;
    if (!mounted) return;
    if (changed) _changed();
    final fresh = r.fresh;
    if (fresh != null && (ModalRoute.of(context)?.isCurrent ?? true)) {
      await _reviewClaim(fresh);
    }
  }

  void _relaySyncSoon() {
    splitRelay.sync(_b).then((changed) {
      if (changed && mounted) widget.onChanged();
    });
  }

  Future<void> _reviewClaim(String personId) async {
    final claim = relayClaimFor(_b, personId);
    if (claim == null) {
      _changed();
      return;
    }
    final r = await showSplitPaidPrompt(
      context,
      state: widget.state,
      now: widget.now,
      claim: claim,
    );
    if (!mounted) return;
    _changed();
    if (r != null) widget.say(_repaidToast(r));
  }

  @override
  void dispose() {
    _repay.dispose();
    _settleCat.dispose();
    super.dispose();
  }

  void _changed() {
    widget.onChanged();
    if (mounted) setState(() {});
    _relaySyncSoon();
  }

  String _repaidToast(SplitRepaid res) => _repaidToastFor(res);

  void _noticeSettled() {
    final now = <String, int>{};
    for (final rec in _b.outList) {
      final people = SplitBook.billPeople(rec);
      if (people.length < 2) continue;
      now['${rec['id']}'] = people.where((p) => p['status'] == 'open').length;
    }
    final before = _openSnapshot;
    if (before != null) {
      now.forEach((id, open) {
        if ((before[id] ?? 0) > 0 && open == 0) {
          _justSettled.add(id);
          final rec = _b.outList.firstWhere((r) => r['id'] == id);
          WidgetsBinding.instance.addPostFrameCallback(
            (_) => widget.say(
              tr("Everyone's paid for {what}", {'what': rec['title']}),
            ),
          );
        }
      });
    }
    _openSnapshot = now;
  }

  Future<void> _compose({SplitMode mode = SplitMode.split}) => splitComposeFlow(
    context,
    state: widget.state,
    now: widget.now,
    mode: mode,
    save: widget.onChanged,
    onChanged: _changed,
    say: widget.say,
  );

  Future<void> _ingest() async {
    final res = await showSplitIngestSheet(
      context,
      state: widget.state,
      now: widget.now,
    );
    if (res == null || !mounted) return;
    _changed();
    await splitAfterIngest(
      context,
      state: widget.state,
      now: widget.now,
      res: res,
      say: widget.say,
      onChanged: _changed,
    );
  }

  /// One tap, unless there is a wallet to choose between.
  Future<void> _markPaid(String personId) async {
    final found = _b.findPerson(personId);
    if (found == null) return;
    String? wallet;
    if (_b.recurringMonthOf('${found.rec['id']}') == null &&
        splitAsksWallet(widget.state.raw)) {
      wallet = await showLandedInSheet(
        context,
        state: widget.state,
        name: '${found.person['name']}',
        amount: SplitBook.personRemaining(found.person),
        usual: _b.defaultRepayWallet(found.rec),
      );
      if (wallet == null || !mounted) return;
    }
    final res = _b.recordRepayment(
      personId,
      SplitBook.personRemaining(found.person),
      dayIso(widget.now),
      walletId: wallet,
    );
    _changed();
    if (res != null) widget.say(_repaidToast(res));
  }

  void _openRepay(Json rec, Json person) {
    setState(() {
      _panel = 'repay:${person['id']}';
      _repay.text = SplitBook.personRemaining(person).toStringAsFixed(2);
      _date = dayIso(widget.now);
      _wallet = _b.defaultRepayWallet(rec);
    });
  }

  void _saveRepay(String personId) {
    final amount = double.tryParse(_repay.text.trim().replaceAll(',', ''));
    if (amount == null || !(amount > 0)) {
      widget.say(tr('Enter a positive amount'));
      return;
    }
    final res = _b.recordRepayment(
      personId,
      amount,
      _date,
      walletId: moneyOutShowsWallets(widget.state.raw) ? _wallet : null,
    );
    _panel = '';
    _changed();
    if (res != null) widget.say(_repaidToast(res));
  }

  Future<void> _remind(Json rec, Json person) async {
    if (relayNoteReminder(_b, rec)) widget.onChanged();
    final people = SplitBook.billPeople(rec);
    await showSplitShareSheet(
      context,
      state: widget.state,
      now: widget.now,
      target: ShareRequest(
        '${rec['id']}',
        index: people.indexOf(person),
        remind: true,
      ),
    );
    _changed();
  }

  /// "Count only my share", or the whole bill again, for one bill.
  Widget? _mineSwitch(Json rec) {
    if (!mineAllowed(widget.state.raw, rec)) return null;
    final on = isMine(rec);
    return TextButton(
      key: Key('split-mine-${rec['id']}'),
      onPressed: () async {
        if (on) {
          final ok = await duitfulConfirm(
            context,
            tr(
              'Count the whole bill? Your spending goes back to all of it, and what friends paid back becomes income.',
            ),
            ok: tr('Count the whole bill'),
          );
          if (!ok || !mounted) return;
        }
        _b.countOnlyMine(rec, !on);
        _changed();
        widget.say(
          on
              ? tr('Your spending shows the whole bill')
              : tr('Your spending shows only your share'),
        );
      },
      child: Text(on ? tr('Count the whole bill') : tr('Count only my share')),
    );
  }

  Future<void> _cancel(Json rec, Json person) async {
    final ok = await duitfulConfirm(
      context,
      tr(
        isMine(rec)
            ? 'Cancel the request to {name} for {a}? That part goes back into your spending.'
            : 'Cancel the request to {name} for {a}? Repayments already recorded stay in your income.',
        {'name': person['name'], 'a': _rm(SplitBook.personRemaining(person))},
      ),
      ok: tr('Cancel request'),
      cancel: tr('Keep it'),
      danger: true,
    );
    if (!ok) return;
    _b.cancelPerson('${person['id']}');
    _panel = '';
    _changed();
  }

  Future<void> _settle(Json rec, {required String how}) async {
    final res = _b.settleIncoming(
      '${rec['id']}',
      logExpense: how != 'plain',
      category: _settleCat.text,
      date: _date,
    );
    _panel = '';
    _changed();
    if (res == null) return;
    // Their link carried a mailbox: tell them in it. Fire and forget; the
    // "I've paid — tell them" share works if this never arrives.
    final relay = res.record['relay'];
    if (relay is Map) {
      splitRelay.postPaid(
        Map<String, dynamic>.from(relay),
        id: '${res.record['id']}',
        amount: numOf(res.record['amount']),
        date: '${res.record['settledDate']}',
        from: _b.me,
      );
    }
    if (how == 'receipt') {
      await showSplitShareSheet(
        context,
        state: widget.state,
        now: widget.now,
        target: SharePaid('${rec['id']}', date: '${res.record['settledDate']}'),
      );
      _changed();
      return;
    }
    widget.say(
      res.expense != null
          ? tr('Settled and logged as spending')
          : tr('Settled'),
    );
  }

  Future<void> _decline(Json rec) async {
    final byHand = SplitBook.isByHand(rec);
    final vars = {'name': rec['from'], 'a': _rm(numOf(rec['amount']))};
    final ok = await duitfulConfirm(
      context,
      byHand
          ? tr('Remove the {a} you owe {name}?', vars)
          : tr("Decline {name}'s request for {a}?", vars),
      ok: byHand ? tr('Remove') : tr('Decline'),
    );
    if (!ok) return;
    _b.declineIncoming('${rec['id']}');
    _panel = '';
    _changed();
  }

  @override
  Widget build(BuildContext context) {
    final c = DuitfulColors.of(context);
    final b = _b;
    final t = b.totals();
    _noticeSettled();
    final open = b.openPeople();
    final done = b.outList
        .where((r) => _justSettled.contains('${r['id']}'))
        .toList();
    final incoming = b.openIncoming()
      ..sort((x, y) => '${y['date']}'.compareTo('${x['date']}'));
    final picking = splitPicking(b);
    final owe = widget.side != DebtSide.lent;
    final lent = widget.side != DebtSide.owe;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (lent) ...[
          if (widget.side == DebtSide.lent) ?_lateCard(c, b, open),
          if (open.isNotEmpty || done.isNotEmpty || picking.isNotEmpty) ...[
            _owedCard(c, b, open, done, t, picking),
            const SizedBox(height: 12),
          ] else if (widget.side == DebtSide.lent) ...[
            _nobodyOwes(c),
            const SizedBox(height: 12),
          ],
        ],
        if (owe && incoming.isNotEmpty) ...[
          _oweCard(c, b, incoming, t),
          const SizedBox(height: 12),
        ],
        if (lent && RsBook(b).list.isNotEmpty) ...[
          _rsCard(c, RsBook(b)),
          const SizedBox(height: 12),
        ],
        if (widget.side == DebtSide.owe) _oweStart(c) else _lentStart(c),
      ],
    );
  }

  /// Ask for money, lend it, or set up a monthly split.
  Widget _lentStart(DuitfulColors c) => LedgerCard(
    key: const Key('split-start-card'),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          tr('Split a bill'),
          style: DuitfulType.title(c).copyWith(fontSize: 17),
        ),
        Text(
          tr('They get a link — no app needed.'),
          style: DuitfulType.label(c, size: 13.2, color: c.ink2),
        ),
        const SizedBox(height: 10),
        DuitfulButton(
          key: const Key('split-compose'),
          label: tr('Split or request money'),
          onPressed: _compose,
        ),
        const SizedBox(height: 8),
        if (widget.side == DebtSide.lent)
          DuitfulButton(
            key: const Key('split-lend'),
            label: tr('I lent someone money'),
            look: ButtonLook.ghost,
            onPressed: () => _compose(mode: SplitMode.loan),
          )
        else
          _ingestButton(),
        const SizedBox(height: 8),
        DuitfulButton(
          key: const Key('rs-new'),
          label: tr('Every month (rent, bills)'),
          look: ButtonLook.ghost,
          onPressed: () => _rsOpen(''),
        ),
      ],
    ),
  );

  Widget _ingestButton() => DuitfulButton(
    key: const Key('split-ingest'),
    label: tr('Add a request I received'),
    look: ButtonLook.ghost,
    onPressed: _ingest,
  );

  /// Under what you owe: a friend, by hand or from the link they sent.
  Widget _oweStart(DuitfulColors c) => LedgerCard(
    key: const Key('split-owe-start'),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          tr('Owe a friend?'),
          style: DuitfulType.title(c).copyWith(fontSize: 17),
        ),
        const SizedBox(height: 10),
        if (widget.onOweByHand case final add?) ...[
          DuitfulButton(
            key: const Key('split-owe-add'),
            label: tr('Add it by hand'),
            look: ButtonLook.ghost,
            onPressed: add,
          ),
          const SizedBox(height: 8),
        ],
        _ingestButton(),
      ],
    ),
  );

  Widget _nobodyOwes(DuitfulColors c) => LedgerCard(
    key: const Key('split-owed-none'),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          tr('Nobody owes you right now'),
          style: DuitfulType.title(c).copyWith(fontSize: 17),
        ),
        Text(
          tr('Lent someone money or paid for the table? Add it below.'),
          style: DuitfulType.label(c, size: 13.2, color: c.ink2),
        ),
      ],
    ),
  );

  /// Whoever is furthest past their day, with the reminder one tap away.
  /// Nothing while overdue reminders are off in Settings.
  Widget? _lateCard(
    DuitfulColors c,
    SplitBook b,
    List<({Json rec, Json person})> open,
  ) {
    if (!b.overdueEnabled) return null;
    int days(({Json rec, Json person}) x) => b.daysUntil(x.rec['dueDate']) ?? 0;
    final overdue = [
      for (final x in open)
        if (days(x) < 0) x,
    ]..sort((x, y) => days(x).compareTo(days(y)));
    if (overdue.isEmpty) return null;
    final first = overdue.first;
    return LedgerCard(
      key: const Key('split-late-card'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            trn(
              -days(first),
              '{name} is {n} day late with {a}',
              '{name} is {n} days late with {a}',
              {
                'name': first.person['name'],
                'a': _rm(SplitBook.personRemaining(first.person)),
              },
            ),
            style: DuitfulType.body(
              c,
              size: 15.2,
            ).copyWith(fontWeight: FontWeight.w600),
          ),
          Text(
            [
              '${first.rec['title']}',
              if (overdue.length > 1)
                trn(
                  overdue.length - 1,
                  '{n} more is late',
                  '{n} more are late',
                ),
            ].join(' · '),
            style: DuitfulType.label(c, size: 12.8, color: c.ink2),
          ),
          const SizedBox(height: 10),
          DuitfulButton(
            key: const Key('split-late-remind'),
            label: tr('Send a gentle reminder'),
            onPressed: () => _remind(first.rec, first.person),
          ),
        ],
      ),
    );
  }

  Widget _cardHead(DuitfulColors c, String title, String sub) => Row(
    children: [
      Expanded(
        child: Semantics(
          header: true,
          child: Text(
            title,
            style: DuitfulType.title(c).copyWith(fontSize: 17),
          ),
        ),
      ),
      Text(sub, style: DuitfulType.label(c, size: 14, weight: FontWeight.w600)),
    ],
  );

  Widget _hint(DuitfulColors c, String text) => Padding(
    padding: const EdgeInsets.only(top: 6),
    child: Text(text, style: DuitfulType.label(c, size: 12.8, color: c.ink2)),
  );

  Widget _owedCard(
    DuitfulColors c,
    SplitBook b,
    List<({Json rec, Json person})> open,
    List<Json> done,
    SplitTotals t,
    List<Json> picking,
  ) {
    int due(Json rec) => b.daysUntil(rec['dueDate']) ?? 9999;
    final sorted = [...open]
      ..sort((x, y) {
        final d = due(x.rec).compareTo(due(y.rec));
        return d != 0 ? d : '${x.rec['date']}'.compareTo('${y.rec['date']}');
      });
    final children = <Widget>[for (final rec in picking) _pickCard(c, rec)];
    final seen = <String>{};
    for (final x in sorted) {
      final rec = x.rec;
      if (SplitBook.billPeople(rec).length < 2) {
        children.add(_outRow(c, b, rec, x.person));
        continue;
      }
      if (!seen.add('${rec['id']}')) continue;
      children.add(
        _bill(c, rec, [
          for (final y in sorted)
            if (y.rec['id'] == rec['id']) _outRow(c, b, rec, y.person),
        ]),
      );
    }
    for (final rec in done) {
      children.add(_bill(c, rec, const []));
    }
    return LedgerCard(
      key: const Key('split-owed-card'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _cardHead(
            c,
            tr('Owed to you'),
            open.isNotEmpty ? _rm(t.owedToYou) : tr('All paid'),
          ),
          const SizedBox(height: 6),
          ...children,
          _hint(
            c,
            tr(
              'Receivables, not debt — they never touch your payoff plan or weighted rate.',
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _rsOpen(String id) async {
    final toast = await showRsSheet(
      context,
      state: widget.state,
      now: widget.now,
      id: id,
    );
    if (!mounted) return;
    _changed();
    if (toast != null) widget.say(toast);
  }

  /// The Recurring splits card (#rs-card): each one's status line, its
  /// who-paid grid and its actions.
  Widget _rsCard(DuitfulColors c, RsBook r) {
    final all = [...r.list]
      ..sort((a, b) {
        final e = (r.ended(a) ? 1 : 0) - (r.ended(b) ? 1 : 0);
        return e != 0
            ? e
            : finiteOr0(a['createdAt']).compareTo(finiteOr0(b['createdAt']));
      });
    final free = rsFreeCount(widget.state, widget.now);
    return LedgerCard(
      key: const Key('rs-card'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            header: true,
            child: Text(
              tr('Recurring splits'),
              style: DuitfulType.title(c).copyWith(fontSize: 17),
            ),
          ),
          const SizedBox(height: 6),
          for (final rs in all) _rsItem(c, r, rs),
          if (free != null) _hint(c, free),
        ],
      ),
    );
  }

  Widget _rsItem(DuitfulColors c, RsBook r, Json rs) {
    final id = '${rs['id']}';
    final months = r.gridMonths(rs);
    final cols = r.gridPeople(rs, months);
    final ended = r.ended(rs);
    final small = DuitfulType.label(c, size: 12.8);
    Widget cell(String m, String pid) {
      final x = r.cellFor(rs, m, pid);
      return switch (x.k) {
        'paid' => Text(tr('Paid'), style: small.copyWith(color: c.gain)),
        'waiting' => Text(tr('Waiting'), style: small.copyWith(color: c.ink2)),
        'late' when _b.overdueEnabled => InkWell(
          key: Key('rs-late-${x.personId}'),
          onTap: () {
            final f = _b.findPerson(x.personId);
            if (f != null) _remind(f.rec, f.person);
          },
          child: Semantics(
            button: true,
            label: tr('Remind · {n} days late', {'n': x.days}),
            excludeSemantics: true,
            child: Text(
              tr('{n}d late', {'n': x.days}),
              style: small.copyWith(
                color: c.warn,
                decoration: TextDecoration.underline,
              ),
            ),
          ),
        ),
        'late' => Text(
          tr('{n}d late', {'n': x.days}),
          style: small.copyWith(color: c.warn),
        ),
        _ => Text('–', style: small.copyWith(color: c.muted)),
      };
    }

    TableRow row(String m) {
      final mr = r.monthsOf(rs)[m];
      final label = Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Text(rsMonthShort(m, widget.now), style: small),
      );
      if (mr is! Map) {
        final word = rs['paused'] == true && !ended
            ? tr('Paused')
            : tr('Not sent');
        return TableRow(
          children: [
            label,
            for (var i = 0; i < cols.length; i++)
              Text(i == 0 ? word : '', style: small.copyWith(color: c.muted)),
          ],
        );
      }
      if (mr['s'] == 'skipped') {
        return TableRow(
          children: [
            label,
            for (var i = 0; i < cols.length; i++)
              Text(
                i == 0 ? tr('Skipped') : '',
                style: small.copyWith(color: c.muted),
              ),
          ],
        );
      }
      return TableRow(
        children: [label, for (final col in cols) cell(m, col.pid)],
      );
    }

    return Container(
      key: Key('rs-item-$id'),
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: DuitfulColors.tint(c.cardSoft, 0.5),
        borderRadius: DuitfulRadii.mdAll,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            '${rs['name']}',
            style: DuitfulType.label(c, size: 14.4, weight: FontWeight.w600),
          ),
          _hint(c, r.statusLine(rs)),
          if (months.isNotEmpty && cols.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Table(
                key: Key('rs-grid-$id'),
                defaultVerticalAlignment: TableCellVerticalAlignment.middle,
                columnWidths: const {0: IntrinsicColumnWidth()},
                children: [
                  TableRow(
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(right: 10),
                        child: Text(
                          tr('Month'),
                          style: small.copyWith(color: c.ink2),
                        ),
                      ),
                      for (final col in cols)
                        Text(
                          col.name,
                          overflow: TextOverflow.ellipsis,
                          style: small.copyWith(fontWeight: FontWeight.w600),
                        ),
                    ],
                  ),
                  for (final m in months) row(m),
                ],
              ),
            ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: ended
                ? [
                    DuitfulButton(
                      key: Key('rs-delete-$id'),
                      label: tr('Delete'),
                      look: ButtonLook.danger,
                      onPressed: () => _rsDelete(rs),
                    ),
                  ]
                : [
                    DuitfulButton(
                      key: Key('rs-edit-$id'),
                      label: tr('Change'),
                      look: ButtonLook.ghost,
                      onPressed: () => _rsOpen(id),
                    ),
                    DuitfulButton(
                      key: Key('rs-pause-$id'),
                      label: rs['paused'] == true ? tr('Resume') : tr('Pause'),
                      look: ButtonLook.ghost,
                      onPressed: () {
                        final paused = rs['paused'] != true;
                        RsBook(_b).setPaused(id, paused);
                        _changed();
                        widget.say(
                          paused
                              ? tr('Paused · no requests or reminders')
                              : tr('Resumed'),
                        );
                      },
                    ),
                    DuitfulButton(
                      key: Key('rs-end-$id'),
                      label: tr('End'),
                      look: ButtonLook.ghost,
                      onPressed: () => _rsEnd(rs),
                    ),
                  ],
          ),
        ],
      ),
    );
  }

  Future<void> _rsEnd(Json rs) async {
    final ok = await duitfulConfirm(
      context,
      tr('End {name}? Past months stay.', {'name': rs['name']}),
      ok: tr('End'),
    );
    if (!ok || !mounted) return;
    RsBook(_b).end('${rs['id']}');
    _changed();
  }

  Future<void> _rsDelete(Json rs) async {
    final ok = await duitfulConfirm(
      context,
      tr('Delete {name}? Its requests stay under Owed to you.', {
        'name': rs['name'],
      }),
      ok: tr('Delete'),
      danger: true,
    );
    if (!ok || !mounted) return;
    RsBook(_b).delete('${rs['id']}');
    _changed();
  }

  /// splitPickCardHtml: a bill waiting for ticks.
  Widget _pickCard(DuitfulColors c, Json rec) {
    final pc = splitPickCompute(rec);
    final items = pickItems(pickOf(rec)!);
    final others = pc.calc.people.skip(1).toList();
    final claimed = round2(others.fold<double>(0, (a, p) => a + p.amount));
    final unclaimedSum = round2(
      pc.unclaimed.fold<double>(0, (a, i) => a + finiteOr0(items[i]['p'])),
    );
    final id = '${rec['id']}';
    final line = [
      if (pc.ticked > 0)
        '${trn(pc.ticked, '{n} person has ticked', '{n} people have ticked')} · '
            '${tr('{a} claimed', {'a': _rm(claimed)})}'
      else
        tr('Waiting for ticks — send the link to the group'),
      if (pc.unclaimed.isNotEmpty)
        trn(
          pc.unclaimed.length,
          '{n} item unclaimed ({a})',
          '{n} items unclaimed ({a})',
          {'a': _rm(unclaimedSum)},
        ),
    ].join(' · ');
    return Container(
      key: Key('split-pick-$id'),
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: DuitfulColors.tint(c.cardSoft, 0.5),
        borderRadius: DuitfulRadii.mdAll,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '${rec['title']}',
                  style: DuitfulType.label(
                    c,
                    size: 14.4,
                    weight: FontWeight.w600,
                  ),
                ),
              ),
              Text(
                _rm(finiteOr0(rec['total'])),
                style: DuitfulType.label(c, size: 14, weight: FontWeight.w600),
              ),
            ],
          ),
          _hint(c, line),
          for (final p in others)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      p.name,
                      style: DuitfulType.label(c, size: 13.6),
                    ),
                  ),
                  Text(_rm(p.amount), style: DuitfulType.label(c, size: 13.6)),
                ],
              ),
            ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              DuitfulButton(
                key: Key('split-pick-share-$id'),
                label: tr('Send link'),
                look: ButtonLook.ghost,
                onPressed: () => splitPickSend(
                  context,
                  state: widget.state,
                  now: widget.now,
                  rec: rec,
                  say: widget.say,
                ),
              ),
              DuitfulButton(
                key: Key('split-pick-refresh-$id'),
                label: tr('Refresh'),
                look: ButtonLook.ghost,
                onPressed: _pickRefresh,
              ),
              if (pc.ticked > 0)
                DuitfulButton(
                  key: Key('split-pick-done-$id'),
                  label: tr('Done — send requests'),
                  onPressed: () => _pickDone(id),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _pickRefresh() async {
    final r = await splitRelay.poll(_b, force: true);
    if (!mounted) return;
    _changed();
    if (!r.changed) widget.say(tr('Up to date'));
  }

  /// splitPickDone: unclaimed items are the one real choice at the end.
  Future<void> _pickDone(String id) async {
    await splitRelay.poll(_b, force: true);
    if (!mounted) return;
    final rec = _b.outList.where((r) => r['id'] == id).firstOrNull;
    if (rec == null || pickOf(rec) == null) return;
    final pc = splitPickCompute(rec);
    var share = false;
    if (pc.unclaimed.isNotEmpty) {
      final items = pickItems(pickOf(rec)!);
      final sum = round2(
        pc.unclaimed.fold<double>(0, (a, i) => a + finiteOr0(items[i]['p'])),
      );
      final msg = trn(
        pc.unclaimed.length,
        '{n} item ({a}) nobody ticked.',
        '{n} items ({a}) nobody ticked.',
        {'a': _rm(sum)},
      );
      // Not choosing "I'll pay" (Everyone shares, Back, a tap outside)
      // shares them.
      share = !(await duitfulConfirm(
        context,
        '$msg\n\n${tr('Who pays for them?')}',
        ok: tr("I'll pay"),
        cancel: tr('Everyone shares'),
      ));
      if (!mounted) return;
    }
    final done = splitPickFinish(_b, rec, shareUnclaimed: share);
    if (done == null) {
      widget.say(tr('Nobody has ticked anything yet.'));
      return;
    }
    _changed();
    widget.say(
      '${trn(done.n, '{n} request ready', '{n} requests ready')} · '
      '${tr('your share {a}', {'a': _rm(done.yours)})}',
    );
    await showSplitShareSheet(
      context,
      state: widget.state,
      now: widget.now,
      target: ShareRequest(id),
    );
    _changed();
  }

  Widget _bill(DuitfulColors c, Json rec, List<Widget> rows) {
    final people = SplitBook.billPeople(rec);
    final paid = people.where((p) => p['status'] != 'open').toList();
    final all = paid.length == people.length;
    final label = tr('{paid} of {total} paid', {
      'paid': paid.length,
      'total': people.length,
    });
    final back = people.fold<double>(0, (a, p) => a + SplitBook.personPaid(p));
    return Container(
      key: Key('split-bill-${rec['id']}'),
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: DuitfulColors.tint(c.cardSoft, 0.5),
        borderRadius: DuitfulRadii.mdAll,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '${rec['title']}',
                  style: DuitfulType.label(
                    c,
                    size: 14.4,
                    weight: FontWeight.w600,
                  ),
                ),
              ),
              Text(
                all ? tr("Everyone's paid") : label,
                style: DuitfulType.label(c, size: 12.8, color: c.ink2),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Semantics(
            label: label,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                value: people.isEmpty ? 0 : paid.length / people.length,
                minHeight: 6,
                color: c.gain,
                backgroundColor: DuitfulColors.tint(c.border, 0.5),
              ),
            ),
          ),
          if (paid.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                '✓ ${paid.map((p) => p['name']).join(', ')}',
                style: DuitfulType.label(c, size: 12.8, color: c.gain),
              ),
            ),
          if (all)
            Row(
              children: [
                Expanded(
                  child: Text(
                    trn(
                      people.length,
                      '{a} back from {n} person.',
                      '{a} back from {n} people.',
                      {'a': _rm(back)},
                    ),
                    style: DuitfulType.label(c, size: 13.2),
                  ),
                ),
                TextButton(
                  key: Key('split-bill-dismiss-${rec['id']}'),
                  onPressed: () =>
                      setState(() => _justSettled.remove('${rec['id']}')),
                  child: Text(tr('Done')),
                ),
              ],
            )
          else ...[
            ...rows,
            if (_mineSwitch(rec) case final sw?)
              Align(alignment: Alignment.centerLeft, child: sw),
          ],
        ],
      ),
    );
  }

  Widget _actions(List<Widget> buttons) => Wrap(
    spacing: 4,
    runSpacing: 0,
    crossAxisAlignment: WrapCrossAlignment.center,
    children: buttons,
  );

  /// "I've paid" that arrived through the mailbox and isn't confirmed yet.
  Map? _claimOf(Json rec, String personId) {
    final relay = rec['relay'];
    final claims = relay is Map ? relay['claims'] : null;
    final c = claims is Map ? claims[personId] : null;
    return c is Map ? c : null;
  }

  Widget _outRow(DuitfulColors c, SplitBook b, Json rec, Json person) {
    final id = '${person['id']}';
    final remaining = SplitBook.personRemaining(person);
    final paid = SplitBook.personPaid(person);
    final meta = <String>[
      '${rec['title']}',
      isIsoDay(rec['dueDate'])
          ? b.dueLabel(rec['dueDate'], dayLabel)
          : b.ageLabel(rec['date']),
      if (paid > 0)
        tr('{a} of {b} left', {
          'a': _rm(remaining),
          'b': _rm(numOf(person['amount'])),
        }),
    ];
    final overdue =
        isIsoDay(rec['dueDate']) && (b.daysUntil(rec['dueDate']) ?? 0) < 0;
    final recurring = b.recurringMonthOf('${rec['id']}') != null;
    final open = _panel == 'repay:$id';
    return Padding(
      key: Key('split-row-$id'),
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  rec['kind'] == 'loan'
                      ? '${person['name']} · ${tr('Loan')}'
                      : '${person['name']}',
                  style: DuitfulType.body(c, size: 15.2),
                ),
              ),
              Text(
                _rm(remaining),
                style: DuitfulType.label(
                  c,
                  size: 15.2,
                  weight: FontWeight.w600,
                  color: overdue ? c.danger : c.text,
                ),
              ),
            ],
          ),
          Text(
            meta.join(' · '),
            style: DuitfulType.label(c, size: 12.8, color: c.ink2),
          ),
          if (_claimOf(rec, id) case final claim?)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                key: Key('split-claim-$id'),
                onPressed: () => _reviewClaim(id),
                child: Text(
                  tr('{name} says they paid {a} · Review', {
                    'name': '${claim['fr'] ?? ''}'.isNotEmpty
                        ? claim['fr']
                        : person['name'],
                    'a': _rm(numOf(claim['a'])),
                  }),
                ),
              ),
            ),
          _actions([
            TextButton(
              key: Key('split-mark-paid-$id'),
              onPressed: () => _markPaid(id),
              child: Text(tr('Mark paid')),
            ),
            TextButton(
              key: Key('split-part-$id'),
              onPressed: () =>
                  open ? setState(() => _panel = '') : _openRepay(rec, person),
              child: Text(tr('Part')),
            ),
            TextButton(
              key: Key('split-remind-$id'),
              onPressed: () => _remind(rec, person),
              child: Text(tr('Remind')),
            ),
            if (SplitBook.billPeople(rec).length < 2) ?_mineSwitch(rec),
            IconButton(
              key: Key('split-cancel-$id'),
              tooltip: tr('Cancel request from {name}', {
                'name': person['name'],
              }),
              onPressed: () => _cancel(rec, person),
              icon: const Icon(Icons.close, size: 18),
            ),
          ]),
          if (open) ...[
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: LabelledField(
                    label: tr('Repaid ({cur})', {'cur': widget.state.currency}),
                    child: TextField(
                      key: Key('split-repay-$id'),
                      controller: _repay,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      inputFormatters: [
                        FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
                      ],
                      style: DuitfulType.body(c, size: 15.2),
                      decoration: fieldBox(c),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(child: _datePick(Key('split-repay-date-$id'))),
              ],
            ),
            if (!recurring && moneyOutShowsWallets(widget.state.raw))
              LabelledField(
                label: tr('Landed in'),
                child: ChoiceField(
                  key: Key('split-repay-wallet-$id'),
                  value: _wallet,
                  options: moneyOutWallets(widget.state.raw, _wallet),
                  onChanged: (v) => setState(() => _wallet = v),
                ),
              ),
            const SizedBox(height: 6),
            DuitfulButton(
              key: Key('split-repay-save-$id'),
              label: tr('Record'),
              onPressed: () => _saveRepay(id),
            ),
            _hint(
              c,
              recurring
                  ? tr(
                      'Settles their share of a recurring split. Not counted as income.',
                    )
                  : isMine(rec)
                  ? tr(
                      'Goes back to your wallet, not into your income. Your spending stays at your own share.',
                    )
                  : tr(
                      'Logs an income row (“Split repayment”) on that date. Your original expense is left exactly as you paid it.',
                    ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _datePick(Key key, {String label = 'Date'}) => LabelledField(
    label: tr(label),
    child: PickerField(
      key: key,
      label: tr(label),
      text: dayLabel(_date),
      onTap: () async {
        final picked = await showDatePicker(
          context: context,
          initialDate: DateTime.tryParse(_date) ?? widget.now,
          firstDate: DateTime(2000),
          lastDate: DateTime(2100, 12, 31),
        );
        if (picked != null) setState(() => _date = dayIso(picked));
      },
    ),
  );

  Widget _oweCard(
    DuitfulColors c,
    SplitBook b,
    List<Json> incoming,
    SplitTotals t,
  ) {
    return LedgerCard(
      key: const Key('split-owe-card'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _cardHead(c, tr('You owe'), _rm(t.youOwe)),
          const SizedBox(height: 6),
          for (final rec in incoming) _inRow(c, b, rec),
          _hint(
            c,
            tr(
              'Pay in your own banking app, then settle here. Duitful never moves money.',
            ),
          ),
        ],
      ),
    );
  }

  Widget _inRow(DuitfulColors c, SplitBook b, Json rec) {
    final id = '${rec['id']}';
    final open = _panel == 'settle:$id';
    final meta = <String>[
      '${rec['title']}',
      isIsoDay(rec['dueDate'])
          ? b.dueLabel(rec['dueDate'], dayLabel)
          : b.ageLabel(rec['date']),
      if ('${rec['note'] ?? ''}'.isNotEmpty) '${rec['note']}',
    ];
    final pay = rec['pay'] is List ? rec['pay'] as List : const [];
    final byHand = SplitBook.isByHand(rec);
    return Padding(
      key: Key('split-in-$id'),
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '${rec['from']}',
                  style: DuitfulType.body(c, size: 15.2),
                ),
              ),
              Text(
                _rm(numOf(rec['amount'])),
                style: DuitfulType.label(
                  c,
                  size: 15.2,
                  weight: FontWeight.w600,
                ),
              ),
            ],
          ),
          Text(
            meta.join(' · '),
            style: DuitfulType.label(c, size: 12.8, color: c.ink2),
          ),
          for (final r in pay)
            if (r is Map)
              Row(
                children: [
                  Expanded(
                    child: Text(
                      '${'${r['label'] ?? ''}'.isEmpty ? tr('Pay to') : r['label']}  ${r['value']}',
                      style: DuitfulType.label(c, size: 13.6),
                    ),
                  ),
                  TextButton(
                    onPressed: () async {
                      await Clipboard.setData(
                        ClipboardData(text: '${r['value']}'),
                      );
                      widget.say(tr('Copied'));
                    },
                    child: Text(tr('Copy')),
                  ),
                ],
              ),
          _actions([
            TextButton(
              key: Key('split-settle-$id'),
              onPressed: () => setState(() {
                if (open) {
                  _panel = '';
                  return;
                }
                _panel = 'settle:$id';
                _date = dayIso(widget.now);
                final t = '${rec['title'] ?? ''}';
                _settleCat.text = t.isEmpty
                    ? 'Split'
                    : (t.length > 40 ? t.substring(0, 40) : t);
              }),
              child: Text(tr('Settle')),
            ),
            if (!byHand)
              TextButton(
                key: Key('split-paid-share-$id'),
                onPressed: () async {
                  await showSplitShareSheet(
                    context,
                    state: widget.state,
                    now: widget.now,
                    target: SharePaid(id),
                  );
                  _changed();
                },
                child: Text(tr("I've paid — tell them")),
              ),
            IconButton(
              key: Key('split-decline-$id'),
              tooltip: byHand
                  ? tr('Remove')
                  : tr('Decline request from {name}', {'name': rec['from']}),
              onPressed: () => _decline(rec),
              icon: const Icon(Icons.close, size: 18),
            ),
          ]),
          if (open) ...[
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: LabelledField(
                    label: tr('Category'),
                    child: TextField(
                      key: Key('split-settle-cat-$id'),
                      controller: _settleCat,
                      style: DuitfulType.body(c, size: 15.2),
                      decoration: fieldBox(c),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _datePick(
                    Key('split-settle-date-$id'),
                    label: 'Date paid',
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            DuitfulButton(
              key: Key('split-settle-log-$id'),
              label: tr('Settle & log expense'),
              onPressed: () => _settle(rec, how: 'log'),
            ),
            const SizedBox(height: 6),
            Row(
              children: [
                Expanded(
                  child: DuitfulButton(
                    key: Key('split-settle-plain-$id'),
                    label: tr('Settle only'),
                    look: ButtonLook.ghost,
                    onPressed: () => _settle(rec, how: 'plain'),
                  ),
                ),
                if (!byHand) ...[
                  const SizedBox(width: 6),
                  Expanded(
                    child: DuitfulButton(
                      key: Key('split-settle-receipt-$id'),
                      label: tr('Settle & send receipt'),
                      look: ButtonLook.ghost,
                      onPressed: () => _settle(rec, how: 'receipt'),
                    ),
                  ),
                ],
              ],
            ),
            _hint(
              c,
              tr(
                'Duitful never moved this money — you paid {name} in your own banking app. This just records it.',
                {'name': rec['from']},
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/* ---------- add a request I received ---------- */

/// Paste a link or code. Resolves with what it did (the vault is changed
/// for a request; a receipt still needs the confirm).
Future<SplitIngest?> showSplitIngestSheet(
  BuildContext context, {
  required DuitfulState state,
  required DateTime now,
}) => showDuitfulSheet<SplitIngest>(
  context,
  (_) => _IngestSheet(state: state, now: now),
);

class _IngestSheet extends StatefulWidget {
  const _IngestSheet({required this.state, required this.now});
  final DuitfulState state;
  final DateTime now;

  @override
  State<_IngestSheet> createState() => _IngestSheetState();
}

class _IngestSheetState extends State<_IngestSheet> {
  final _code = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  void _add() {
    final raw = splitCodeFromScanned(_code.text);
    try {
      final res = SplitBook(widget.state, now: widget.now).ingestCode(raw);
      Navigator.of(context).pop(res);
    } on SplitError catch (e) {
      setState(() => _error = e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = DuitfulColors.of(context);
    return SheetFrame(
      key: const Key('split-ingest-sheet'),
      title: tr('Add a request'),
      closeKey: const Key('split-ingest-close'),
      children: [
        Text(
          tr('Paste the link or code they sent you.'),
          style: DuitfulType.label(c, size: 13.6, color: c.ink2),
        ),
        const SizedBox(height: 8),
        TextField(
          key: const Key('split-ingest-code'),
          controller: _code,
          minLines: 3,
          maxLines: 5,
          autocorrect: false,
          enableSuggestions: false,
          onChanged: (_) => setState(() => _error = null),
          style: DuitfulType.body(c, size: 14.4),
          decoration: fieldBox(c, hint: 'DFS2.…', error: _error),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: DuitfulButton(
                key: const Key('split-ingest-paste'),
                label: tr('Paste'),
                look: ButtonLook.ghost,
                onPressed: () async {
                  final d = await Clipboard.getData(Clipboard.kTextPlain);
                  if (d?.text != null) setState(() => _code.text = d!.text!);
                },
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: DuitfulButton(
                key: const Key('split-ingest-add'),
                label: tr('Add request'),
                onPressed: _add,
              ),
            ),
          ],
        ),
      ],
    );
  }
}

/* ---------- "they say they paid" ---------- */

/// Books nothing until the person owed taps Confirm.
String _repaidToastFor(SplitRepaid res) {
  final vars = {'name': res.person['name'], 'a': _rm(res.amount)};
  if (!res.settled) {
    return tr('{a} recorded · {b} still owed', {
      'a': _rm(res.amount),
      'b': _rm(SplitBook.personRemaining(res.person)),
    });
  }
  return res.recurring
      ? tr('{name} paid {a} · settled', vars)
      : res.onlyMine
      ? tr('{name} settled · {a} paid back', vars)
      : tr('{name} settled — {a} logged as income', vars);
}

/// Mark paid asks where the money landed only when there is a choice.
bool splitAsksWallet(Json st) => moneyOutWallets(st).length > 2;

/// "Where did it land?": the wallets, the one that paid the bill first. One
/// tap records it; null when closed.
Future<String?> showLandedInSheet(
  BuildContext context, {
  required DuitfulState state,
  required String name,
  required double amount,
  required String usual,
}) => showDuitfulSheet<String>(context, (ctx) {
  final c = DuitfulColors.of(ctx);
  final all = moneyOutWallets(state.raw);
  final list = [
    ...all.where((w) => w.value.isNotEmpty && w.value == usual),
    ...all.where((w) => w.value.isNotEmpty && w.value != usual),
    ...all.where((w) => w.value.isEmpty),
  ];
  return SheetFrame(
    key: const Key('split-landed-sheet'),
    title: tr('Where did it land?'),
    closeKey: const Key('split-landed-close'),
    children: [
      Text(
        tr('{name} paid back {a}.', {'name': name, 'a': _rm(amount)}),
        style: DuitfulType.label(c, size: 14, color: c.ink2),
      ),
      const SizedBox(height: 10),
      for (final (i, w) in list.indexed)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: DuitfulButton(
            key: Key('split-landed-${w.value.isEmpty ? 'none' : w.value}'),
            label: w.text,
            look: i == 0 ? ButtonLook.primary : ButtonLook.ghost,
            onPressed: () => Navigator.of(ctx).pop(w.value),
          ),
        ),
    ],
  );
});

/// splitIngestToast: what an added code says, and a receipt's confirm.
Future<void> splitAfterIngest(
  BuildContext context, {
  required DuitfulState state,
  required DateTime now,
  required SplitIngest res,
  required void Function(String text, {SnackBarAction? action}) say,
  required VoidCallback onChanged,
}) async {
  switch (res) {
    case SplitIngestedRequest(:final record, :final duplicate):
      say(
        duplicate
            ? tr('Already added')
            : tr('Request added: {name} · {a}', {
                'name': record['from'],
                'a': _rm(numOf(record['amount'])),
              }),
      );
    case SplitIngestedPaid(:final person, :final claim):
      if (claim == null) {
        say(tr('{name} is already settled', {'name': person['name']}));
        return;
      }
      final r = await showSplitPaidPrompt(
        context,
        state: state,
        now: now,
        claim: claim,
      );
      if (r != null && context.mounted) {
        onChanged();
        say(_repaidToastFor(r));
      }
  }
}

/// A duitful.app/split link opened the app (splitHandleDeepLink): add what
/// it carries. False when it isn't a split link.
Future<bool> splitHandleDeepLink(
  BuildContext context, {
  required DuitfulState state,
  required DateTime now,
  required String url,
  required void Function(String text, {SnackBarAction? action}) say,
  required VoidCallback onChanged,
}) async {
  if (!RegExp(r'/split(/|#|\?|$)', caseSensitive: false).hasMatch(url)) {
    return false;
  }
  final code = splitCodeFromScanned(url);
  if (!RegExp(r'^DFS\d').hasMatch(code)) return false;
  final SplitIngest res;
  try {
    res = SplitBook(state, now: now).ingestCode(code);
  } on SplitError catch (e) {
    say(e.message);
    return true;
  }
  onChanged();
  if (!context.mounted) return true;
  await splitAfterIngest(
    context,
    state: state,
    now: now,
    res: res,
    say: say,
    onChanged: onChanged,
  );
  return true;
}

Future<SplitRepaid?> showSplitPaidPrompt(
  BuildContext context, {
  required DuitfulState state,
  required DateTime now,
  required SplitPaidClaim claim,
}) => showDuitfulSheet<SplitRepaid>(
  context,
  (_) => _PaidPrompt(state: state, now: now, claim: claim),
);

class _PaidPrompt extends StatefulWidget {
  const _PaidPrompt({
    required this.state,
    required this.now,
    required this.claim,
  });
  final DuitfulState state;
  final DateTime now;
  final SplitPaidClaim claim;

  @override
  State<_PaidPrompt> createState() => _PaidPromptState();
}

class _PaidPromptState extends State<_PaidPrompt> {
  late final SplitBook _b = SplitBook(widget.state, now: widget.now);
  late final _found = _b.findPerson(widget.claim.personId);
  late String _wallet = _found == null ? '' : _b.defaultRepayWallet(_found.rec);

  @override
  Widget build(BuildContext context) {
    final c = DuitfulColors.of(context);
    final f = _found;
    final k = widget.claim;
    if (f == null) {
      return SheetFrame(
        title: tr('Did they pay?'),
        closeKey: const Key('split-paid-close'),
        children: [Text(tr('That request is no longer open.'))],
      );
    }
    final remaining = SplitBook.personRemaining(f.person);
    final short = ((remaining - k.amount) * 100).round() / 100;
    final recurring = _b.recurringMonthOf('${f.rec['id']}') != null;
    final meta = [
      '${f.rec['title']}',
      tr('paid {date}', {'date': dayLabel(k.date)}),
      if (short > 0)
        tr('{a} of {b} would still be owed', {
          'a': _rm(short),
          'b': _rm(remaining),
        }),
    ];
    return SheetFrame(
      key: const Key('split-paid-prompt'),
      title: tr('Did they pay?'),
      closeKey: const Key('split-paid-close'),
      children: [
        Row(
          children: [
            Expanded(child: Text(k.from, style: DuitfulType.body(c, size: 16))),
            Text(
              _rm(k.amount),
              style: DuitfulType.label(c, size: 16, weight: FontWeight.w600),
            ),
          ],
        ),
        Text(
          meta.join(' · '),
          style: DuitfulType.label(c, size: 13.2, color: c.ink2),
        ),
        if (!recurring && moneyOutShowsWallets(widget.state.raw))
          LabelledField(
            label: tr('Landed in'),
            child: ChoiceField(
              value: _wallet,
              options: moneyOutWallets(widget.state.raw, _wallet),
              onChanged: (v) => setState(() => _wallet = v),
            ),
          ),
        const SizedBox(height: 6),
        Text(
          tr(
            "This is {name}'s word, not a bank confirmation. Check the money actually landed before you settle — nothing is recorded until you do.",
            {'name': k.from},
          ),
          style: DuitfulType.label(c, size: 13.2, color: c.ink2),
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: DuitfulButton(
                key: const Key('split-paid-dismiss'),
                label: tr('Not yet'),
                look: ButtonLook.ghost,
                onPressed: () => Navigator.of(context).pop(),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: DuitfulButton(
                key: const Key('split-paid-confirm'),
                label: tr('Confirm & settle'),
                onPressed: () {
                  final relay = f.rec['relay'];
                  if (relay is Map && relay['claims'] is Map) {
                    (relay['claims'] as Map).remove(k.personId);
                  }
                  final res = _b.settleFromPayment(
                    k.personId,
                    k.amount,
                    k.date,
                    walletId:
                        recurring || !moneyOutShowsWallets(widget.state.raw)
                        ? null
                        : _wallet,
                  );
                  Navigator.of(context).pop(res);
                },
              ),
            ),
          ],
        ),
      ],
    );
  }
}

/// Opens the composer on one of the three kinds (the radial / Money out).
Future<SplitSaved?> openSplitCompose(
  BuildContext context, {
  required DuitfulState state,
  required DateTime now,
  SplitMode mode = SplitMode.split,
  double total = 0,
  String title = '',
}) => showSplitSheet(
  context,
  state: state,
  now: now,
  mode: mode,
  total: total,
  title: title,
);

/// The composer and what follows a save: the group's link for a bill to
/// tick, nothing for a loan, else the share sheet. [save] writes the vault;
/// [onChanged] repaints too.
Future<void> splitComposeFlow(
  BuildContext context, {
  required DuitfulState state,
  required DateTime now,
  required VoidCallback save,
  required VoidCallback onChanged,
  required void Function(String text, {SnackBarAction? action}) say,
  SplitMode mode = SplitMode.split,
}) async {
  final saved = await showSplitSheet(
    context,
    state: state,
    now: now,
    mode: mode,
    save: save,
  );
  if (saved == null || !context.mounted) return;
  onChanged();
  if (saved.record['pick'] is Map) {
    await splitPickSend(
      context,
      state: state,
      now: now,
      rec: saved.record,
      say: say,
    );
    return;
  }
  say(saved.toast);
  if (saved.record['kind'] == 'loan') return;
  await showSplitShareSheet(
    context,
    state: state,
    now: now,
    target: ShareRequest('${saved.record['id']}'),
    save: save,
  );
  if (context.mounted) onChanged();
}

/// splitPickShare: one link for the group chat (the share sheet, else the
/// clipboard). The box goes up first so the friend page finds the items.
Future<void> splitPickSend(
  BuildContext context, {
  required DuitfulState state,
  required DateTime now,
  required Json rec,
  required void Function(String) say,
}) async {
  final b = SplitBook(state, now: now);
  final text = splitPickText(b, rec);
  unawaited(splitRelay.sync(b));
  final ok = await textSharer(
    text,
    tr('Tick what you had: {what}', {'what': rec['title']}),
  );
  if (ok) return;
  await Clipboard.setData(ClipboardData(text: text));
  say(tr('Link copied — paste it in the group chat'));
}
