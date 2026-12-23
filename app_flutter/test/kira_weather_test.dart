// Kira's real weather: finding a city on the phone, asking MET Norway the
// way it asks to be asked, and falling back to the usual sea.
import 'dart:convert';

import 'package:duitful/data/local_store.dart';
import 'package:duitful/data/state.dart';
import 'package:duitful/data/vault.dart';
import 'package:duitful/kira/kira.dart';
import 'package:duitful/kira/kira_paint.dart';
import 'package:duitful/main.dart';
import 'package:duitful/weather/cities.dart';
import 'package:duitful/weather/city_sheet.dart';
import 'package:duitful/weather/kira_sky.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

const kl = City('Kuala Lumpur', 'Malaysia', 3.14, 101.69);

/// Noon in Kuala Lumpur.
final noon = DateTime.utc(2026, 12, 22, 4, 20);

/// MET's shape (locationforecast/2.0/compact), with [codes] an hour each
/// from [from].
String answer(List<String> codes, {DateTime? from}) => jsonEncode({
  'type': 'Feature',
  'properties': {
    'meta': {'updated_at': '2026-12-22T03:30:00Z'},
    'timeseries': [
      for (final (i, c) in codes.indexed)
        {
          'time': (from ?? DateTime.utc(2026, 12, 22, 4))
              .add(Duration(hours: i))
              .toIso8601String(),
          'data': {
            'instant': {
              'details': {'air_temperature': 31.0},
            },
            'next_1_hours': {
              'summary': {'symbol_code': c},
              'details': {'precipitation_amount': 1.2},
            },
          },
        },
    ],
  },
});

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => skyOffered = true);
  tearDown(() {
    skyClient = http.Client.new;
    skyOffered = false;
  });

  group('cities', () {
    test('the list: Malaysia, its neighbours and the world', () async {
      final all = await loadCities();
      expect(all.length, greaterThan(10000));
      for (final (typed, name) in const [
        ('kuala l', 'Kuala Lumpur'),
        ('ipoh', 'Ipoh'),
        ('melaka', 'Malacca'),
        ('penang', 'George Town'),
        ('吉隆坡', 'Kuala Lumpur'),
        ('sao paulo', 'São Paulo'),
        ('zurich', 'Zürich'),
        ('tokyo', 'Tokyo'),
        ('kota kinabalu', 'Kota Kinabalu'),
        ('oslo', 'Oslo'),
      ]) {
        final found = findCities(all, typed);
        expect(found.map((c) => c.name), contains(name), reason: typed);
      }
      expect(findCities(all, 'london, canada').first.country, 'Canada');
      expect(findCities(all, 'zzzz'), isEmpty);
      expect(findCities(all, '  '), isEmpty);
      for (final c in all) {
        expect(c.lat.abs(), lessThanOrEqualTo(90));
        expect(c.lon.abs(), lessThanOrEqualTo(180));
      }
    });
  });

  test("MET's words as skies", () {
    expect(skyOf('clearsky_day'), KiraSky.clear);
    expect(skyOf('partlycloudy_night'), KiraSky.clear);
    expect(skyOf('cloudy'), KiraSky.cloudy);
    expect(skyOf('lightrainshowers_day'), KiraSky.rain);
    expect(skyOf('heavyrainandthunder'), KiraSky.storm);
    expect(skyOf('lightssleetshowersandthunder_day'), KiraSky.storm);
    expect(skyOf('sleet'), KiraSky.snow);
    expect(skyOf('fog'), KiraSky.fog);
    expect(skyOf('something new'), KiraSky.clear);
  });

  test('night and day by the sun', () {
    bool at(double lat, double lon, int h) =>
        nightAt(lat, lon, DateTime.utc(2026, 12, 22, h));
    expect(at(3.14, 101.69, 4), isFalse); // noon in KL
    expect(at(3.14, 101.69, 13), isTrue); // 9 pm
    expect(at(3.14, 101.69, 22), isTrue); // 6 am
    expect(at(3.14, 101.69, 0), isFalse); // 8 am
    expect(at(51.5, -0.1, 12), isFalse); // London, noon
    expect(at(51.5, -0.1, 18), isTrue);
    expect(at(69.6, 18.9, 12), isFalse); // Tromsø: dusk at noon
  });

  group('asking', () {
    late MemoryLocalStore store;
    late DateTime clock;
    late List<http.BaseRequest> asked;
    late http.Response Function(http.Request) reply;
    late int told;
    late KiraSkyWatch sky;

    setUp(() {
      store = MemoryLocalStore();
      clock = noon;
      asked = [];
      told = 0;
      reply = (_) => http.Response(
        answer(['heavyrain', 'cloudy', 'rainandthunder']),
        200,
        headers: {
          'expires': 'Tue, 22 Dec 2026 04:55:10 GMT',
          'last-modified': 'Tue, 22 Dec 2026 04:20:00 GMT',
        },
      );
      skyClient = () => MockClient((r) async {
        asked.add(r);
        return reply(r);
      });
      sky = KiraSkyWatch(store, clock: () => clock, onChange: () => told++);
    });

    test('nothing is asked until a city is picked', () async {
      await sky.load();
      await sky.refresh();
      expect(asked, isEmpty);
      expect(sky.now, KiraWeather.fine);
      expect(kiraWeatherNote(sky), '');
    });

    test('only the city goes, with the app named and no one else', () async {
      await sky.pick(kl);
      final r = asked.single;
      expect(r.url.host, 'api.met.no');
      expect(r.url.queryParameters, {'lat': '3.14', 'lon': '101.69'});
      expect(r.headers['User-Agent'], 'Duitful/2.0 (https://duitful.app)');
      expect(r.headers.values.join(), isNot(contains('@')));
      expect(sky.now, const KiraWeather(KiraSky.rain));
      expect(told, greaterThan(0));
      expect(
        kiraWeatherNote(sky),
        'Kuala Lumpur: Rain. Forecast from MET Norway.',
      );
    });

    test('not again before Expires, then only if it changed', () async {
      await sky.pick(kl);
      clock = noon.add(const Duration(minutes: 30));
      await sky.refresh();
      expect(asked, hasLength(1));
      clock = noon.add(const Duration(minutes: 41));
      reply = (_) => http.Response(
        '',
        304,
        headers: {'expires': 'Tue, 22 Dec 2026 05:40:00 GMT'},
      );
      await sky.refresh();
      expect(asked, hasLength(2));
      expect(
        asked.last.headers['If-Modified-Since'],
        'Tue, 22 Dec 2026 04:20:00 GMT',
      );
      // The next hour's own word, from the same answer.
      expect(sky.now.sky, KiraSky.cloudy);
      clock = noon.add(const Duration(minutes: 60));
      await sky.refresh();
      expect(asked, hasLength(2));
    });

    test('no network: the hours it has, then the usual sea', () async {
      await sky.pick(kl);
      skyClient = () => MockClient((_) async => throw Exception('offline'));
      clock = noon.add(const Duration(hours: 2));
      await sky.refresh();
      expect(sky.now.sky, KiraSky.storm);
      clock = noon.add(const Duration(hours: 3));
      await sky.refresh();
      expect(sky.now, KiraWeather.fine);
      expect(sky.known, isFalse);
    });

    test('a refusal waits an hour; nonsense changes nothing', () async {
      await sky.pick(kl);
      clock = noon.add(const Duration(hours: 1));
      reply = (_) => http.Response('slow down', 429);
      await sky.refresh();
      expect(asked, hasLength(2));
      clock = noon.add(const Duration(minutes: 100));
      await sky.refresh();
      expect(asked, hasLength(2));
      clock = noon.add(const Duration(minutes: 121));
      reply = (_) => http.Response('<html>', 200);
      await sky.refresh();
      expect(asked, hasLength(3));
      expect(sky.now.sky, KiraSky.storm);
    });

    test('a failed try waits ten minutes before the next', () async {
      reply = (_) => throw Exception('offline');
      await sky.pick(kl);
      expect(asked, hasLength(1));
      await sky.refresh();
      expect(asked, hasLength(1));
      clock = clock.add(const Duration(minutes: 11));
      await sky.refresh();
      expect(asked, hasLength(2));
    });

    test(
      'while the weather is not offered, nothing is asked or shown',
      () async {
        await sky.pick(kl);
        expect(sky.known, isTrue);
        final n = asked.length;
        skyOffered = false;
        clock = clock.add(const Duration(days: 1));
        await sky.refresh();
        expect(asked, hasLength(n));
        expect(sky.known, isFalse);
        expect(sky.now, KiraWeather.fine);
      },
    );

    test('kept for the next start, and gone when turned off', () async {
      await sky.pick(kl);
      final next = KiraSkyWatch(store, clock: () => clock, onChange: () {});
      await next.load();
      expect(next.city!.label, 'Kuala Lumpur, Malaysia');
      expect(next.now.sky, KiraSky.rain);
      await next.refresh();
      expect(asked, hasLength(1));
      await next.pick(null);
      expect(store.data.containsKey(kSkyKey), isFalse);
      expect(next.now, KiraWeather.fine);
      store.data[kSkyKey] = '{broken';
      await next.load();
      expect(next.city, isNull);
    });
  });

  testWidgets('picking a city, by typing it', (t) async {
    t.view.physicalSize = const Size(390, 844);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    skyClient = () => MockClient(
      (_) async => http.Response(answer(['heavyrain', 'cloudy']), 200),
    );
    final v = VaultController.unlocked(
      DuitfulState.empty()..raw['guideSeen'] = true,
      clock: () => noon,
    );
    await t.pumpWidget(DuitfulApp(vault: v, now: noon));
    await t.pumpAndSettle();
    final ctx = t.element(find.byType(Scaffold).first);
    showCitySheet(ctx, v.sky);
    await t.runAsync(loadCities);
    await t.pumpAndSettle();
    expect(find.byKey(const Key('city-credit')), findsOneWidget);
    expect(find.byKey(const Key('city-privacy')), findsOneWidget);
    await t.enterText(find.byKey(const Key('city-field')), 'kuala lum');
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('city-Kuala Lumpur-Malaysia')));
    await t.pumpAndSettle();
    expect(v.sky.city!.name, 'Kuala Lumpur');
    expect(
      KiraScope.weatherOf(t.element(find.byType(Scaffold).first)).sky,
      KiraSky.rain,
    );
    expect(t.takeException(), isNull);
  });
}
