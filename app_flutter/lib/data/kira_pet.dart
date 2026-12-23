// Kira's closet: who Kira can be, what it can wear, and what has been earned.
//
// Kept in the vault as `state.kiraPet`, so it goes into backups and the CSV:
//   {v, cast, wear, name, got: {id: day}, fresh: [id], card}
// Rules, from the design:
// - Things are earned by looking after money, never by spending it, and
//   every rule also works for someone with no debt.
// - Nothing is ever taken away, whatever happens to a streak or a budget.
// - The first look at a vault records what is already true and says so once,
//   so years of good habits open one full closet, not fifty pop-ups.
// - The copy kept outside the vault (VaultController.kiraLook) is only the
//   outfit: no amounts, no dates, no reasons, no name.
import 'dart:convert';
import 'dart:math' as math;

import '../i18n.dart';
import '../kira/kira_look.dart';
import '../money.dart';
import 'js.dart';
import 'milestones.dart';
import 'state.dart';
import 'streak.dart';

/// Tests turn this off: no closet toasts in the middle of another test.
bool kiraClosetNews = true;

class KiraPet {
  const KiraPet({
    this.look = KiraLook.plain,
    this.name = '',
    this.got = const {},
    this.fresh = const [],
    this.card = false,
  });

  factory KiraPet.of(Json st) => KiraPet.fromJson(st['kiraPet']);

  factory KiraPet.fromJson(Object? j) {
    if (j is! Map) return const KiraPet();
    final got = <String, String>{
      if (j['got'] case final Map g)
        for (final MapEntry(:key, :value) in g.entries)
          if (value is String && _known('$key')) '$key': value,
    };
    final name = j['name'];
    return KiraPet(
      look: KiraLook.fromJson(j),
      name: name is String ? cleanKiraName(name) : '',
      got: got,
      fresh: [
        if (j['fresh'] case final List f)
          for (final x in f)
            if (got.containsKey(x)) x as String,
      ],
      card: j['card'] == true,
    );
  }

  final KiraLook look;

  /// The person's own name for Kira; '' is Kira.
  final String name;

  /// Everything earned: id → the day, or '' when it was there from the
  /// first look.
  final Map<String, String> got;

  /// Earned and not looked at yet.
  final List<String> fresh;

  /// A Kira card has been made.
  final bool card;

  bool owns(String id) => id == castId('kira') || got.containsKey(id);

  String get shownName => name.isEmpty ? 'Kira' : name;

  KiraPet copyWith({
    KiraLook? look,
    String? name,
    Map<String, String>? got,
    List<String>? fresh,
    bool? card,
  }) => KiraPet(
    look: look ?? this.look,
    name: name ?? this.name,
    got: got ?? this.got,
    fresh: fresh ?? this.fresh,
    card: card ?? this.card,
  );

  Json toJson() => {
    'v': 1,
    ...look.toJson(),
    'name': name,
    'got': {...got},
    'fresh': [...fresh],
    'card': card,
  };
}

const kKiraNameMax = 16;

/// One line, no edges of space, at most [kKiraNameMax] characters.
String cleanKiraName(String s) {
  final t = s.replaceAll(RegExp(r'[\s\u0000-\u001F]+'), ' ').trim();
  final r = t.runes.toList();
  return r.length <= kKiraNameMax
      ? t
      : String.fromCharCodes(r.take(kKiraNameMax)).trim();
}

String castId(String cast) => 'cast-$cast';

bool _known(String id) =>
    kiraSlotOf(id) != null ||
    (id.startsWith('cast-') && kKiraCast.containsKey(id.substring(5)));

/// One of Kira's characters, with the things that come along.
class KiraCharacter {
  const KiraCharacter({
    required this.id,
    required this.name,
    required this.line,
    required this.how,
    required this.set,
    this.extra = const [],
  });

  final String id, name, line, how;

  /// What it puts on: slot → item.
  final Map<String, String> set;

  /// Comes along too, for the closet.
  final List<String> extra;

  Iterable<String> get things => [...set.values, ...extra];
  KiraLook get look => KiraLook(cast: id, wear: set);
}

