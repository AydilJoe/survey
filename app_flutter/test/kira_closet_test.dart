// Kira's closet: what is earned, that nothing is lost, what leaves the
// vault, and the screens. Made-up figures only.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:duitful/capture/capture_channel.dart';
import 'package:duitful/data/csv.dart';
import 'package:duitful/data/kira_pet.dart';
import 'package:duitful/data/local_store.dart';
import 'package:duitful/data/state.dart';
import 'package:duitful/data/vault.dart';
import 'package:duitful/debts/water_scene.dart';
import 'package:duitful/kira/closet_page.dart';
import 'package:duitful/kira/kira.dart';
import 'package:duitful/kira/kira_look.dart';
import 'package:duitful/kira/kira_paint.dart';
import 'package:duitful/kira/kira_wear.g.dart';
import 'package:duitful/main.dart';
import 'package:duitful/story/story_page.dart' show storySharer, storyTempDir;
import 'package:duitful/theme/theme.dart';
import 'package:duitful/theme/tokens.dart';
import 'package:duitful/widget/boat_widget.dart';
import 'package:duitful/widget/notice_kira.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'debt_water_test.dart' show see, vault;

final now = DateTime(2026, 12, 11, 12);
const today = '2026-12-11';

Json state([Json over = const {}]) => {...emptyStateJson(), ...over};

/// [n] days in a row up to today with something logged.
List<Json> spends(int n, {int step = 1}) => [
  for (var i = 0; i < n; i++)
    {
      'id': 'e$i',
      'kind': 'expense',
      'amount': 5,
      'category': 'Food',
      'date': dayIso(now.subtract(Duration(days: i * step))),
    },
];

Set<String> earned(Json st, {bool backup = false}) {
  checkKiraPet(st, today, backup: backup);
  return KiraPet.of(st).got.keys.toSet();
}

/// Every character in everything it brings, and each thing on its own.
Iterable<KiraLook> everyLook() sync* {
  for (final c in kiraCharacters()) {
    yield c.look;
  }
  for (final id in kKiraItemIds) {
    yield KiraLook(wear: {kiraSlotOf(id)!: id});
  }
}

class FakeNotice extends NoCaptureKit {
  final sent = <Uint8List?>[];
  @override
  bool get available => true;
  @override
  Future<void> setKira(Uint8List? png) async => sent.add(png);
}

