// The two Kira AI+ (cloud) sheets from app/index.html and the call that
// uses them: #ai-disclosure-dialog (before the Settings switch turns on)
// and #ai-preview-dialog (the redacted text, once per kind of data), then
// ?op=run with the phone's own checks (aiCloudRun in app/ai-cloud.js).
import 'package:material_ui/material_ui.dart';

import '../add/sheet_parts.dart';
import '../data/state.dart';
import '../i18n.dart';
import '../theme/theme.dart';
import '../theme/tokens.dart';
import '../widgets/buttons.dart';
import 'ai_cloud.dart';
import 'ai_plus.dart';

/// "Before you turn on": true when the person turns it on.
Future<bool> showAiDisclosure(BuildContext context) async {
  final ok = await showDuitfulSheet<bool>(context, (ctx) {
    final c = DuitfulColors.of(ctx);
    Widget point(String t) => Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Text('• ${tr(t)}', style: DuitfulType.body(c, size: 14)),
    );
    return SheetFrame(
      title: tr('Before you turn on Duitful AI+ (cloud)'),
      closeKey: const Key('ai-disclosure-close'),
      children: [
        Text(
          tr(
            'Duitful AI+ sends only the single receipt, statement chunk, document, or short phrase you ask it to read — never your vault, balances, debts, or history.',
          ),
          style: DuitfulType.body(c, size: 14).copyWith(color: c.ink2),
        ),
        const SizedBox(height: 10),
        point(
          'NRIC, account and card numbers, emails, phone numbers, and street addresses are stripped on your device first.',
        ),
        point('Duitful stores zero request bodies, images, or AI outputs.'),
        point(
          "Uses Google's Paid Gemini API, where Google does not use your data to train models.",
        ),
        point('You can turn Duitful AI+ off anytime in Settings.'),
        const SizedBox(height: 12),
        DuitfulButton(
          key: const Key('ai-disclosure-accept'),
          label: tr('Turn on Duitful AI+ (cloud)'),
          onPressed: () => Navigator.of(ctx).pop(true),
        ),
        const SizedBox(height: 8),
        DuitfulButton(
          key: const Key('ai-disclosure-cancel'),
          label: tr('Cancel'),
          look: ButtonLook.ghost,
          onPressed: () => Navigator.of(ctx).pop(false),
        ),
      ],
    );
  });
  return ok == true;
}

/// aiConfirmFirstSend: the redacted text, once per kind of data. A kind
/// already agreed to goes straight through; closing the sheet = don't send.
Future<bool> aiConfirmFirstSend(
  BuildContext context, {
  required Json raw,
  required String task,
  required Json redacted,
  required VoidCallback save,
}) async {
  final kind = aiTaskKind(task, redacted);
  final seen = raw['aiPlusPreviewedKinds'];
  if (seen is Map && seen[kind] == true) return true;
  final ok = await showDuitfulSheet<bool>(context, (ctx) {
    final c = DuitfulColors.of(ctx);
    return SheetFrame(
      title: tr('Preview what leaves your device'),
      closeKey: const Key('ai-preview-close'),
      children: [
        Text(
          tr(
            'This redacted snippet will be sent to Duitful AI+ (cloud) for this task. Your vault is never sent.',
          ),
          style: DuitfulType.body(c, size: 14).copyWith(color: c.ink2),
        ),
        const SizedBox(height: 10),
        Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: c.bg,
            borderRadius: DuitfulRadii.mdAll,
          ),
          child: SelectableText(
            aiPreviewSnippet(task, redacted),
            key: const Key('ai-preview-body'),
            style: DuitfulType.body(
              c,
              size: 13,
            ).copyWith(fontFamily: 'monospace'),
          ),
        ),
        const SizedBox(height: 12),
        DuitfulButton(
          key: const Key('ai-preview-send'),
          label: tr('Send to Duitful AI+ (cloud)'),
          onPressed: () => Navigator.of(ctx).pop(true),
        ),
        const SizedBox(height: 8),
        DuitfulButton(
          key: const Key('ai-preview-cancel'),
          label: tr('Cancel'),
          look: ButtonLook.ghost,
          onPressed: () => Navigator.of(ctx).pop(false),
        ),
      ],
    );
  });
  if (ok != true) return false;
  raw['aiPlusPreviewedKinds'] = {
    if (seen is Map) ...seen.cast<String, dynamic>(),
    kind: true,
  };
  save();
  return true;
}