List<KiraCharacter> kiraCharacters() => [
  KiraCharacter(
    id: 'kira',
    name: tr('Kira'),
    line: tr('The one and only receipt.'),
    how: '',
    set: const {},
  ),
  KiraCharacter(
    id: 'gamer',
    name: tr('Gamer Kira'),
    line: tr('One more level, then sleep.'),
    how: tr('Check in on 15 days'),
    set: const {
      'head': 'headset',
      'outfit': 'hoodie',
      'wrist': 'glowband',
      'hand': 'controller',
      'hull': 'hull-neon',
      'fx': 'fx-neon',
    },
    extra: const ['handheld'],
  ),
  KiraCharacter(
    id: 'influencer',
    name: tr('Influencer Kira'),
    line: tr('Hi besties, today we paid a bill.'),
    how: tr('Share your first Kira card'),
    set: const {
      'eyes': 'hearts',
      'neck': 'bowtie',
      'back': 'ring',
      'hand': 'selfie',
      'hull': 'hull-blush',
      'fx': 'fx-hearts',
    },
  ),
  KiraCharacter(
    id: 'zoo',
    name: tr('Zookeeper Kira'),
    line: tr('Every goal needs feeding.'),
    how: tr('Put money into 3 different goals'),
    set: const {
      'head': 'safari',
      'neck': 'binos',
      'outfit': 'vest',
      'hand': 'bucket',
      'hull': 'hull-leaf',
      'mate': 'tapir',
      'fx': 'fx-leaves',
    },
  ),
  KiraCharacter(
    id: 'kopitiam',
    name: tr('Kopitiam Kira'),
    line: tr('Reads the paper. Is the paper.'),
    how: tr('Check in on 30 days'),
    set: const {
      'eyes': 'reading',
      'neck': 'towel',
      'hand': 'kopi',
      'hull': 'hull-newsp',
      'fx': 'fx-rain',
    },
  ),
  KiraCharacter(
    id: 'captain',
    name: tr('Captain Kira'),
    line: tr('Land ahoy.'),
    how: tr('Pay off your first debt, or fill two goals'),
    set: const {
      'head': 'captain',
      'outfit': 'coat',
      'hand': 'scope',
      'hull': 'hull-navy',
      'side': 'anchor',
      'sail': 'sail',
      'fx': 'fx-gold',
    },
  ),
];

/// One thing in the closet.
class KiraThing {
  const KiraThing(this.id, this.name, this.how);
  final String id, name;

  /// What earns it.
  final String how;
  String get slot => kiraSlotOf(id)!;
}

