// The real weather over Kira: a city the person picks, its forecast from MET
// Norway, and the sky that goes with it.
//
// Off until a city is picked, and nothing is asked of the phone's location.
// What is sent is the picked city's coordinates to two decimals (about a
// kilometre) and the app's name; nothing about the person or their money.
//
// MET Norway's terms (https://api.met.no/doc/TermsOfService): an identifying
// User-Agent, no new request before the answer's Expires time, a conditional
// request after it, nothing fetched while the app isn't in use, and a credit
// on screen (weather/city_sheet.dart; CC BY 4.0). They ask apps with many
// users to go through a server of their own: before a public release,
// [kSkyBase] should point at one.
//
// With no network the hours already fetched are used for as long as they
// last; after that Kira's sea is its usual self.
import 'dart:async';
import 'dart:convert';
import 'dart:io' show HttpDate;
import 'dart:math' as math;

import 'package:http/http.dart' as http;

import '../data/local_store.dart';
import '../kira/kira_paint.dart' show KiraSky, KiraWeather;
import 'cities.dart';

const kSkyBase = 'https://api.met.no/weatherapi/locationforecast/2.0/compact';
const kSkyAgent = 'Duitful/2.0 (https://duitful.app)';
const kSkyKey = 'duitful.kiraSky';

/// Tests put a fake here.
http.Client Function() skyClient = http.Client.new;

/// Whether the weather is offered at all. Off for now: MET Norway's terms
/// say phone apps should not call them directly but go through a server of
/// the app's own, and Duitful has none yet. While it is off no city can be
/// picked, a city picked in an earlier test build asks for nothing and
/// shows nothing, and Kira's sea is its usual self. Turn it on in the same
/// change that points [kSkyBase] at Duitful's own server (and adds the
/// weather to the privacy page). Tests turn it on.
bool skyOffered = false;

/// MET's word for the hour, as Kira's sky.
KiraSky skyOf(String symbol) {
  final s = symbol.split('_').first;
  if (s.contains('thunder')) return KiraSky.storm;
  if (s.contains('snow') || s.contains('sleet')) return KiraSky.snow;
  if (s.contains('rain')) return KiraSky.rain;
  return switch (s) {
    'fog' => KiraSky.fog,
    'cloudy' => KiraSky.cloudy,
    _ => KiraSky.clear, // clearsky, fair, partlycloudy
  };
}

/// Whether the sun is well down at [t] there: the usual short formula, good
/// to a few minutes.
bool nightAt(double lat, double lon, DateTime t) {
  final u = t.toUtc();
  final day = u.difference(DateTime.utc(u.year)).inMinutes / 1440.0; // from 0
  final tilt = -23.44 * math.cos(2 * math.pi * (day + 10) / 365.24);
  final hour = (u.hour + u.minute / 60) + lon / 15 - 12;
  double r(double d) => d * math.pi / 180;
  final up =
      math.sin(r(lat)) * math.sin(r(tilt)) +
      math.cos(r(lat)) * math.cos(r(tilt)) * math.cos(r(hour * 15));
  return math.asin(up) * 180 / math.pi < -5;
}

class KiraSkyWatch {
  KiraSkyWatch(this.store, {required this.clock, required this.onChange});

  final LocalStore store;
  final DateTime Function() clock;
  final void Function() onChange;

  City? _city;
  City? get city => _city;

  /// The start of an hour (seconds) → MET's symbol.
  Map<int, String> _hours = {};
  DateTime? _expires;
  String? _modified;
  bool _busy = false;

  static int _hour(DateTime t) => t.millisecondsSinceEpoch ~/ 3600000 * 3600;

  /// Now's word, or null: no city, or nothing that covers this hour.
  String? get _symbol => _hours[_hour(clock())];

  /// There is a forecast to show.
  bool get known => skyOffered && _city != null && _symbol != null;

  KiraWeather get now {
    final c = _city, s = _symbol;
    if (!skyOffered || c == null || s == null) return KiraWeather.fine;
    return KiraWeather(skyOf(s), night: nightAt(c.lat, c.lon, clock()));
  }

