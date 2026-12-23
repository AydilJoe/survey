// Kira in the water, on two cards: the Debts tab's (in place of the ring,
// debt_pet_card.dart) and a compact one on Home. Settings → Appearance →
// Kira in the water turns both off and brings the ring back.
//
// The picture never stands alone: its title and line say the same thing in
// words. Sharing stays the pet's slide: percent only, never an amount.
import 'package:material_ui/material_ui.dart';

import '../data/debt_pet.dart';
import '../data/debt_water.dart';
import '../data/state.dart';
import '../dates.dart' show shortMonthYear;
import '../i18n.dart';
import '../kira/kira.dart' show KiraScope;
import '../story/story_page.dart';
import '../theme/theme.dart';
import '../theme/tokens.dart';
import '../widgets/buttons.dart';
import '../widgets/ledger_card.dart';
import 'debt_pet_card.dart' show petShareText, petSlide;
import 'water_scene.dart';

/// "Beach by Mar 2028", the payoff plan's own date; "No beach date yet"
/// while there is none; null when the question doesn't arise.
String? beachText(DebtWaterView v, DateTime now) {
  if (!v.owes || v.mist) return null;
  final n = v.beachIn;
  if (n == null || n < 1) return tr('No beach date yet');
  return tr('Beach by {m}', {
    'm': shortMonthYear(DateTime(now.year, now.month + n - 1)),
  });
}

class DebtWaterCard extends StatelessWidget {
  const DebtWaterCard({super.key, required this.state, required this.now});

  final DuitfulState state;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final c = DuitfulColors.of(context);
    final v = debtWaterView(state, now);
    final pet = debtPetView(state.raw, dayIso(now));
    final beach = beachText(v, now);
    return LedgerCard(
      key: const Key('debt-water'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            v.title,
            key: const Key('debt-water-title'),
            style: DuitfulType.title(c).copyWith(fontSize: 17),
          ),
          if (pet != null)
            Text(
              [
                tr('Level {n} of {max} · {pct}% cleared', {
                  'n': pet.level + 1,
                  'max': kPetLevels.length,
                  'pct': pet.pct,
                }),
                ?beach,
              ].join(' · '),
              key: const Key('debt-water-level'),
              style: DuitfulType.label(c, size: 13),
            ),
          const SizedBox(height: DuitfulSpace.s8),
          WaterScene(view: v),
          const WeatherNote(),
          const SizedBox(height: DuitfulSpace.s12),
          Text(
            v.line,
            key: const Key('debt-water-line'),
            style: DuitfulType.body(c, size: 14.5),
          ),
          if (pet != null && pet.news && v.owes)
            Padding(
              padding: const EdgeInsets.only(top: DuitfulSpace.s4),
              child: Text(
                pet.line,
                key: const Key('debt-water-news'),
                style: DuitfulType.body(c, size: 14.5),
              ),
            ),
          if (v.owes && !v.mist)
            Padding(
              padding: const EdgeInsets.only(top: DuitfulSpace.s8),
              child: Text(
                tr(
                  'Water: money left each month. Current: your payments against {what}. Beach: debt cleared.',
                  {'what': v.charge},
                ),
                key: const Key('debt-water-key'),
                style: DuitfulType.label(c, size: 12.5),
              ),
            ),
          if (pet != null && pet.pct > 0) ...[
            const SizedBox(height: DuitfulSpace.s8),
            Align(
              alignment: Alignment.centerLeft,
              child: DuitfulButton(
                key: const Key('debt-water-share'),
                label: tr("Share Kira's progress"),
                look: ButtonLook.ghost,
                onPressed: () => openStorySlides(
                  context,
                  [petSlide(pet)],
                  shareText: petShareText(pet),
                  first: 2,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Which city's sky it is and whose forecast, while one is picked.
class WeatherNote extends StatelessWidget {
  const WeatherNote({super.key});

  @override
  Widget build(BuildContext context) {
    final note = KiraScope.weatherNoteOf(context);
    if (note.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: DuitfulSpace.s4),
      child: Text(
        note,
        key: const Key('kira-weather-note'),
        style: DuitfulType.label(DuitfulColors.of(context), size: 12.5),
      ),
    );
  }
}

/// Home's, compact: the picture and what it says, across the top of the
/// "Left to pay" card (home/month_due_card.dart).
class HomeWater extends StatelessWidget {
  const HomeWater({super.key, required this.state, required this.now});

  final DuitfulState state;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final c = DuitfulColors.of(context);
    final v = debtWaterView(state, now);
    return Padding(
      key: const Key('home-water'),
      padding: const EdgeInsets.only(bottom: DuitfulSpace.s12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          WaterScene(view: v, height: 128),
          const WeatherNote(),
          const SizedBox(height: DuitfulSpace.s8),
          Text(
            v.title,
            key: const Key('home-water-title'),
            style: DuitfulType.title(c).copyWith(fontSize: 16),
          ),
          Text(
            v.line,
            key: const Key('home-water-line'),
            style: DuitfulType.label(c, size: 13),
          ),
        ],
      ),
    );
  }
}