/// Everything that can be put on, a slot at a time in the closet's order.
List<KiraThing> kiraThings() {
  final gamer = tr('Comes with Gamer Kira'),
      influencer = tr('Comes with Influencer Kira'),
      zoo = tr('Comes with Zookeeper Kira'),
      kopitiam = tr('Comes with Kopitiam Kira'),
      captain = tr('Comes with Captain Kira');
  String rm(int n) => formatRmShort(n * 100);
  return [
    KiraThing('captain', tr("Captain's hat"), captain),
    KiraThing('headset', tr('Gamer headset'), gamer),
    KiraThing('safari', tr('Safari hat'), zoo),
    KiraThing(
      'crown',
      tr('Sunrise crown'),
      tr('Get debt-free, or save six months of bills'),
    ),
    KiraThing('hearts', tr('Heart glasses'), influencer),
    KiraThing('reading', tr('Reading glasses'), kopitiam),
    KiraThing(
      'shades',
      tr('Sunglasses'),
      tr('A {n}-day streak, or {m} check-ins', {'n': 14, 'm': 25}),
    ),
    KiraThing('bowtie', tr('Bow tie'), influencer),
    KiraThing('binos', tr('Binoculars'), zoo),
    KiraThing('towel', tr('Good Morning towel'), kopitiam),
    KiraThing(
      'scarf',
      tr('Long scarf'),
      tr('A {n}-day streak, or {m} check-ins', {'n': 7, 'm': 10}),
    ),
    KiraThing('hoodie', tr('Gamer hoodie'), gamer),
    KiraThing('vest', tr('Ranger vest'), zoo),
    KiraThing('coat', tr("Captain's coat"), captain),
    KiraThing('robe', tr('Cosy robe'), tr('Check in on four Sundays')),
    KiraThing('glowband', tr('Glow bands'), gamer),
    KiraThing('ring', tr('Ring light'), influencer),
    KiraThing(
      'cape',
      tr('Red cape'),
      tr('A {n}-day streak, or {m} check-ins', {'n': 100, 'm': 150}),
    ),
    KiraThing('controller', tr('Game controller'), gamer),
    KiraThing('handheld', tr('Handheld console'), gamer),
    KiraThing('selfie', tr('Phone on a stick'), influencer),
    KiraThing('bucket', tr('Feeding bucket'), zoo),
    KiraThing('kopi', tr('Kopi cup'), kopitiam),
    KiraThing('scope', tr('Telescope'), captain),
    KiraThing('mug', tr('Heart mug'), tr('Your first check-in')),
    KiraThing('mic', tr('Microphone'), tr('Log something by talking to Kira')),
    KiraThing('ice', tr('Ice cream'), tr('Your first no-spend weekend')),
    KiraThing('hull-neon', tr('Neon boat'), gamer),
    KiraThing('hull-blush', tr('Blush boat'), influencer),
    KiraThing('hull-leaf', tr('Leaf boat'), zoo),
    KiraThing('hull-newsp', tr('Newspaper boat'), kopitiam),
    KiraThing('hull-navy', tr('Navy boat'), captain),
    KiraThing('sail', tr('Sunrise sail'), tr('One month on budget')),
    KiraThing('rig', tr('Striped sail'), tr('Six months on budget')),
    KiraThing(
      'lantern',
      tr('Lantern'),
      tr('A {n}-day streak, or {m} check-ins', {'n': 30, 'm': 45}),
    ),
    KiraThing('pennant', tr('Heart flag'), tr('Give your Kira a name')),
    KiraThing(
      'anchor',
      tr('Anchor'),
      tr('{a} cleared or saved', {'a': rm(1000)}),
    ),
    KiraThing(
      'wheel',
      tr("Ship's wheel"),
      tr('{a} cleared or saved', {'a': rm(10000)}),
    ),
    KiraThing('buoyring', tr('Lifebuoy'), tr('Turn on backup')),
    KiraThing('tapir', tr('Baby tapir'), zoo),
    KiraThing(
      'gull',
      tr('Seagull'),
      tr('Clear 75% of a debt, or fill 75% of a goal'),
    ),
    KiraThing(
      'chest',
      tr('Treasure chest'),
      tr('Fill your first savings goal'),
    ),
    KiraThing('hut', tr('Beach hut'), tr('Get debt-free, or fill five goals')),
    KiraThing('fx-neon', tr('Neon water'), gamer),
    KiraThing('fx-hearts', tr('Floating hearts'), influencer),
    KiraThing('fx-leaves', tr('Jungle leaves'), zoo),
    KiraThing('fx-rain', tr('Soft rain'), kopitiam),
    KiraThing('fx-gold', tr('Golden water'), captain),
    KiraThing('fx-fireworks', tr('Fireworks'), tr('Finish any debt or goal')),
  ];
}

String kiraSlotName(String slot) => switch (slot) {
  'head' => tr('Hats'),
  'eyes' => tr('Glasses'),
  'neck' => tr('Neck'),
  'outfit' => tr('Clothes'),
  'wrist' => tr('Wrist'),
  'back' => tr('Behind Kira'),
  'hand' => tr('To hold'),
  'hull' => tr('Boats'),
  'sail' => tr('Sails'),
  'bow' => tr('Front of the boat'),
  'side' => tr('Boat extras'),
  'mate' => tr('Friends aboard'),
  'shore' => tr('On the sand'),
  _ => tr('On the water'),
};

String kiraNameOf(String id) {
  if (id.startsWith('cast-')) {
    for (final c in kiraCharacters()) {
      if (castId(c.id) == id) return c.name;
    }
  }
  for (final t in kiraThings()) {
    if (t.id == id) return t.name;
  }
  return '';
}

/// How far along something counted is.
typedef KiraCount = ({int have, int need});