void main() {
  tearDown(() {
    captureKit = const NoCaptureKit();
    kiraClosetNews = false;
  });

  group('what is there', () {
    test('six characters and about 45 things, all drawn', () {
      expect(kiraCharacters(), hasLength(6));
      final things = kiraThings();
      expect(things.length, greaterThanOrEqualTo(45));
      expect(things.map((t) => t.id).toSet(), kKiraItemIds.toSet());
      for (final t in things) {
        final drawn =
            kKiraWear[t.id] ??
            kKiraBits[t.id] ??
            kKiraHulls[t.id.replaceFirst('hull-', '')] ??
            (t.slot == 'fx' ? t : null);
        expect(drawn, isNotNull, reason: t.id);
        expect(t.how, isNotEmpty, reason: t.id);
      }
      for (final c in kiraCharacters()) {
        for (final MapEntry(key: slot, value: id) in c.set.entries) {
          expect(kiraSlotOf(id), slot, reason: '${c.id} $id');
        }
      }
    });

    test('every slot has something in it', () {
      for (final s in kKiraSlots) {
        expect(kiraThings().any((t) => t.slot == s), isTrue, reason: s);
      }
    });
  });

  group('earning', () {
    test('an empty vault has earned nothing, and is not told so', () {
      final st = state();
      final r = checkKiraPet(st, today);
      expect(r.first, isTrue);
      expect(r.fresh, isEmpty);
      expect(KiraPet.of(st).got, isEmpty);
    });

    test('the first look takes in the past in one go, without dates', () {
      final st = state({'dailyExpenses': spends(31)});
      final r = checkKiraPet(st, today);
      expect(r.first, isTrue);
      expect(r.fresh, containsAll(['cast-gamer', 'cast-kopitiam', 'scarf']));
      final pet = KiraPet.of(st);
      expect(pet.owns('controller'), isTrue);
      expect(pet.owns('handheld'), isTrue);
      expect(pet.owns('kopi'), isTrue);
      expect(pet.got.values.toSet(), {''});
      // And nothing the second time.
      final again = checkKiraPet(st, today);
      expect(again.changed, isFalse);
      expect(again.fresh, isEmpty);
    });

    test('counting check-ins: a streak is never the only way', () {
      // Every other day: no streak at all.
      Json days(int n) => state({'dailyExpenses': spends(n, step: 2)});
      expect(earned(days(9)), isNot(contains('scarf')));
      expect(earned(days(10)), contains('scarf'));
      expect(earned(days(25)), contains('shades'));
      expect(earned(days(45)), contains('lantern'));
      expect(earned(days(150)), contains('cape'));
      expect(earned(days(14)), isNot(contains('cast-gamer')));
      expect(earned(days(15)), contains('cast-gamer'));
    });

    test('money wins, with debts and with none', () {
      Json goal(num have, num want, [String id = 'g']) => {
        'id': id,
        'name': 'Trip',
        'target': want,
        'current': have,
      };
      final saver = state({
        'savings': [goal(500, 500)],
      });
      final got = earned(saver);
      expect(got, containsAll(['chest', 'gull', 'fx-fireworks']));
      expect(got, isNot(contains('cast-captain')));
      expect(
        earned(
          state({
            'savings': [goal(500, 500), goal(600, 600, 'h')],
          }),
        ),
        containsAll(['cast-captain', 'coat', 'sail', 'anchor']),
      );
      expect(
        earned(
          state({
            'savings': [
              for (var i = 0; i < 5; i++) goal(10, 10, 'g$i'),
            ],
          }),
        ),
        containsAll(['hut', 'cast-zoo', 'tapir']),
      );
      // Paying a debt off.
      final paid = state({
        'debts': [
          {'id': 'd', 'name': 'Card', 'balance': 0},
        ],
        'dailyExpenses': [
          {
            'id': 'p',
            'kind': 'debt',
            'debtId': 'd',
            'amount': 1200,
            'date': '2026-11-01',
          },
        ],
      });
      expect(
        earned(paid),
        containsAll(['cast-captain', 'crown', 'hut', 'anchor', 'fx-fireworks']),
      );
      // A debt that was never paid on earns nothing by being at zero.
      expect(
        earned(
          state({
            'debts': [
              {'id': 'd', 'name': 'Card', 'balance': 0},
            ],
          }),
        ),
        isEmpty,
      );
    });

    test('six months of bills saved is a crown too', () {
      Json with_(num saved) => state({
        'expenses': [
          {'id': 'b', 'name': 'Rent', 'amount': 1000, 'month': '2026-12'},
        ],
        'savings': [
          {'id': 'g', 'name': 'Rainy day', 'target': 9000, 'current': saved},
        ],
      });
      expect(earned(with_(5999)), isNot(contains('crown')));
      expect(earned(with_(6000)), contains('crown'));
    });

    test('a no-spend weekend, four Sundays, voice, backup, a name', () {
      expect(
        earned(
          state({
            'streak': {
              'enabled': true,
              'noSpendDates': ['2026-12-05', '2026-12-06'],
            },
          }),
        ),
        contains('ice'),
      );
      expect(
        earned(
          state({
            'streak': {
              'enabled': true,
              'noSpendDates': ['2026-12-06', '2026-12-07'],
            },
          }),
        ),
        isNot(contains('ice')),
      );
      expect(
        earned(
          state({
            'dailyExpenses': [
              for (final d in ['11-15', '11-22', '11-29', '12-06'])
                {'id': d, 'kind': 'expense', 'amount': 1, 'date': '2026-$d'},
            ],
          }),
        ),
        contains('robe'),
      );
      expect(
        earned(
          state({
            'kiraStats': {'voiceLogged': 1},
          }),
        ),
        contains('mic'),
      );
      expect(earned(state()), isNot(contains('buoyring')));
      expect(earned(state(), backup: true), contains('buoyring'));
      expect(
        earned(
          state({
            'kiraPet': {'name': 'Ciki'},
          }),
        ),
        contains('pennant'),
      );
      expect(
        earned(
          state({
            'kiraPet': {'card': true},
          }),
        ),
        containsAll(['cast-influencer', 'ring', 'selfie']),
      );
    });

    test('nothing is ever taken away', () {
      final st = state({'dailyExpenses': spends(31)});
      final had = earned(st);
      st['dailyExpenses'] = <Json>[];
      st['streak'] = {'enabled': false};
      expect(earned(st), had);
    });

    test('something new is dated and told once', () {
      final st = state({'dailyExpenses': spends(9, step: 2)});
      checkKiraPet(st, today);
      st['dailyExpenses'] = spends(10, step: 2);
      final r = checkKiraPet(st, today);
      expect(r.fresh, ['scarf']);
      expect(KiraPet.of(st).got['scarf'], today);
      expect(KiraPet.of(st).fresh, contains('scarf'));
      expect(checkKiraPet(st, today).fresh, isEmpty);
    });
  });

  group('keeping it', () {
    test('a CSV brings the closet back', () {
      final st = DuitfulState.empty().raw;
      st['kiraPet'] = const KiraPet(
        name: 'Ciki, "the" receipt',
        look: KiraLook(cast: 'gamer', wear: {'head': 'headset'}),
        got: {'headset': '2026-12-01', 'cast-gamer': ''},
      ).toJson();
      final back = KiraPet.of(fromCsv(toCsv(st)).state);
      expect(back.name, 'Ciki, "the" rece');
      expect(back.look.cast, 'gamer');
      expect(back.look['head'], 'headset');
      expect(back.got, {'headset': '2026-12-01', 'cast-gamer': ''});
    });

    test('what it does not know is left out', () {
      final pet = KiraPet.fromJson({
        'cast': 'pirate',
        'wear': {'head': 'scarf', 'neck': 'scarf', 'eyes': 7, 'tail': 'x'},
        'name': '  A  very long name for a small receipt ',
        'got': {'scarf': '2026-12-01', 'jetpack': '2026-12-01', 'cape': 3},
        'fresh': ['scarf', 'jetpack', 4],
      });
      expect(pet.look, const KiraLook(wear: {'neck': 'scarf'}));
      expect(pet.name.length, lessThanOrEqualTo(kKiraNameMax));
      expect(pet.got, {'scarf': '2026-12-01'});
      expect(pet.fresh, ['scarf']);
      expect(KiraLook.parse('not json'), KiraLook.plain);
    });

    test('outside the vault: only the names of drawings', () async {
      final store = MemoryLocalStore();
      final v = VaultController(store: store);
      await v.setKiraLook(kiraCharacters()[1].look);
      final kept = store.data[kKiraLookKey]!;
      expect((jsonDecode(kept) as Map).keys, ['cast', 'wear']);
      for (final id in ((jsonDecode(kept) as Map)['wear'] as Map).values) {
        expect(kKiraItemIds, contains(id));
      }
      final again = VaultController(store: store);
      await again.loadTheme();
      expect(again.kiraLook, kiraCharacters()[1].look);
      await again.setKiraOutside(false);
      expect(again.kiraLookOutside, KiraLook.plain);
      await again.setKiraLook(KiraLook.plain);
      expect(store.data.containsKey(kKiraLookKey), isFalse);
    });
  });

  group('drawing', () {
    final c = DuitfulColors.light;

    test('plain Kira is drawn exactly as before', () {
      for (final m in kKiraMoodNames) {
        expect(
          kiraSvgString(m, c: c, dark: false, look: KiraLook.plain),
          kiraSvgString(m, c: c, dark: false),
        );
      }
    });

    test('every look in every mood makes a picture', () async {
      for (final look in everyLook()) {
        for (final m in kKiraMoodNames) {
          for (final boat in [false, true]) {
            final svg = kiraSvgString(
              m,
              c: c,
              dark: false,
              ai: true,
              look: look,
              boat: boat,
            );
            expect(svg, isNot(contains('class=')), reason: '$m $look');
            expect(svg, isNot(contains('NaN')));
            final p = await vg.loadPicture(SvgStringLoader(svg), null);
            p.picture.dispose();
          }
        }
      }
    });

    test('small Kiras keep what shows at that size', () {
      const all = KiraLook(
        wear: {
          'head': 'crown',
          'outfit': 'robe',
          'hand': 'mug',
          'back': 'cape',
          'hull': 'hull-navy',
        },
      );
      expect(all.at(kiraRoomFor(26)).wear.keys, ['head']);
      expect(all.at(kiraRoomFor(44)).wear.keys, ['head', 'outfit']);
      expect(all.at(kiraRoomFor(72)), all);
    });

    test('a hat never leaves the boat picture, however high the water', () {
      for (final look in everyLook()) {
        for (final v in [
          see(vault()),
          see(vault(bills: 3700)),
          see(vault(apr: 24, min: 150)),
        ]) {
          final k = waterKiraFit(v, look);
          expect(k, inInclusiveRange(0.8, 1.35));
        }
      }
    });

    test('effects stand still at zero and stay in the picture', () {
      for (final fx in kKiraItemIds.where((x) => x.startsWith('fx-'))) {
        for (final sky in KiraSky.values) {
          for (final t in [0.0, 1.7, 40.0]) {
            final air = kiraAir(
              KiraLook(wear: {'fx': fx}),
              clock: t,
              weather: KiraWeather(sky, night: t > 1),
            );
            for (final m in [...air.behind, ...air.front]) {
              expect(kKiraBits, contains(m.bit));
              expect(m.alpha, inInclusiveRange(0, 1.0001), reason: '$fx $sky');
              expect(m.x, inInclusiveRange(-0.2, 1.2));
            }
          }
        }
      }
    });
  });

  group('outside the app', () {
    test('the widget is told shapes and colours, never why', () {
      for (final look in everyLook()) {
        final s = vault();
        final text = jsonEncode(boatPicture(s, see(s), now, look: look));
        expect(text, isNot(contains('RM')));
        expect(text, isNot(contains('got')));
        expect(text, isNot(contains(look.cast == 'kira' ? '@' : look.cast)));
        // Small enough for the phone's own store.
        expect(text.length, lessThan(60000), reason: '$look');
      }
      final s = vault();
      expect(boatPicture(s, see(s), now).containsKey('dress'), isFalse);
    });

    test('the notification gets a picture, and loses it again', () async {
      final kit = captureKit = FakeNotice();
      final notice = NoticeKira();
      await notice.sync(KiraLook.plain);
      expect(kit.sent, [null]);
      await notice.sync(const KiraLook(wear: {'head': 'crown'}));
      expect(kit.sent.last!.take(4), [0x89, 0x50, 0x4E, 0x47]);
      await notice.sync(const KiraLook(wear: {'head': 'crown'}));
      expect(kit.sent, hasLength(2));
      // A new boat only is nothing to show there.
      await notice.sync(const KiraLook(wear: {'hull': 'hull-navy'}));
      expect(kit.sent.last, isNull);
    });
  });

  group('the screens', () {
    Future<VaultController> open(
      WidgetTester t, {
      Json over = const {},
      Size size = const Size(390, 844),
      ClosetTab tab = ClosetTab.cast,
      double text = 1,
    }) async {
      t.view.physicalSize = size;
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final v = VaultController.unlocked(DuitfulState(state(over)));
      await t.pumpWidget(
        MaterialApp(
          key: UniqueKey(),
          theme: buildDuitfulTheme(Brightness.light),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(text)),
            child: child!,
          ),
          home: KiraClosetPage(
            vault: v,
            now: () => now,
            onChanged: () {},
            tab: tab,
          ),
        ),
      );
      await t.pumpAndSettle();
      return v;
    }

    testWidgets('a character that is there goes on; a locked one says how', (
      t,
    ) async {
      final v = await open(t, over: {'dailyExpenses': spends(16)});
      expect(find.text('Gamer Kira'), findsOneWidget);
      await t.tap(find.byKey(const Key('closet-cast-gamer')));
      await t.pumpAndSettle();
      expect(v.kiraLook.cast, 'gamer');
      expect(v.kiraLook['hand'], 'controller');
      expect(KiraPet.of(v.state.raw).look, v.kiraLook);
      await t.tap(
        find.byKey(const Key('closet-cast-kopitiam')),
        warnIfMissed: false,
      );
      await t.pumpAndSettle();
      expect(v.kiraLook.cast, 'gamer');
      expect(find.textContaining('(16 of 30)'), findsOneWidget);
    });

    testWidgets('dressing up: on, off, asked about, everything off', (t) async {
      final v = await open(
        t,
        over: {'dailyExpenses': spends(16)},
        tab: ClosetTab.dress,
      );
      Future<void> tap(String key) async {
        await t.ensureVisible(find.byKey(Key(key)));
        await t.pumpAndSettle();
        await t.tap(find.byKey(Key(key)));
        await t.pumpAndSettle();
      }

      await tap('closet-slot-neck');
      await tap('closet-thing-scarf');
      expect(v.kiraLook['neck'], 'scarf');
      await tap('closet-thing-towel');
      expect(v.kiraLook['neck'], 'scarf');
      expect(find.textContaining('Comes with Kopitiam Kira'), findsOneWidget);
      await tap('closet-none');
      expect(v.kiraLook['neck'], isNull);
      await tap('closet-thing-scarf');
      await tap('closet-off');
      expect(v.kiraLook.isPlain, isTrue);
      await tap('closet-surprise');
      for (final id in v.kiraLook.wear.values) {
        expect(KiraPet.of(v.state.raw).owns(id), isTrue);
      }
    });

    testWidgets('a name earns the flag, there and then', (t) async {
      final v = await open(t);
      await t.tap(find.byKey(const Key('closet-rename')));
      await t.pumpAndSettle();
      await t.enterText(find.byKey(const Key('closet-name-field')), ' Ciki ');
      await t.tap(find.byKey(const Key('closet-name-save')));
      await t.pumpAndSettle();
      expect(KiraPet.of(v.state.raw).name, 'Ciki');
      expect(find.text('Ciki'), findsOneWidget);
      expect(find.text('New: Heart flag'), findsOneWidget);
    });

    testWidgets('the card is shared and brings Influencer Kira', (t) async {
      final dir = Directory.systemTemp.createTempSync('kira');
      addTearDown(() => dir.deleteSync(recursive: true));
      final (sharer, temp) = (storySharer, storyTempDir);
      addTearDown(() {
        storySharer = sharer;
        storyTempDir = temp;
      });
      String? path, words;
      storyTempDir = () async => dir;
      storySharer = (p, t) async {
        path = p;
        words = t;
      };
      final v = await open(t, tab: ClosetTab.card);
      await t.ensureVisible(find.byKey(const Key('closet-share')));
      await t.pumpAndSettle();
      await t.runAsync(() async {
        await t.tap(find.byKey(const Key('closet-share')));
        await t.pump();
        for (var i = 0; i < 50 && path == null; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 50));
          await t.pump();
        }
      });
      await t.pumpAndSettle();
      expect(File(path!).lengthSync(), greaterThan(5000));
      expect(words, isNot(contains('RM')));
      expect(KiraPet.of(v.state.raw).owns('cast-influencer'), isTrue);
      expect(find.text('New: Influencer Kira'), findsOneWidget);
    });

    for (final size in const [Size(320, 640), Size(390, 844), Size(720, 1000)]) {
      for (final text in const [1.0, 1.6]) {
        testWidgets('nothing spills at $size, text x$text', (t) async {
          for (final tab in ClosetTab.values) {
            await open(
              t,
              over: {'dailyExpenses': spends(50)},
              size: size,
              tab: tab,
              text: text,
            );
            expect(t.takeException(), isNull);
          }
        });
      }
    }
  });

  group('in the app', () {
    Future<VaultController> app(WidgetTester t, Json over) async {
      t.view.physicalSize = const Size(390, 844);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final v = VaultController.unlocked(
        DuitfulState(state({'guideSeen': true, ...over})),
        clock: () => now,
      );
      await t.pumpWidget(DuitfulApp(vault: v, now: now));
      await t.pumpAndSettle();
      return v;
    }

    testWidgets('one line for years of habits, then the closet', (t) async {
      kiraClosetNews = true;
      await app(t, {'dailyExpenses': spends(31)});
      expect(find.byKey(const Key('kira-news')), findsOneWidget);
      await t.tap(find.text('Have a look'));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('kira-closet')), findsOneWidget);
    });

    testWidgets('the outfit reaches every Kira in the app', (t) async {
      final v = await app(t, {
        'kiraPet': const KiraPet(
          look: KiraLook(cast: 'captain', wear: {'head': 'captain'}),
          got: {'captain': '', 'cast-captain': ''},
        ).toJson(),
      });
      expect(v.kiraLook.cast, 'captain');
      final ctx = t.element(find.byType(Kira).first);
      expect(KiraScope.lookOf(ctx)['head'], 'captain');
    });
  });
}
