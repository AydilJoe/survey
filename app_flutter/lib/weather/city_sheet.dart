// Picking the city Kira's weather comes from, with what is sent and whose
// forecast it is. No location permission: the city is typed.
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../add/sheet_parts.dart';
import '../i18n.dart';
import '../kira/kira_paint.dart' show KiraSky;
import '../theme/theme.dart';
import '../theme/tokens.dart';
import '../widgets/buttons.dart';
import 'cities.dart';
import 'kira_sky.dart';

String skyWord(KiraSky s, {required bool night}) => switch (s) {
  KiraSky.clear => night ? tr('Clear night') : tr('Clear skies'),
  KiraSky.cloudy => tr('Cloudy'),
  KiraSky.rain => tr('Rain'),
  KiraSky.storm => tr('Thunderstorm'),
  KiraSky.fog => tr('Fog'),
  KiraSky.snow => tr('Snow'),
};

/// "Kuala Lumpur: Rain. Forecast from MET Norway." under Kira's picture.
String kiraWeatherNote(KiraSkyWatch sky) {
  if (!sky.known) return '';
  final now = sky.now;
  return tr('{city}: {sky}. Forecast from MET Norway.', {
    'city': sky.city!.name,
    'sky': skyWord(now.sky, night: now.night),
  });
}

Future<void> showCitySheet(BuildContext context, KiraSkyWatch sky) =>
    showDuitfulSheet<void>(context, (_) => CitySheet(sky: sky));

class CitySheet extends StatefulWidget {
  const CitySheet({super.key, required this.sky});

  final KiraSkyWatch sky;

  @override
  State<CitySheet> createState() => _CitySheetState();
}

class _CitySheetState extends State<CitySheet> {
  final _typed = TextEditingController();
  List<City> _all = const [];
  List<City> _found = const [];

  @override
  void initState() {
    super.initState();
    loadCities().then((c) {
      if (!mounted) return;
      _all = c;
      _look();
    });
    _typed.addListener(_look);
  }

  @override
  void dispose() {
    _typed.dispose();
    super.dispose();
  }

  void _look() => setState(() => _found = findCities(_all, _typed.text));

  Future<void> _pick(City? c) async {
    Navigator.of(context).pop();
    await widget.sky.pick(c);
  }

  static Future<void> _open(String url) async {
    try {
      await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final c = DuitfulColors.of(context);
    final city = widget.sky.city;
    final none = _typed.text.trim().length > 1 && _found.isEmpty;
    return SheetFrame(
      key: const Key('city-sheet'),
      title: tr("Kira's weather"),
      closeKey: const Key('city-close'),
      children: [
        Text(
          city == null
              ? tr('Pick a city and Kira gets its sun, rain or storm.')
              : tr("Kira is under {city}'s sky.", {'city': city.label}),
          key: const Key('city-now'),
          style: DuitfulType.body(c, size: 15),
        ),
        const SizedBox(height: DuitfulSpace.s12),
        TextField(
          key: const Key('city-field'),
          controller: _typed,
          autocorrect: false,
          textInputAction: TextInputAction.search,
          decoration: InputDecoration(
            labelText: tr('City'),
            hintText: 'Kuala Lumpur',
          ),
        ),
        if (none)
          Padding(
            padding: const EdgeInsets.only(top: DuitfulSpace.s12),
            child: Text(
              tr('No city by that name. Try a bigger one nearby.'),
              key: const Key('city-none'),
              style: DuitfulType.label(c, size: 14),
            ),
          ),
        for (final x in _found.take(12))
          Material(
            type: MaterialType.transparency,
            child: ListTile(
              key: Key('city-${x.name}-${x.country}'),
              contentPadding: EdgeInsets.zero,
              visualDensity: VisualDensity.compact,
              title: Text(x.name, style: DuitfulType.body(c, size: 15.5)),
              subtitle: Text(
                x.country,
                style: DuitfulType.label(c, size: 13),
              ),
              onTap: () => _pick(x),
            ),
          ),
        if (city != null && _found.isEmpty && !none) ...[
          const SizedBox(height: DuitfulSpace.s12),
          DuitfulButton(
            key: const Key('city-off'),
            label: tr('Turn the weather off'),
            look: ButtonLook.ghost,
            onPressed: () => _pick(null),
          ),
        ],
        const SizedBox(height: DuitfulSpace.s16),
        Text(
          tr(
            "Duitful asks MET Norway for the city's forecast when you open the app. Only the city is sent: never where you are, and nothing about your money.",
          ),
          key: const Key('city-privacy'),
          style: DuitfulType.label(c, size: 13),
        ),
        const SizedBox(height: DuitfulSpace.s8),
        Text(
          tr(
            "Forecasts by MET Norway and city names by GeoNames, both under CC BY 4.0. Kira's sky is drawn from them.",
          ),
          key: const Key('city-credit'),
          style: DuitfulType.label(c, size: 13),
        ),
        Wrap(
          children: [
            for (final (name, url) in const [
              ('MET Norway', 'https://api.met.no/'),
              ('GeoNames', 'https://www.geonames.org/'),
              ('CC BY 4.0', 'https://creativecommons.org/licenses/by/4.0/'),
            ])
              TextButton(
                onPressed: () => _open(url),
                style: TextButton.styleFrom(
                  foregroundColor: c.brandInk,
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                ),
                child: Text(
                  name,
                  style: DuitfulType.label(c, size: 13, color: c.brandInk),
                ),
              ),
          ],
        ),
      ],
    );
  }
}