List<Json> _list(Json st, String k) => [
  for (final x in (st[k] is List ? st[k] as List : const []))
    if (x is Map) x.cast<String, dynamic>(),
];

double _n(Object? v) {
  final x = jsNumber(v);
  return x.isFinite && x > 0 ? x : 0;
}

/// The facts every rule reads, worked out once.
class _Facts {
  _Facts(this.st, this.today, {required this.backup, required this.pet}) {
    dates = {
      for (final d in loggedDates(st))
        if (_iso.hasMatch(d) && d.compareTo(today) <= 0) d,
    };
    final off = st['streak'] is Map && st['streak']['enabled'] == false;
    if (!off) {
      final s = computeStreak(st, today);
      best = math.max(s.best, s.current);
    }
    debts = _list(st, 'debts');
    goals = [
      for (final g in _list(st, 'savings'))
        if (_n(g['target']) > 0) g,
    ];
    final paid = <String, double>{};
    for (final e in _list(st, 'dailyExpenses')) {
      if (e['kind'] == 'debt') {
        final id = jsString(e['debtId']);
        paid[id] = (paid[id] ?? 0) + _n(e['amount']);
      } else if (e['kind'] == 'saving' && jsTruthy(e['savingId'])) {
        fed.add(jsString(e['savingId']));
      }
    }
    for (final g in _list(st, 'savings')) {
      if (_n(g['current']) > 0) fed.add(jsString(g['id']));
      saved += _n(g['current']);
    }
    cleared = debtPaidTotal(st);
    paidOff = debts.where((d) => _n(d['balance']) <= 0).length;
    filled = goals.where((g) => _n(g['current']) >= _n(g['target'])).length;
    debtFree = debts.isNotEmpty && paidOff == debts.length && cleared > 0;
    nearly =
        filled > 0 ||
        paidOff > 0 && cleared > 0 ||
        goals.any((g) => _n(g['current']) >= _n(g['target']) * 0.75) ||
        debts.any((d) {
          final p = paid[jsString(d['id'])] ?? 0;
          return p > 0 && p >= (_n(d['balance']) + p) * 0.75;
        });
  }

  static final _iso = RegExp(r'^\d{4}-\d{2}-\d{2}$');

  final Json st;
  final String today;
  final bool backup;
  final KiraPet pet;

  late final Set<String> dates;
  int best = 0;
  late final List<Json> debts, goals;
  final fed = <String>{};
  double saved = 0, cleared = 0;
  int paidOff = 0, filled = 0;
  bool debtFree = false, nearly = false;

  int get days => dates.length;
  int get sundays =>
      dates.where((d) => DateTime.parse(d).weekday == DateTime.sunday).length;

  /// Whole months inside every pool, the last three years of them. Asked
  /// at every save and every tap in the closet, and slow on a long history
  /// (each month walks its pools back to their first), so the answer is
  /// kept until the pools, what was spent from them, the first check-in or
  /// the month changes.
  late final int goodMonths = () {
    if (dates.isEmpty) return 0;
    final from = dates.reduce((a, b) => a.compareTo(b) < 0 ? a : b);
    final key = _goodMonthsKey(st, today.substring(0, 7), from);
    if (key == _goodKey) return _goodN;
    var n = 0;
    for (var i = 1; i <= 36 && n < 6; i++) {
      final month = shiftMonth(today.substring(0, 7), -i);
      if (month.compareTo(from.substring(0, 7)) < 0) break;
      if (monthWithinBudget(st, month)) n++;
    }
    _goodKey = key;
    _goodN = n;
    return n;
  }();

  bool get restWeekend {
    final s = st['streak'];
    final none = <String>{
      if (s is Map && s['noSpendDates'] is List)
        for (final d in s['noSpendDates'] as List)
          if (d is String && _iso.hasMatch(d)) d,
    };
    return none.any(
      (d) =>
          DateTime.parse(d).weekday == DateTime.saturday &&
          none.contains(streakShift(d, 1)),
    );
  }

  bool get talked {
    final k = st['kiraStats'];
    return k is Map && _n(k['voiceLogged']) > 0;
  }

