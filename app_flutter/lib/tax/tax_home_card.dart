/// Home's quiet tax card for people not tracking yet, and the season
/// check-ins (#tax-intro, renderTaxHome in app/tax.js). Never a modal.
library;

import 'package:material_ui/material_ui.dart';

import '../data/state.dart' hide Json;
import '../i18n.dart';
import '../theme/theme.dart';
import '../theme/tokens.dart';
import '../widgets/bubbles.dart';
import '../widgets/buttons.dart';
import '../widgets/glyphs.dart';
import '../widgets/ledger_card.dart';
import 'tax_view.dart';

class TaxHomeCard extends StatefulWidget {
  const TaxHomeCard({
    super.key,
    required this.state,
    required this.now,
    required this.onChanged,
    required this.onOpen,
    this.region = 'MY',
    this.waiting = false,
  });

  final DuitfulState state;
  final DateTime now;
  final VoidCallback onChanged;

  /// Opens the Tax page.
  final VoidCallback onOpen;
  final String region;

  /// Another ask is on Home (reminders): one ask at a time.
  final bool waiting;

  @override
  State<TaxHomeCard> createState() => _TaxHomeCardState();
}

class _TaxHomeCardState extends State<TaxHomeCard> {
  String? _countedOn;

  void _done(({String kind, int year, String key}) card) {
    taxHomeDone(widget.state.raw, card, widget.now);
    widget.onChanged();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.waiting) return const SizedBox.shrink();
    final st = widget.state.raw;
    final rules = taxRulesFor(st, region: widget.region);
    final card = taxHomeCard(
      rules,
      st,
      widget.now,
      vaultCurrency: widget.state.currency,
    );
    if (card == null) return const SizedBox.shrink();
    final copy = taxHomeCopy(rules, st, card, widget.now);
    // A day on screen counts once; after a few an unanswered intro retires.
    final today = dayIso(widget.now);
    if (card.kind == 'intro' && _countedOn != today) {
      _countedOn = today;
      if (taxHomeSeenToday(st, widget.now)) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) widget.onChanged();
        });
      }
    }
    final c = DuitfulColors.of(context);
    return LedgerCard(
      key: const Key('tax-intro'),
      color: c.classic ? null : c.cardSoft,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              if (!c.classic) ...[
                GlyphBubble(
                  glyph: Glyph.docs,
                  fill: c.card,
                  ink: c.text,
                  size: 36,
                ),
                const SizedBox(width: 10),
              ],
              Expanded(
                child: Semantics(
                  header: true,
                  child: Text(copy.title, style: DuitfulType.title(c)),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(copy.body, style: DuitfulType.label(c, size: 14)),
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                DuitfulButton(
                  key: const Key('tax-intro-go'),
                  label: copy.go,
                  onPressed: () {
                    _done(card);
                    widget.onOpen();
                  },
                ),
                DuitfulButton(
                  key: const Key('tax-intro-no'),
                  label: tr('Not now'),
                  look: ButtonLook.ghost,
                  onPressed: () => _done(card),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
