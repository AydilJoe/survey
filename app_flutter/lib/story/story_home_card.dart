/// Kira's story on Home: the year's through January, then last month's in a
/// month's first week, so the story isn't only found by opening Reports.
/// Opening it or ✕ puts the card away; Reports keeps the story.
library;

import 'package:material_ui/material_ui.dart';

import '../data/state.dart';
import '../i18n.dart';
import '../theme/theme.dart';
import '../theme/tokens.dart';
import '../widgets/buttons.dart';
import '../widgets/glyphs.dart';
import '../widgets/ledger_card.dart';
import 'story_facts.dart';
import 'story_page.dart';

class StoryHomeCard extends StatelessWidget {
  const StoryHomeCard({
    super.key,
    required this.state,
    required this.now,
    required this.onChanged,
    required this.say,
  });

  final DuitfulState state;
  final DateTime now;

  /// Saves the vault.
  final VoidCallback onChanged;
  final void Function(String) say;

  void _seen(String key) {
    state.raw[kStorySeenKey] = key;
    onChanged();
  }

  @override
  Widget build(BuildContext context) {
    final offer = storyForHome(state.raw, dayIso(now));
    if (offer == null) return const SizedBox.shrink();
    final c = DuitfulColors.of(context);
    return LedgerCard(
      key: const Key('story-home'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CardHead(
            title: tr("Kira's story"),
            glyph: Glyph.sparkle,
            trailing: IconButton(
              key: const Key('story-home-close'),
              tooltip: tr('Dismiss'),
              onPressed: () {
                _seen(offer.key);
                say(tr("Kira's story is still in Reports."));
              },
              constraints: const BoxConstraints.tightFor(width: 44, height: 44),
              icon: GlyphIcon(Glyph.close, size: 18, color: c.muted),
            ),
          ),
          Text(
            tr(
              'A few slides about how it went. Percentages only, so you can share them.',
            ),
            style: DuitfulType.body(c, size: 15),
          ),
          const SizedBox(height: DuitfulSpace.s12),
          DuitfulButton(
            key: const Key('story-home-open'),
            label: tr('Your {period}', {'period': offer.facts.label}),
            onPressed: () async {
              await openStory(context, offer.facts);
              if (context.mounted) _seen(offer.key);
            },
          ),
        ],
      ),
    );
  }
}
