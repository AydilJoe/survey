// Kira & Docs (#kira-hub-dialog in app/index.html): the radial's fourth
// bubble and ☰ → Kira & Docs. Talk or type to Kira, and the documents
// Duitful reads. Rows whose part isn't here yet say so when tapped.
import 'package:material_ui/material_ui.dart';

import '../add/sheet_parts.dart';
import '../data/offered.dart';
import '../data/tier.dart';
import '../i18n.dart';
import '../theme/theme.dart';
import '../theme/tokens.dart';
import '../widgets/bubbles.dart';
import '../widgets/glyphs.dart';

enum HubPick {
  voice('Ask or log by voice', Glyph.sparkle, 'btn-voice'),
  statement('Import bank statement', Glyph.docs, 'hub-doc-statement'),
  ea('Import Borang EA (tax)', Glyph.docs, 'hub-doc-ea'),
  loan('Read loan / financing letter', Glyph.docs, 'hub-doc-loan'),
  transfer('Payment screenshot', Glyph.docs, 'hub-doc-transfer'),
  bnpl('Pay-later or instalment plan', Glyph.docs, 'hub-doc-bnpl'),
  fund('EPF, ASB or Tabung Haji statement', Glyph.docs, 'hub-doc-fund'),
  receipts('Several receipts at once', Glyph.docs, 'hub-doc-receipts'),
  splitItems('Split bill by receipt items', Glyph.split, 'hub-doc-split');

  /// Read by Kira AI+ only, so not shown where AI+ isn't offered.
  bool get needsAiPlus => switch (this) {
    loan || transfer || bnpl || fund => true,
    _ => false,
  };

  const HubPick(this._label, this.glyph, this.key);
  final String _label;
  String get label => tr(_label);
  final Glyph glyph;
  final String key;
}

Future<HubPick?> showKiraHubSheet(
  BuildContext context, {
  required KiraTier tier,
}) => showDuitfulSheet<HubPick>(context, (_) => KiraHubSheet(tier: tier));

class KiraHubSheet extends StatelessWidget {
  const KiraHubSheet({super.key, required this.tier});
  final KiraTier tier;

  @override
  Widget build(BuildContext context) {
    final c = DuitfulColors.of(context);
    return SheetFrame(
      title: tier.paid ? tr('Kira & Docs') : tr('Docs'),
      closeKey: const Key('kira-hub-close'),
      children: [
        for (final m in HubPick.values)
          if (aiPlusOffered || !m.needsAiPlus)
            Material(
              type: MaterialType.transparency,
              child: ListTile(
                key: Key(m.key),
                contentPadding: const EdgeInsets.symmetric(horizontal: 4),
                minTileHeight: 48,
                leading: c.classic
                    ? GlyphIcon(m.glyph, size: 22, color: c.text)
                    : GlyphBubble(
                        glyph: m.glyph,
                        fill: bubbleFillFor(c, m.label),
                        ink: c.text,
                        size: 38,
                      ),
                title: Text(m.label, style: DuitfulType.body(c)),
                onTap: () => Navigator.of(context).pop(m),
              ),
            ),
      ],
    );
  }
}
