// "Kira's boat", the home-screen widget with Kira in the paper boat, on the
// person's own water (data/debt_water.dart). On Android the boat bobs; an
// iPhone widget can't keep moving, so there it is a still picture.
//
// What leaves the vault, and only while a boat widget is on the home screen
// and Kira in the water is on: the picture's rounded numbers (or the drawing
// itself) and its short title. Never an amount, a balance or a name, and
// never the picture's line, which can hold one ("RM 350 more a month").
//
// What Kira wears comes along as shapes and colours, with no word on what
// earned it, unless the closet's "Wear it outside the app" is off.
//
// Unlike the Duitful widget it is not cleared on lock: the vault locks ten
// seconds after the app closes, so it would never be seen. Putting the widget
// on the home screen is the choice to show it; its description says so.
//
// Old numbers don't stay: from [boatRestOn] the widget itself goes back to
// mist, on the day the app would (WaterRule.staleDays without a payment).
library;

import 'dart:convert';
import 'dart:typed_data';

import '../data/debt_pet.dart' show kPetLevels;
import '../data/debt_water.dart';
import '../data/state.dart';
import '../debts/water_scene.dart';
import '../i18n.dart';
import '../kira/kira_look.dart';
import '../kira/kira_paint.dart';
import '../kira/kira_wear.g.dart';
import 'boat_kit.dart';

/// The shapes drawn for Android: the widget takes the first one at least as
/// wide as itself and trims the sides, so Kira's head is never cut.
const kBoatShapes = {'a': (832, 640), 'b': (1104, 480), 'c': (1204, 344)};

double _round(double x) => (x * 100).round() / 100;

final _day = RegExp(r'^\d{4}-\d{2}-\d{2}$');

/// The day (yyyy-mm-dd) the numbers are too old to show: when the app itself
/// would turn misty, counted from today if no payment was ever logged. ''
/// when nothing is owed, or it is misty already.
String boatRestOn(DuitfulState s, DebtWaterView v, DateTime now) {
  if (!v.owes || v.mist) return '';
  var last = '';
  for (final e in s.dailyExpenses) {
    final d = '${e['date'] ?? ''}';
    if (e['kind'] != 'debt' || numOf(e['amount']) <= 0) continue;
    if (_day.hasMatch(d) && d.compareTo(last) > 0) last = d;
  }
  final from = last.isEmpty ? now : DateTime.parse(last);
  return dayIso(
    DateTime(from.year, from.month, from.day + WaterRule.staleDays + 1),
  );
}

/// Everything the widget is told: see the top of the file.
///
/// [look] is what Kira wears, as shapes to draw (kira_look.dart); the iPhone
/// reads them, Android gets finished pictures.
Map<String, Object> boatPicture(
  DuitfulState s,
  DebtWaterView v,
  DateTime now, {
  KiraLook look = KiraLook.plain,
}) {
  var step = 0;
  for (var i = 0; i < kPetLevels.length; i++) {
    if (v.cleared >= kPetLevels[i]) step = i;
  }
  return {
    'level': _round(v.level),
    'drift': _round(v.drift),
    'cleared': v.cleared,
    'goals': _round(v.goals),
    'step': step,
    'buoys': v.buoys,
    'mist': v.mist,
    'owes': v.owes,
    'debts': v.state != WaterState.dry,
    'mood': v.mood,
    'title': v.title,
    'restOn': boatRestOn(s, v, now),
    'restTitle': tr("Can't see the water yet"),
    if (!look.isPlain) 'dress': boatDress(v, look),
  };
}

/// A dressed Kira for a widget that draws for itself: every shape in place,
/// back to front. Colours are ARGB numbers.
Map<String, Object> boatDress(DebtWaterView v, KiraLook look) {
  List<Object> all(List<KiraShape>? shapes) => [
    for (final (d, fill, line, w) in shapes ?? const <KiraShape>[])
      [d, fill, line, w],
  ];
  final hull = kKiraHulls[look['hull']?.replaceFirst('hull-', '')];
  final air = kiraAir(look);
  final marks = [...air.behind, ...air.front];
  final mate = kKiraWear[look['mate']];
  final line = kKiraPapers[look.paper]?.$2 ?? kKiraReceipt.$2;
  // A finished face for the day the numbers grow old, too.
  return {
    'scale': _round(waterKiraFit(v, look)),
    'back': all([...?kKiraWear[look['sail']]]),
    'bow': all(kKiraWear[look['bow']]),
    'kira': all(kiraInBoat(v.mood, look)),
    'rest': all(kiraInBoat('sleepy', look)),
    'mate': all(mate),
    'mateLeft': kiraMateLeft(look),
    'over': all([...?kKiraWear[look['side']], ...kiraBothHands(look, line)]),
    if (hull != null) ...{
      'hull': [hull.$1, hull.$2, hull.$3],
      'print': all(hull.$4),
    },
    'shore': all(kKiraBits[look['shore']]),
    'tint': air.tint,
    'night': air.night,
    'behind': [for (final m in air.behind) m.toJson()],
    'front': [for (final m in air.front) m.toJson()],
    'bits': {for (final m in marks) m.bit: all(kKiraBits[m.bit])},
  };
}

class BoatSync {
  /// What the phone has: null not known yet, '' nothing.
  String? _sent;
  int _asked = 0;
  Future<bool> _last = Future.value(false);

  /// True when the phone was told something new. [on] is Settings →
  /// Appearance → Kira in the water.
  Future<bool> sync(
    DuitfulState s,
    DateTime now, {
    required bool on,
    KiraLook look = KiraLook.plain,
  }) {
    final mine = ++_asked;
    // One at a time, and only the newest: drawing takes a moment.
    return _last = _last.then((_) async {
      if (mine != _asked) return false;
      return _sync(s, now, on: on, look: look);
    }, onError: (_) => false);
  }

  Future<bool> _sync(
    DuitfulState s,
    DateTime now, {
    required bool on,
    required KiraLook look,
  }) async {
    final home = on ? await boatKit.home() : BoatHome.none;
    if (home == BoatHome.none) {
      if (_sent == '') return false;
      _sent = '';
      await boatKit.clear();
      return true;
    }
    final v = debtWaterView(s, now);
    // Android gets drawn layers, so the shapes needn't go along; the look
    // still says when to draw them again.
    final picture = boatPicture(
      s,
      v,
      now,
      look: boatKit.wantsLayers ? KiraLook.plain : look,
    );
    // The words stand on sand the phone colours itself.
    if (boatKit.wantsLayers && kiraAir(look).night) picture['night'] = 'yes';
    final key = jsonEncode([picture, look.toJson()]);
    if (key == _sent && home == BoatHome.shown) return false;
    final layers = <String, Uint8List>{};
    if (boatKit.wantsLayers) {
      for (final MapEntry(key: name, value: (w, h)) in kBoatShapes.entries) {
        for (final layer in WaterLayer.values) {
          layers['${name}_${layer.name}'] = await waterLayerPng(
            v,
            layer,
            width: w,
            height: h,
            look: look,
          );
        }
      }
    }
    await boatKit.show(picture, layers);
    _sent = key;
    return true;
  }
}