  /// Savings that would cover six months of the bills last entered.
  bool get cushion {
    for (var i = 0; i < 3; i++) {
      final month = shiftMonth(today.substring(0, 7), -i);
      final bills = _list(st, 'expenses')
          .where((x) => x['month'] == month)
          .fold(0.0, (t, x) => t + _n(x['amount']));
      if (bills > 0) return saved >= bills * 6;
    }
    return false;
  }

  KiraCount? count(String id) {
    KiraCount days(int need) => (have: math.min(this.days, need), need: need);
    return switch (id) {
      'cast-gamer' => days(15),
      'cast-kopitiam' => days(30),
      'cast-zoo' => (have: math.min(fed.length, 3), need: 3),
      'scarf' => days(10),
      'shades' => days(25),
      'lantern' => days(45),
      'cape' => days(150),
      'robe' => (have: math.min(sundays, 4), need: 4),
      'rig' => (have: math.min(goodMonths, 6), need: 6),
      'hut' when debts.isEmpty => (have: math.min(filled, 5), need: 5),
      _ => null,
    };
  }

  bool done(String id) {
    final c = count(id);
    if (c != null && c.have >= c.need) return true;
    return switch (id) {
      'cast-influencer' => pet.card,
      'cast-captain' => paidOff > 0 && cleared > 0 || filled >= 2,
      'scarf' => best >= 7,
      'shades' => best >= 14,
      'lantern' => best >= 30,
      'cape' => best >= 100,
      'mug' => days >= 1,
      'mic' => talked,
      'ice' => restWeekend,
      'sail' => goodMonths >= 1,
      'pennant' => pet.name.isNotEmpty,
      'buoyring' => backup,
      'anchor' => cleared + saved >= 1000,
      'wheel' => cleared + saved >= 10000,
      'crown' => debtFree || cushion,
      'hut' => debtFree || filled >= 5,
      'chest' => filled >= 1,
      'gull' => nearly,
      'fx-fireworks' => filled >= 1 || paidOff > 0 && cleared > 0,
      _ => false,
    };
  }
}

/// Where locked things stand: ask for an id, get null when it isn't
/// something that counts up.
KiraCount? Function(String id) kiraCounts(Json st, String today) =>
    _Facts(st, today, backup: false, pet: KiraPet.of(st)).count;

int? _goodKey;
int _goodN = 0;

/// Everything [_Facts.goodMonths] depends on, in one pass over the lists.
int _goodMonthsKey(Json st, String month, String from) {
  var h = Object.hash(month, from, jsonEncode(st['budgetPools']));
  for (final k in const ['dailyExpenses', 'expenses']) {
    final list = st[k];
    if (list is! List) continue;
    for (final e in list) {
      if (e is! Map || e['budgetPoolId'] == null) continue;
      h = Object.hash(h, e['budgetPoolId'], e['date'], e['month'], e['amount']);
    }
  }
  return h;
}

/// Records what is newly earned in `st['kiraPet']`. [fresh] is what to tell
/// the person about (a character stands for the things it brings); on the
/// [first] look at a vault it is everything already earned, to be said in
/// one go. [changed] when the vault needs saving.
({List<String> fresh, bool first, bool changed}) checkKiraPet(
  Json st,
  String today, {
  bool backup = false,
}) {
  final first = st['kiraPet'] is! Map;
  final pet = KiraPet.of(st);
  final facts = _Facts(st, today, backup: backup, pet: pet);
  final got = {...pet.got};
  final day = first ? '' : today;
  final news = <String>[];
  for (final c in kiraCharacters()) {
    if (c.id == 'kira') continue;
    final id = castId(c.id);
    if (!got.containsKey(id)) {
      if (!facts.done(id)) continue;
      got[id] = day;
      news.add(id);
    }
    for (final t in c.things) {
      got.putIfAbsent(t, () => day);
    }
  }
  for (final id in kKiraItemIds) {
    if (got.containsKey(id) || !facts.done(id)) continue;
    got[id] = day;
    news.add(id);
  }
  if (!first && news.isEmpty && got.length == pet.got.length) {
    return (fresh: const [], first: false, changed: false);
  }
  st['kiraPet'] = pet
      .copyWith(got: got, fresh: [...pet.fresh, ...news])
      .toJson();
  return (fresh: news, first: first, changed: true);
}