  Future<void> load() async {
    try {
      final j = jsonDecode(await store.get(kSkyKey) ?? 'null');
      if (j is! Map) return;
      _city = City.fromJson(j['city']);
      if (_city == null) return;
      if (j['hours'] case final Map h) {
        _hours = {
          for (final MapEntry(:key, :value) in h.entries)
            if (int.tryParse('$key') case final int t) t: '$value',
        };
      }
      final e = j['expires'];
      _expires = e is String ? DateTime.tryParse(e) : null;
      final m = j['modified'];
      _modified = m is String ? m : null;
    } on FormatException {
      // A damaged file is no forecast.
    }
  }

  Future<void> _keep() async {
    final c = _city;
    if (c == null) return store.remove(kSkyKey);
    await store.set(
      kSkyKey,
      jsonEncode({
        'city': c.toJson(),
        'hours': {for (final e in _hours.entries) '${e.key}': e.value},
        'expires': _expires?.toIso8601String(),
        'modified': _modified,
      }),
    );
  }

  /// A new city, or null to turn the weather off.
  Future<void> pick(City? c) async {
    if (c == null && _city == null) return;
    _city = c;
    _hours = {};
    _expires = null;
    _modified = null;
    onChange();
    await _keep();
    if (c != null) await refresh();
  }

  /// Asks for the forecast when the last one has run out. Called when the
  /// app opens or comes back; never on a timer in the background.
  Future<void> refresh() async {
    final c = _city;
    if (!skyOffered || c == null || _busy) return;
    if (_expires case final e? when clock().isBefore(e)) return;
    _busy = true;
    final client = skyClient();
    try {
      final res = await client
          .get(
            Uri.parse(kSkyBase).replace(
              queryParameters: {
                'lat': c.lat.toStringAsFixed(2),
                'lon': c.lon.toStringAsFixed(2),
              },
            ),
            headers: {
              'User-Agent': kSkyAgent,
              'Accept': 'application/json',
              'If-Modified-Since': ?_modified,
            },
          )
          .timeout(const Duration(seconds: 12));
      if (_city != c) return; // another one was picked meanwhile
      if (res.statusCode == 200 || res.statusCode == 203) {
        _hours = _read(jsonDecode(utf8.decode(res.bodyBytes)));
        _modified = res.headers['last-modified'];
      }
      _expires = _until(res.statusCode, res.headers['expires']);
      await _keep();
      onChange();
    } catch (_) {
      // No network, or an answer that makes no sense: what is there stays.
      // It asks again when the app next opens or comes back, but not within
      // ten minutes (kept in memory only), so a bad line never hammers MET.
      if (_city == c) _expires = clock().add(const Duration(minutes: 10));
    } finally {
      _busy = false;
      client.close();
      // A city picked while this one was still loading asks for its own.
      if (_city != null && _city != c) unawaited(refresh());
    }
  }

  /// Never sooner than ten minutes; an hour after a refusal.
  DateTime _until(int status, String? expires) {
    final now = clock();
    if (status != 200 && status != 203 && status != 304) {
      return now.add(const Duration(hours: 1));
    }
    DateTime? e;
    try {
      e = expires == null ? null : HttpDate.parse(expires);
    } catch (_) {}
    final soon = now.add(const Duration(minutes: 10));
    return e != null && e.isAfter(soon) ? e : soon;
  }

  /// The next two days, an hour at a time.
  static Map<int, String> _read(Object? j) {
    final out = <int, String>{};
    final series = ((j as Map)['properties'] as Map)['timeseries'] as List;
    for (final x in series) {
      if (out.length >= 48) break;
      if (x is! Map) continue;
      final t = DateTime.tryParse('${x['time']}');
      final data = x['data'];
      if (t == null || data is! Map) continue;
      for (final (k, n) in const [('next_1_hours', 1), ('next_6_hours', 6)]) {
        final s = data[k];
        final code = s is Map && s['summary'] is Map
            ? (s['summary'] as Map)['symbol_code']
            : null;
        if (code is! String) continue;
        for (var i = 0; i < n; i++) {
          out.putIfAbsent(_hour(t) + i * 3600, () => code);
        }
        break;
      }
    }
    return out;
  }
}
