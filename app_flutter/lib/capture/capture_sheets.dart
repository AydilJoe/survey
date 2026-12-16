/// "Wrong?" / "Share the wording" (#capture-share-dialog) and Check
/// auto-capture (#capture-check-dialog, captureCheckLines) from
/// app/capture.js. Android only. The wording is cleaned on the phone
/// (redactAlertSample) and goes out only by the person's own email; the
/// report carries no text and no amounts.
library;

import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../add/sheet_parts.dart';
import '../i18n.dart';
import '../settings/settings_page.dart' show linkOpener, versionReader;
import '../theme/theme.dart';
import '../theme/tokens.dart';
import '../widgets/buttons.dart';
import 'capture_channel.dart';
import 'capture_queue.dart' show coerceCaptureDiag;
import 'capture_rules.dart';

const kSampleTo = 'hello@duitful.app';

/// kind: "missed" (not picked up) or "misread" (a card read it wrongly).
Future<void> showCaptureShareSheet(
  BuildContext context, {
  String kind = 'missed',
  String pkg = '',
  String text = '',
}) {
  return showDuitfulSheet<void>(
    context,
    (_) => _CaptureShareSheet(kind: kind, pkg: pkg, text: text),
  );
}

class _CaptureShareSheet extends StatefulWidget {
  const _CaptureShareSheet({
    required this.kind,
    required this.pkg,
    required this.text,
  });
  final String kind;
  final String pkg;
  final String text;

  @override
  State<_CaptureShareSheet> createState() => _CaptureShareSheetState();
}

class _CaptureShareSheetState extends State<_CaptureShareSheet> {
  late final _raw = TextEditingController(text: widget.text);
  late final _clean = TextEditingController(
    text: redactAlertSample(widget.text),
  );
  late String _app = providerForPackage(widget.pkg)?.packages.first ?? '';

  @override
  void initState() {
    super.initState();
    _raw.addListener(() {
      final next = redactAlertSample(_raw.text);
      if (next != _clean.text) setState(() => _clean.text = next);
    });
  }

  @override
  void dispose() {
    _raw.dispose();
    _clean.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final version = await versionReader().catchError((_) => 'Duitful');
    final pkg = _app.isNotEmpty ? _app : widget.pkg;
    final misread = widget.kind == 'misread';
    final subject =
        'Bank alert sample (${widget.kind}${pkg.isNotEmpty ? ', $pkg' : ''})';
    final body =
        'App: ${pkg.isNotEmpty ? pkg : 'not chosen'}\n'
        '$version · ${misread ? 'read wrongly' : 'not picked up'}\n\n'
        '${_clean.text.trim()}\n';
    await linkOpener(
      Uri(
        scheme: 'mailto',
        path: kSampleTo,
        query:
            'subject=${Uri.encodeComponent(subject)}'
            '&body=${Uri.encodeComponent(body)}',
      ),
    );
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final c = DuitfulColors.of(context);
    final mine = [
      for (final p in kTxnProviders)
        if (p.country == 'MY') p,
    ];
    return SheetFrame(
      title: tr("Share an alert's wording"),
      closeKey: const Key('share-close'),
      children: [
        FieldLabel(tr('The notification')),
        TextField(
          key: const Key('share-raw'),
          controller: _raw,
          minLines: 3,
          maxLines: 6,
          autocorrect: false,
          decoration: fieldBox(c, hint: tr('Paste it from the notification.')),
        ),
        const SizedBox(height: 12),
        FieldLabel(tr('App')),
        DropdownButtonFormField<String>(
          key: const Key('share-app'),
          initialValue: _app,
          isExpanded: true,
          decoration: fieldBox(c),
          items: [
            DropdownMenuItem(value: '', child: Text(tr('Which app sent it?'))),
            for (final p in mine)
              DropdownMenuItem(value: p.packages.first, child: Text(p.name)),
          ],
          onChanged: (v) => setState(() => _app = v ?? ''),
        ),
        const SizedBox(height: 12),
        FieldLabel(tr("What we'll get")),
        TextField(
          key: const Key('share-redacted'),
          controller: _clean,
          minLines: 3,
          maxLines: 6,
          autocorrect: false,
          onChanged: (_) => setState(() {}),
          decoration: fieldBox(c),
        ),
        const SizedBox(height: 4),
        Text(
          tr('Names and numbers removed on this phone. Edit anything else.'),
          style: DuitfulType.label(c),
        ),
        const SizedBox(height: 16),
        DuitfulButton(
          key: const Key('share-send'),
          label: tr('Email it'),
          onPressed: _clean.text.trim().isEmpty ? null : _send,
        ),
      ],
    );
  }
}

