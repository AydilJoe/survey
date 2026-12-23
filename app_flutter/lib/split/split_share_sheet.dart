// The share sheet (#split-share-dialog): one person's request (or a
// reminder, or everyone's in one message), and the "I've paid" receipt the
// other way. The QR always carries the link, so any camera opens the
// public page.
import 'dart:async';
import 'dart:io' show File;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:share_plus/share_plus.dart';

import '../add/sheet_parts.dart';
import '../data/state.dart';
import '../i18n.dart';
import '../money.dart';
import '../data/js.dart' show isIsoDay;
import '../theme/theme.dart';
import '../theme/tokens.dart';
import '../widgets/buttons.dart';
import '../widgets/pill_row.dart';
import 'split_core.dart';
import 'split_payto_sheet.dart';
import 'split_relay.dart';
import 'split_remind.dart';
import '../scan/receipt_scan.dart' show photoPicker;

/// Sends text through the phone's share sheet; tests swap it.
typedef TextSharer = Future<bool> Function(String text, String subject);

TextSharer textSharer = (text, subject) async {
  final r = await SharePlus.instance.share(
    ShareParams(text: text, subject: subject),
  );
  return r.status != ShareResultStatus.unavailable;
};

/// What the sheet sends.
sealed class SplitShareTarget {
  const SplitShareTarget();
}

class ShareRequest extends SplitShareTarget {
  const ShareRequest(this.recordId, {this.index = 0, this.remind = false});
  final String recordId;
  final int index;
  final bool remind;
}

class SharePaid extends SplitShareTarget {
  const SharePaid(this.recordId, {this.date});
  final String recordId;
  final String? date;
}

/// The sheet changes the vault only through the name box; the caller saves
/// afterwards.
Future<void> showSplitShareSheet(
  BuildContext context, {
  required DuitfulState state,
  required DateTime now,
  required SplitShareTarget target,
  void Function()? save,
}) => showDuitfulSheet<void>(
  context,
  (_) => SplitShareSheet(state: state, now: now, target: target, save: save),
);

class SplitShareSheet extends StatefulWidget {
  const SplitShareSheet({
    super.key,
    required this.state,
    required this.now,
    required this.target,
    this.save,
  });
  final DuitfulState state;
  final DateTime now;
  final SplitShareTarget target;

  /// Writes the vault once a receipt photo has gone up (it can land after
  /// the sheet closes).
  final void Function()? save;

  @override
  State<SplitShareSheet> createState() => _SplitShareSheetState();
}

class _SplitShareSheetState extends State<SplitShareSheet> {
  late final SplitBook _b = SplitBook(widget.state, now: widget.now);
  late int _index = switch (widget.target) {
    ShareRequest(:final index) => index,
    _ => 0,
  };
  late final bool _askMe = _b.me.isEmpty;
  late final _me = TextEditingController(text: _b.me);
  bool _qr = false;
  bool _more = false;
  bool _photoBusy = false;
  RemindTone _tone = RemindTone.gentle;

  @override
  void dispose() {
    _me.dispose();
    super.dispose();
  }

  String _money(double v) => formatRm((v * 100).round());

  void _keepMe() {
    final v = _me.text.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (v.isEmpty) return;
    _b.split['me'] = v.length > kSplitNameMax
        ? v.substring(0, kSplitNameMax)
        : v;
  }

