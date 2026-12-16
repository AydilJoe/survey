// The season's greeting on Home (renderKiraGreet in app/kira.js): one line,
// once per season per device — shown the first day it comes up and kept
// that day until dismissed, then never again for that season.
import 'package:material_ui/material_ui.dart';

import '../i18n.dart';
import '../theme/theme.dart';
import '../theme/tokens.dart';
import '../widgets/ledger_card.dart';
import 'kira.dart';
import 'kira_seasons.dart';

String _greeting(String id) => switch (id) {
  'newyear' => tr('Happy New Year'),
  'thaipusam' => tr('Happy Thaipusam'),
  'cny' => tr('Happy Chinese New Year'),
  'ramadan' => tr('Salam Ramadan'),
  'raya' => tr('Selamat Hari Raya Aidilfitri, Maaf Zahir Batin'),
  'labour' => tr('Happy Labour Day'),
  'wesak' => tr('Happy Wesak Day'),
  'kaamatan' => tr('Kotobian Tadau Tagazo do Kaamatan'),
  'gawai' => tr('Selamat Hari Gawai, Gayu Guru Gerai Nyamai'),
  'agong' => tr('Daulat Tuanku'),
  'haji' => tr('Selamat Hari Raya Aidiladha'),
  'muharram' => tr('Salam Maal Hijrah'),
  'merdeka' => tr('Happy Merdeka'),
  'malaysia_day' => tr('Happy Malaysia Day'),
  'maulid' => tr('Salam Maulidur Rasul'),
  'deepavali' => tr('Happy Deepavali'),
  'christmas' => tr('Merry Christmas'),
  _ => '',
};

String _holidayName(String id) => switch (id) {
  'newyear' => tr("New Year's Day"),
  'thaipusam' => tr('Thaipusam'),
  'cny' => tr('Chinese New Year'),
  'nuzul' => tr('Nuzul Al-Quran'),
  'raya' => tr('Hari Raya Aidilfitri'),
  'labour' => tr('Labour Day'),
  'wesak' => tr('Wesak Day'),
  'kaamatan' => tr('Kaamatan'),
  'gawai' => tr('Gawai'),
  'agong' => tr("Agong's Birthday"),
  'haji' => tr('Hari Raya Aidiladha'),
  'muharram' => tr('Awal Muharram'),
  'merdeka' => tr('Merdeka Day'),
  'malaysia_day' => tr('Malaysia Day'),
  'maulid' => tr('Maulidur Rasul'),
  'deepavali' => tr('Deepavali'),
  'christmas' => tr('Christmas'),
  _ => '',
};

/// kiraGreetText.
String kiraGreetText(KiraSeason s) {
  if (s.id == 'shared') {
    final names = s.names.map(_holidayName).where((n) => n.isNotEmpty);
    return tr('Happy holidays: {names}', {'names': names.join(' · ')});
  }
  return s.names.map(_greeting).where((n) => n.isNotEmpty).join(' · ');
}

/// `#kira-greet`: Kira in her outfit and the season's words, with ✕.
class KiraGreetCard extends StatelessWidget {
  const KiraGreetCard({
    super.key,
    required this.season,
    required this.onDismiss,
    this.showKira = true,
  });

  final KiraSeason season;
  final VoidCallback onDismiss;

  /// One Kira on Home: false while another Kira is on screen.
  final bool showKira;

  @override
  Widget build(BuildContext context) {
    final c = DuitfulColors.of(context);
    return LedgerCard(
      key: const Key('kira-greet'),
      child: Row(
        children: [
          if (showKira) ...[
            Kira(mood: 'happy', width: 46, moment: true, season: season),
            const SizedBox(width: 10),
          ],
          Expanded(
            child: Text(
              kiraGreetText(season),
              key: const Key('kira-greet-text'),
              style: DuitfulType.body(
                c,
                size: 15.2,
              ).copyWith(fontWeight: FontWeight.w600, height: 1.35),
            ),
          ),
          IconButton(
            key: const Key('kira-greet-close'),
            tooltip: tr('Dismiss'),
            onPressed: onDismiss,
            icon: Icon(Icons.close_rounded, size: 20, color: c.muted),
          ),
        ],
      ),
    );
  }
}
