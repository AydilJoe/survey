// Share / Open with Duitful (drainSharedFiles / handleSharedFiles in
// app/ocr.js): a statement PDF or photos shared from a bank app, Mail or
// Files. The phone keeps them (SharedIn.kt, DuitfulSharedIn in
// AppDelegate.swift) until the vault is open and the first-run setup is
// done; then a PDF opens the statement import and photos ask what they are.
// Read on the phone; the copies are deleted once handled.
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../add/sheet_parts.dart';
import '../i18n.dart';
import '../theme/theme.dart';
import '../theme/tokens.dart';
import '../widgets/buttons.dart';

/// One file the phone handed over: a copy in the app's own cache.
typedef SharedFile = ({String path, String mime, String name});

bool sharedIsPdf(SharedFile f) =>
    f.mime == 'application/pdf' || f.name.toLowerCase().endsWith('.pdf');

bool sharedIsImage(SharedFile f) => f.mime.startsWith('image/');

/// What the files become: a statement (any PDF), a question (photos), or
/// nothing Duitful opens.
enum SharedRoute { statement, ask, none }

SharedRoute sharedRoute(List<SharedFile> files) {
  if (files.any(sharedIsPdf)) return SharedRoute.statement;
  if (files.any(sharedIsImage)) return SharedRoute.ask;
  return SharedRoute.none;
}

/// The phone's side, channel `duitful/share`.
abstract class SharedInSource {
  /// The files shared since the last take, once.
  Future<List<SharedFile>> take();

  /// Called when something new is shared while the app is open.
  set onShared(VoidCallback? f);
}

class ChannelSharedIn implements SharedInSource {
  ChannelSharedIn() {
    _ch.setMethodCallHandler((call) async {
      if (call.method == 'shared') _onShared?.call();
    });
  }

  static const _ch = MethodChannel('duitful/share');
  VoidCallback? _onShared;

  @override
  set onShared(VoidCallback? f) => _onShared = f;

  @override
  Future<List<SharedFile>> take() async {
    try {
      final r = await _ch.invokeMethod<List<Object?>>('take');
      return [
        for (final m in r ?? const [])
          if (m is Map)
            (
              path: '${m['path'] ?? ''}',
              mime: '${m['mime'] ?? ''}',
              name: '${m['name'] ?? ''}',
            ),
      ].where((f) => f.path.isNotEmpty).toList();
    } on MissingPluginException {
      return const [];
    } on PlatformException {
      return const [];
    }
  }
}

/// The source the app uses; tests put a fake here.
SharedInSource sharedInSource = ChannelSharedIn();

/// Deletes the copies once handled.
void sharedForget(List<SharedFile> files) {
  for (final f in files) {
    try {
      File(f.path).deleteSync();
    } catch (_) {}
  }
}

/// What the photos are.
enum SharedPick { receipt, statement, transfer, bnpl }

/// "What are these?" for shared photos (#shared-in-dialog).
/// [cloud]: Kira AI+ is on, so a payment screenshot is a third choice.
Future<SharedPick?> showSharedInSheet(
  BuildContext context,
  int photos, {
  bool cloud = false,
}) => showDuitfulSheet<SharedPick>(
  context,
  (_) => _SharedInSheet(photos: photos, cloud: cloud),
);

class _SharedInSheet extends StatelessWidget {
  const _SharedInSheet({required this.photos, required this.cloud});

  final int photos;
  final bool cloud;

  @override
  Widget build(BuildContext context) {
    final c = DuitfulColors.of(context);
    return SheetFrame(
      key: const Key('shared-in'),
      title: tr('What are these?'),
      closeKey: const Key('shared-in-close'),
      children: [
        Text(
          trn(
            photos,
            '{n} photo shared to Duitful.',
            '{n} photos shared to Duitful.',
          ),
          key: const Key('shared-in-what'),
          style: DuitfulType.body(c, size: 15),
        ),
        const SizedBox(height: 14),
        DuitfulButton(
          key: const Key('shared-in-receipt'),
          label: photos > 1 ? tr('Receipts') : tr('A receipt'),
          big: true,
          onPressed: () => Navigator.of(context).pop(SharedPick.receipt),
        ),
        const SizedBox(height: 10),
        DuitfulButton(
          key: const Key('shared-in-statement'),
          label: tr('Bank statement pages'),
          big: true,
          onPressed: () => Navigator.of(context).pop(SharedPick.statement),
        ),
        if (cloud) ...[
          const SizedBox(height: 10),
          DuitfulButton(
            key: const Key('shared-in-transfer'),
            label: '${tr('A payment screenshot')} · AI+',
            look: ButtonLook.ghost,
            onPressed: () => Navigator.of(context).pop(SharedPick.transfer),
          ),
          const SizedBox(height: 10),
          DuitfulButton(
            key: const Key('shared-in-bnpl'),
            label: '${tr('A pay-later plan')} · AI+',
            look: ButtonLook.ghost,
            onPressed: () => Navigator.of(context).pop(SharedPick.bnpl),
          ),
        ],
        const SizedBox(height: 12),
        Text(
          cloud
              ? tr(
                  'A receipt or statement pages are read on your phone. A payment screenshot is read by Kira AI+; a pay-later plan is read on your phone, then its text by Kira AI+.',
                )
              : tr('Read on your phone. Nothing is uploaded.'),
          style: DuitfulType.label(c, size: 13, color: c.ink2),
        ),
        const SizedBox(height: 8),
        DuitfulButton(
          key: const Key('shared-in-cancel'),
          label: tr('Cancel'),
          look: ButtonLook.ghost,
          onPressed: () => Navigator.of(context).pop(),
        ),
      ],
    );
  }
}