  void _say(String text) {
    ScaffoldMessenger.maybeOf(context)
      ?..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _send(String text, String subject, String copied) async {
    _keepMe();
    final ok = await textSharer(text, subject);
    if (ok || !mounted) return;
    await Clipboard.setData(ClipboardData(text: text));
    _say(copied);
  }

  /// splitRelayFlushPhoto / the photo input: up once, sealed.
  Future<void> _attach(Json rec, String path, {bool quiet = false}) async {
    if (_photoBusy) return;
    setState(() => _photoBusy = true);
    if (!quiet) _say(tr('Attaching the receipt photo…'));
    var ok = false;
    try {
      ok = await splitRelay.attachPhoto(
        _b,
        rec,
        await File(path).readAsBytes(),
      );
    } catch (_) {
      ok = false;
    }
    if (ok) widget.save?.call();
    if (!mounted) return;
    setState(() => _photoBusy = false);
    if (!quiet) {
      _say(
        ok
            ? tr('Receipt photo attached')
            : tr("Couldn't attach the photo — check your connection"),
      );
    }
  }

  Future<void> _pickPhoto(Json rec) async {
    final path = await photoPicker();
    if (path == null || !mounted) return;
    await _attach(rec, path);
  }

  void _flushPhoto(Json rec) {
    final path = relayPendingPhoto[rec['id']];
    if (path == null || rec['relay'] == null) return;
    relayPendingPhoto.remove(rec['id']);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_attach(rec, path, quiet: true));
    });
  }

  @override
  Widget build(BuildContext context) => switch (widget.target) {
    ShareRequest() => _request(context),
    SharePaid() => _paid(context),
  };

  Widget _nameBox(DuitfulColors c) {
    if (!_askMe) {
      return Text(
        tr('As {name}', {'name': _b.me}),
        key: const Key('split-share-as'),
        style: DuitfulType.label(c, size: 13.2, color: c.ink2),
      );
    }
    return LabelledField(
      label: tr("Your name (so they know who's asking)"),
      child: TextField(
        key: const Key('split-share-me'),
        controller: _me,
        textCapitalization: TextCapitalization.words,
        onChanged: (_) => setState(() {}),
        style: DuitfulType.body(c, size: 15.2),
        decoration: fieldBox(c, hint: tr('e.g. Aydil')),
      ),
    );
  }

  Widget _qrBlock(DuitfulColors c, String link, String name) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: DuitfulButton(
                key: const Key('split-share-qr'),
                label: _qr ? tr('Hide QR') : tr('Show QR'),
                look: ButtonLook.ghost,
                onPressed: () => setState(() => _qr = !_qr),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: DuitfulButton(
                key: const Key('split-copy-link'),
                label: tr('Copy link'),
                look: ButtonLook.ghost,
                onPressed: () async {
                  await Clipboard.setData(ClipboardData(text: link));
                  if (mounted) _say(tr('Link copied'));
                },
              ),
            ),
          ],
        ),
        if (_qr) ...[
          const SizedBox(height: 10),
          Center(
            child: Container(
              key: const Key('split-qr'),
              color: Colors.white,
              padding: const EdgeInsets.all(10),
              child: QrImageView(
                data: link,
                size: 220,
                errorCorrectionLevel: QrErrorCorrectLevel.M,
                errorStateBuilder: (_, _) => SizedBox(
                  width: 220,
                  child: Text(
                    tr(
                      'This request is too long for a QR code — use the link or the code below.',
                    ),
                  ),
                ),
              ),
            ),
          ),
          if (name.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                tr(
                  '{name} scans this with Duitful — or any camera, it opens the request page.',
                  {'name': name},
                ),
                textAlign: TextAlign.center,
                style: DuitfulType.label(c, size: 12.8, color: c.ink2),
              ),
            ),
        ],
      ],
    );
  }

  Widget _request(BuildContext context) {
    final c = DuitfulColors.of(context);
    final t = widget.target as ShareRequest;
    Json? rec;
    for (final r in _b.outList) {
      if (r['id'] == t.recordId) rec = r;
    }
    final people = rec == null ? const <Json>[] : SplitBook.billPeople(rec);
    if (rec == null || people.isEmpty) {
      return SheetFrame(
        title: tr('Share request'),
        closeKey: const Key('split-share-close'),
        children: const [],
      );
    }
    final i = _index.clamp(0, people.length - 1);
    final person = people[i];
    _keepMe();
    final code = _b.requestCode(rec, person);
    _flushPhoto(rec);
    final link = splitShareLink(code);
    final name = '${person['name']}';
    final title = t.remind
        ? tr('Remind {name}', {'name': name})
        : people.length > 1
        ? tr("{name}'s share · {i} of {n}", {
            'name': name,
            'i': i + 1,
            'n': people.length,
          })
        : tr("Request {name}'s share", {'name': name});
    final sub = [
      _money(SplitBook.personRemaining(person)),
      '${rec['title']}',
      if (isIsoDay(rec['dueDate'])) _b.dueLabel(rec['dueDate'], dayLabel),
    ].join(' · ');
    final r = rec;
    return SheetFrame(
      key: const Key('split-share-sheet'),
      title: title,
      closeKey: const Key('split-share-close'),
      children: [
        Text(
          sub,
          key: const Key('split-share-sub'),
          style: DuitfulType.label(c, size: 13.6, color: c.ink2),
        ),
        const SizedBox(height: 8),
        _nameBox(c),
        const SizedBox(height: 10),
        if (t.remind)
          ..._remind(c, r, person, code)
        else if (people.length > 1) ...[
          DuitfulButton(
            key: const Key('split-share-all'),
            label: tr('Send all {n} in one message', {'n': people.length}),
            big: true,
            onPressed: () {
              _keepMe();
              _send(
                _b.groupShareText(r),
                tr('Split: {what}', {'what': r['title']}),
                tr('Copied — paste it in the group chat'),
              );
            },
          ),
          const SizedBox(height: 8),
          DuitfulButton(
            key: const Key('split-share-link'),
            label: tr("Send {name}'s only", {'name': name}),
            look: ButtonLook.ghost,
            onPressed: () => _send(
              _b.shareText(r, person, code, dayLabel),
              tr('Request for {what}', {'what': r['title']}),
              tr('Request copied — paste it to them'),
            ),
          ),
        ] else
          DuitfulButton(
            key: const Key('split-share-link'),
            label: tr('Share link (WhatsApp, anything)'),
            big: true,
            onPressed: () => _send(
              _b.shareText(r, person, code, dayLabel),
              tr('Request for {what}', {'what': r['title']}),
              tr('Request copied — paste it to them'),
            ),
          ),
        const SizedBox(height: 10),
        _qrBlock(c, link, name),
        const SizedBox(height: 6),
        _moreOptions(c, r, person, code),
        const SizedBox(height: 10),
        Row(
          children: [
            if (people.length > 1 && !t.remind)
              Expanded(
                child: DuitfulButton(
                  key: const Key('split-share-next'),
                  label: tr('Next person →'),
                  look: ButtonLook.ghost,
                  onPressed: () =>
                      setState(() => _index = (i + 1) % people.length),
                ),
              ),
            if (people.length > 1 && !t.remind) const SizedBox(width: 8),
            Expanded(
              child: DuitfulButton(
                key: const Key('split-share-done'),
                label: tr('Done'),
                look: ButtonLook.ghost,
                onPressed: () {
                  _keepMe();
                  Navigator.of(context).pop();
                },
              ),
            ),
          ],
        ),
      ],
    );
  }

  /// A reminder: pick how it sounds, read it, send it.
  List<Widget> _remind(DuitfulColors c, Json rec, Json person, String code) {
    final head = remindHead(_b, rec, person, _tone);
    String text() => _b.shareText(
      rec,
      person,
      code,
      dayLabel,
      remind: true,
      head: head,
    );
    return [
      PillRow<RemindTone>(
        options: [for (final t in RemindTone.values) (t, remindToneLabel(t))],
        value: _tone,
        onChanged: (t) => setState(() => _tone = t),
        keyOf: (t) => 'remind-${t.name}',
      ),
      const SizedBox(height: 10),
      Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: c.bg,
          borderRadius: DuitfulRadii.mdAll,
        ),
        child: Text(
          // The first line only: the link under it is long and says nothing.
          text().split('\n').first,
          key: const Key('remind-preview'),
          style: DuitfulType.body(c, size: 14.5),
        ),
      ),
      const SizedBox(height: 4),
      Text(
        tr('The link to pay goes under it.'),
        style: DuitfulType.label(c, size: 12.8, color: c.ink2),
      ),
      const SizedBox(height: 10),
      DuitfulButton(
        key: const Key('split-share-link'),
        label: tr('Send reminder'),
        big: true,
        onPressed: () => _send(
          text(),
          tr('Request for {what}', {'what': rec['title']}),
          tr('Request copied — paste it to them'),
        ),
      ),
    ];
  }

  /// "More options" (1.82.0): transfer details, How to pay me, what leaves
  /// the phone, and the bare code.
  Widget _moreOptions(DuitfulColors c, Json rec, Json person, String code) {
    final payTo = _b.payTo;
    final payRows = _b.payToEnabled ? payTo : const <Json>[];
    final me = _me.text.trim().isNotEmpty ? _me.text.trim() : _b.me;
    final preview = [
      me.isNotEmpty ? me : tr('your name (not set)'),
      _money(SplitBook.personRemaining(person)),
      '"${rec['title']}"',
      if (isIsoDay(rec['dueDate']))
        tr('due {date}', {'date': dayLabel(rec['dueDate'] as String)}),
      payRows.isNotEmpty
          ? tr('your transfer details ({rows})', {
              'rows': payRows
                  .map(
                    (r) => '${r['label']}'.isNotEmpty ? r['label'] : r['value'],
                  )
                  .join(', '),
            })
          : tr('no transfer details'),
      if (rec['relay'] != null) tr("a key to this bill's encrypted mailbox"),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextButton(
          key: const Key('split-share-more'),
          style: TextButton.styleFrom(
            alignment: Alignment.centerLeft,
            padding: EdgeInsets.zero,
          ),
          onPressed: () => setState(() => _more = !_more),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  tr('More options'),
                  style: DuitfulType.label(
                    c,
                    size: 14.4,
                    weight: FontWeight.w600,
                  ),
                ),
              ),
              Icon(_more ? Icons.expand_less : Icons.expand_more, size: 20),
            ],
          ),
        ),
        if (_more) ...[
          SwitchRow(
            key: const Key('split-share-payto'),
            label: tr('Include my transfer details'),
            value: _b.payToEnabled,
            onChanged: (v) => setState(() => _b.split['payToEnabled'] = v),
          ),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              key: const Key('split-payto-open'),
              onPressed: () async {
                _keepMe();
                await showSplitPayToSheet(
                  context,
                  state: widget.state,
                  now: widget.now,
                );
                // The payload on screen must match what would leave now.
                if (mounted) {
                  setState(() => _me.text = _b.me);
                }
              },
              child: Text(
                payTo.isNotEmpty
                    ? trn(
                        payTo.length,
                        'How to pay me — edit ({n} row)',
                        'How to pay me — edit ({n} rows)',
                      )
                    : tr(
                        'Add your DuitNow or bank, so they can pay from the link',
                      ),
              ),
            ),
          ),
          if (rec['relay'] case final Map relay) ...[
            Text(
              relay['photo'] == true || _photoBusy
                  ? tr(
                      "Receipt photo attached. Everyone with a link can see it; Duitful can't.",
                    )
                  : tr(
                      'Everyone with a link sees who has paid. Duitful can\'t read any of it.',
                    ),
              key: const Key('split-relay-note'),
              style: DuitfulType.label(c, size: 12.8, color: c.ink2),
            ),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                key: const Key('split-relay-photo'),
                onPressed: _photoBusy ? null : () => _pickPhoto(rec),
                child: Text(
                  relay['photo'] == true
                      ? tr('Replace receipt photo')
                      : tr('Attach receipt photo'),
                ),
              ),
            ),
          ],
          const SizedBox(height: 8),
          Text(
            tr('What leaves your phone'),
            style: DuitfulType.label(c, size: 12.8, weight: FontWeight.w600),
          ),
          Text(
            preview.join(' · '),
            key: const Key('split-preview'),
            style: DuitfulType.label(c, size: 12.8, color: c.ink2),
          ),
          const SizedBox(height: 8),
          DuitfulButton(
            key: const Key('split-copy-code'),
            label: tr('Copy code'),
            look: ButtonLook.ghost,
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: code));
              if (mounted) _say(tr('Request code copied'));
            },
          ),
        ],
      ],
    );
  }

  Widget _paid(BuildContext context) {
    final c = DuitfulColors.of(context);
    final t = widget.target as SharePaid;
    Json? rec;
    for (final r in _b.inList) {
      if (r['id'] == t.recordId) rec = r;
    }
    if (rec == null) {
      return SheetFrame(
        title: tr("I've paid"),
        closeKey: const Key('split-share-close'),
        children: const [],
      );
    }
    final r = rec;
    final date = isIsoDay(t.date)
        ? t.date!
        : isIsoDay(r['settledDate'])
        ? r['settledDate'] as String
        : dayIso(widget.now);
    _keepMe();
    final code = splitEncodePayload(_b.paidPayload(r, date: date));
    return SheetFrame(
      key: const Key('split-paid-share-sheet'),
      title: tr('Tell {name} you paid', {'name': r['from']}),
      closeKey: const Key('split-share-close'),
      children: [
        Text(
          '${_money(numOf(r['amount']))} · ${r['title']}',
          style: DuitfulType.label(c, size: 13.6, color: c.ink2),
        ),
        const SizedBox(height: 8),
        _nameBox(c),
        const SizedBox(height: 10),
        DuitfulButton(
          key: const Key('split-share-link'),
          label: tr('Share link (WhatsApp, anything)'),
          big: true,
          onPressed: () => _send(
            _b.paidShareText(r, code, date, dayLabel),
            tr('Payment for {name}', {'name': r['title']}),
            tr('Confirmation copied — paste it to them'),
          ),
        ),
        const SizedBox(height: 10),
        _qrBlock(c, splitShareLink(code), '${r['from']}'),
        const SizedBox(height: 10),
        DuitfulButton(
          key: const Key('split-share-done'),
          label: tr('Done'),
          look: ButtonLook.ghost,
          onPressed: () => Navigator.of(context).pop(),
        ),
      ],
    );
  }
}
