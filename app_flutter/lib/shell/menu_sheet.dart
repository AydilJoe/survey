/// ☰ (#menu-dialog in app/index.html): the places that moved off the tab
/// bar in 2.0. Only the ones this app has yet are listed; Kira & Docs,
/// Tax, Help and What's new join as their parts arrive.
library;

import 'package:material_ui/material_ui.dart';

import '../add/sheet_parts.dart';
import '../theme/theme.dart';
import '../theme/tokens.dart';
import '../widgets/bubbles.dart';
import '../widgets/glyphs.dart';
import '../i18n.dart';

enum MenuPick {
  search('Search', Glyph.search, 'menu-search'),
  kiraHub('Kira & Docs', Glyph.sparkle, 'menu-kira-hub'),
  closet("Kira's closet", Glyph.tag, 'menu-closet'),
  settings('Settings', Glyph.settings, 'menu-settings'),
  allEntries('All entries', Glyph.monthly, 'menu-all-entries'),
  reports('Reports', Glyph.reports, 'menu-reports'),
  tax('Tax', Glyph.docs, 'menu-tax'),
  wallets('Wallets', Glyph.wallet, 'menu-wallets');

  const MenuPick(this._label, this.glyph, this.key);
  final String _label;
  String get label => tr(_label);
  final Glyph glyph;
  final String key;
}

Future<MenuPick?> showMenuSheet(BuildContext context) =>
    showDuitfulSheet<MenuPick>(context, (_) => const MenuSheet());

class MenuSheet extends StatelessWidget {
  const MenuSheet({super.key});

  @override
  Widget build(BuildContext context) {
    final c = DuitfulColors.of(context);
    return SheetFrame(
      title: tr('Menu'),
      closeKey: const Key('menu-close'),
      children: [
        // Its own Material, so the tap's ink shows on the sheet's card.
        for (final m in MenuPick.values)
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