String _appName(String pkg) =>
    providerForPackage(pkg)?.name ?? (pkg.isEmpty ? 'unknown' : pkg);

String _when(int ms) {
  if (ms <= 0) return 'never';
  final d = DateTime.fromMillisecondsSinceEpoch(ms);
  return DateFormat('d MMM HH:mm').format(d);
}

/// captureCheckLines: the facts as lines, for the sheet and Copy report.
List<String> captureCheckLines(
  CaptureStatus? n,
  Object? diag, {
  String version = 'Duitful',
}) {
  final lines = <String>[];
  final device = n == null
      ? 'device unknown'
      : [n.manufacturer, n.model].where((x) => x.isNotEmpty).join(' ');
  lines.add(
    '$version · ${device.isEmpty ? 'device unknown' : device}'
    '${n != null && n.sdk > 0 ? ' · Android API ${n.sdk}' : ''}',
  );
  if (n == null) lines.add("Native check: this phone can't report it");
  lines.add(
    'Notification access: ${n == null
        ? 'unknown'
        : n.accessGranted
        ? 'granted'
        : 'NOT granted'}',
  );
  lines.add(
    'Listener: last connected ${_when(n?.connectedAt ?? 0)}'
    '${(n?.disconnectedAt ?? 0) > 0 ? ', last disconnected ${_when(n!.disconnectedAt)}' : ''}',
  );
  lines.add(
    'Battery: ${n == null
        ? 'unknown'
        : n.batteryUnrestricted
        ? 'unrestricted'
        : 'optimised (may stop the listener)'}',
  );
  lines.add('Waiting in store: ${n?.stored ?? 0}');
  final log = n?.log ?? const [];
  final seen = log.length > 10 ? log.sublist(log.length - 10) : log;
  lines.add('Seen by the listener (last ${seen.length}):');
  for (final r in seen.reversed) {
    lines.add('  ${_appName(r.pkg)} · ${_when(r.at)} · ${r.result}');
  }
  if (seen.isEmpty) lines.add('  nothing yet');
  final d = coerceCaptureDiag(diag);
  lines.add('Last drain: ${_when((d['lastDrainAt'] as num).toInt())}');
  final items = d['items'] as List;
  final done = items.length > 10 ? items.sublist(items.length - 10) : items;
  lines.add('Drained (last ${done.length}):');
  for (final x in done.reversed) {
    final t = (x['t'] as num) > 0 ? x['t'] : x['at'];
    lines.add(
      '  ${_appName('${x['p']}')} · ${_when((t as num).toInt())} → ${x['became']}',
    );
  }
  if (done.isEmpty) lines.add('  nothing yet');
  return lines;
}

Future<void> showCaptureCheckSheet(
  BuildContext context, {
  required Object? diag,
  required void Function(String text) say,
}) async {
  final kit = captureKit;
  final status = await kit.status();
  final version = await versionReader().catchError((_) => 'Duitful');
  if (!context.mounted) return;
  final lines = captureCheckLines(status, diag, version: version);
  final report = lines.join('\n');
  await showDuitfulSheet<void>(context, (ctx) {
    final c = DuitfulColors.of(ctx);
    return SheetFrame(
      title: tr('Auto-capture check'),
      closeKey: const Key('capture-check-close'),
      children: [
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: c.bg,
            borderRadius: DuitfulRadii.smAll,
          ),
          child: SelectableText(
            report,
            key: const Key('capture-check-list'),
            style: DuitfulType.label(c, size: 12.5, color: c.text),
          ),
        ),
        const SizedBox(height: 16),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            if (status != null && !status.accessGranted)
              DuitfulButton(
                key: const Key('capture-check-access'),
                label: tr('Allow access'),
                look: ButtonLook.ghost,
                onPressed: kit.openSettings,
              ),
            DuitfulButton(
              key: const Key('capture-check-copy'),
              label: tr('Copy report'),
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: report));
                say(tr('Report copied'));
              },
            ),
          ],
        ),
      ],
    );
  });
}
