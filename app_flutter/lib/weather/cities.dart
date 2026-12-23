// The cities Kira's weather can be picked from: a list inside the app
// (assets/weather/cities.txt, from GeoNames, CC BY 4.0, made by
// tool/kira/gen_cities.py), so what someone types never leaves the phone.
import 'package:flutter/services.dart';

class City {
  const City(this.name, this.country, this.lat, this.lon, [this.words = '']);

  final String name;

  /// The country's name.
  final String country;
  final double lat, lon;

  /// Other names to find it by (Melaka, 吉隆坡).
  final String words;

  String get label => '$name, $country';

  Map<String, Object> toJson() => {
    'name': name,
    'country': country,
    'lat': lat,
    'lon': lon,
  };

  static City? fromJson(Object? j) {
    if (j is! Map) return null;
    final (n, c, a, o) = (j['name'], j['country'], j['lat'], j['lon']);
    return n is String && c is String && a is num && o is num
        ? City(n, c, a.toDouble(), o.toDouble())
        : null;
  }
}

List<City>? _all;

Future<List<City>> loadCities() async =>
    _all ??= parseCities(await rootBundle.loadString('assets/weather/cities.txt'));

/// The biggest first.
List<City> parseCities(String text) {
  final lines = text.split('\n');
  final countries = {
    for (final p in lines.first.split('\t'))
      p.substring(0, 2): p.substring(3),
  };
  final out = <City>[];
  for (final l in lines.skip(1)) {
    final f = l.split('\t');
    if (f.length < 4) continue;
    out.add(
      City(
        f[0],
        countries[f[1]] ?? f[1],
        double.parse(f[2]),
        double.parse(f[3]),
        f.length > 4 ? f[4] : '',
      ),
    );
  }
  return out;
}

const _plain = {
  'à': 'a', 'á': 'a', 'â': 'a', 'ã': 'a', 'ä': 'a', 'å': 'a', 'ā': 'a', //
  'ă': 'a', 'ą': 'a', 'ç': 'c', 'ć': 'c', 'č': 'c', 'ď': 'd', 'đ': 'd',
  'è': 'e', 'é': 'e', 'ê': 'e', 'ë': 'e', 'ē': 'e', 'ė': 'e', 'ę': 'e',
  'ě': 'e', 'ğ': 'g', 'ì': 'i', 'í': 'i', 'î': 'i', 'ï': 'i', 'ī': 'i',
  'ı': 'i', 'ł': 'l', 'ñ': 'n', 'ń': 'n', 'ň': 'n', 'ò': 'o', 'ó': 'o',
  'ô': 'o', 'õ': 'o', 'ö': 'o', 'ø': 'o', 'ō': 'o', 'ő': 'o', 'ř': 'r',
  'ś': 's', 'š': 's', 'ş': 's', 'ș': 's', 'ţ': 't', 'ț': 't', 'ť': 't',
  'ù': 'u', 'ú': 'u', 'û': 'u', 'ü': 'u', 'ū': 'u', 'ů': 'u', 'ű': 'u',
  'ý': 'y', 'ź': 'z', 'ż': 'z', 'ž': 'z', '‘': '', '’': '', "'": '',
};

String plainName(String s) {
  final b = StringBuffer();
  for (final ch in s.toLowerCase().split('')) {
    b.write(_plain[ch] ?? ch);
  }
  return b.toString().trim();
}

/// Up to [max] cities for what was typed: names that start with it first,
/// then other names, then anywhere in the name. "kuala, malaysia" narrows by
/// country.
List<City> findCities(List<City> all, String typed, {int max = 30}) {
  final parts = plainName(typed).split(',');
  final q = parts.first.trim();
  final land = parts.length > 1 ? parts.last.trim() : '';
  if (q.isEmpty) return const [];
  final first = <City>[], second = <City>[], third = <City>[];
  for (final c in all) {
    if (first.length >= max) break;
    final name = plainName(c.name);
    if (land.isNotEmpty &&
        !plainName(c.country).startsWith(land) &&
        !name.endsWith(land)) {
      continue;
    }
    if (name.startsWith(q)) {
      first.add(c);
    } else if (c.words.isNotEmpty &&
        plainName(c.words).split(' ').any((w) => w.startsWith(q))) {
      second.add(c);
    } else if (q.length > 2 && name.contains(q)) {
      third.add(c);
    }
  }
  return [...first, ...second, ...third].take(max).toList();
}