/// What a cloud call gave: a checked result, or nothing (and why).
typedef AiCloudOutcome = ({Json? result, bool quota});

/// aiCloudRun: allowed → redacted → previewed once → sent → checked. Null
/// result when off, refused, offline or at the limit; never throws.
Future<AiCloudOutcome> aiCloudRun(
  BuildContext context, {
  required DuitfulState state,
  required AiPlusApi api,
  required String task,
  required Json input,
  required DateTime now,
  required VoidCallback save,
  required Json? Function(Object? output, Json redacted) check,
}) async {
  final raw = state.raw;
  final ms = now.millisecondsSinceEpoch;
  if (!aiCloudAllowed(raw, ms)) return (result: null, quota: false);
  final redacted = redactForCloudAi(input);
  final ok = await aiConfirmFirstSend(
    context,
    raw: raw,
    task: task,
    redacted: redacted,
    save: save,
  );
  if (!ok) return (result: null, quota: false);
  final a = await api.run(
    task,
    redacted,
    quality: aiCloudQuality(raw),
    headers: aiAuthHeaders(raw, ms),
  );
  if (a.status != null) {
    aiMergeStatus(raw, a.status!, ms);
    save();
  }
  if (a.quota) return (result: null, quota: true);
  final r = a.result;
  return (result: r == null ? null : check(r, redacted), quota: false);
}

/// The Fast / Smart / Deep pills (data-ai-quality): one stored
/// `aiQuality`, the same in Settings and in Kira's chat.
class AiQualityPicker extends StatelessWidget {
  const AiQualityPicker({
    super.key,
    required this.value,
    required this.onChanged,
    this.keyPrefix = 'ai-quality',
  });

  final String value;
  final ValueChanged<String> onChanged;
  final String keyPrefix;

  static const _names = {'fast': 'Fast', 'smart': 'Smart', 'deep': 'Deep'};

  @override
  Widget build(BuildContext context) {
    final c = DuitfulColors.of(context);
    return Semantics(
      label: tr('Kira model'),
      child: Wrap(
        spacing: 8,
        runSpacing: 6,
        children: [
          for (final e in kAiQualityWeights.entries)
            ChoiceChip(
              key: Key('$keyPrefix-${e.key}'),
              selected: value == e.key,
              onSelected: (_) => onChanged(e.key),
              label: Text(
                '${tr(_names[e.key]!)} · '
                '${value == e.key && e.value > 2 ? tr('uses {n}', {'n': '${e.value}'}) : '${e.value}×'}',
                style: DuitfulType.body(c, size: 14),
              ),
            ),
        ],
      ),
    );
  }
}

/// A small "reading" dialog; the returned function closes it (once).
VoidCallback aiReadingDialog(BuildContext context, String label, {Key? key}) {
  final nav = Navigator.of(context, rootNavigator: true);
  var open = true;
  showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (c) => PopScope(
      canPop: false,
      child: AlertDialog(
        key: key,
        content: Row(
          children: [
            const SizedBox(
              width: 22,
              height: 22,
              child: CircularProgressIndicator(strokeWidth: 2.5),
            ),
            const SizedBox(width: 14),
            Expanded(child: Text(label)),
          ],
        ),
      ),
    ),
  ).whenComplete(() => open = false);
  return () {
    if (open) {
      open = false;
      nav.pop();
    }
  };
}
