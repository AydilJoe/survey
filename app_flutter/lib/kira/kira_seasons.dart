// Festive Kira's seasons: a port of KiraSeasons.seasonFor (app/kira-seasons.js,
// spec docs/plans/kira-festive.md). The holiday table and the later years'
// Islamic and Chinese calendar days come from kira_art.g.dart, generated
// from the web code (tool/kira/gen_kira.mjs), so both apps agree.
import 'kira_art.g.dart';

class KiraSeason {
  const KiraSeason({
    required this.id,
    required this.look,
    required this.calm,
    required this.flag,
    required this.strong,
    required this.holiday,
    required this.names,
    required this.key,
    required this.start,
    required this.date,
    required this.expected,
  });

  /// The season the greeting belongs to (cny, ramadan, kongsi_raya, shared …).
  final String id;

  /// Which props Kira wears.
  final String look;

  /// Ramadan or a quiet religious day: no party, no confetti, no food.
  final bool calm;

  /// null, small, normal or big.
  final String? flag;
  final bool strong;
  final bool holiday;
  final List<String> names;

  /// `${id}-${start}`: one greeting per season per device.
  final String key;
  final String start;
  final String date;
  final bool expected;

  /// The props key in kKiraProps.
  String get propsKey =>
      '$look|${calm ? 1 : 0}|${strong ? 1 : 0}|${flag ?? ''}';
}

const _order = [
  'newyear', 'thaipusam', 'cny', 'ramadan', 'nuzul', 'raya', 'labour', //
  'wesak', 'kaamatan', 'gawai', 'agong', 'haji', 'muharram', 'merdeka',
  'malaysia_day', 'maulid', 'deepavali', 'christmas',
];
const _state = {'kaamatan', 'gawai'};
const _backdrop = {'ramadan', 'merdeka', 'malaysia_day'};
const _calmLooks = {
  'ramadan', 'nuzul', 'haji', 'muharram', 'maulid', 'thaipusam', 'wesak', //
};

int _dayOf(String iso) =>
    DateTime.utc(
      int.parse(iso.substring(0, 4)),
      int.parse(iso.substring(5, 7)),
      int.parse(iso.substring(8, 10)),
    ).millisecondsSinceEpoch ~/
    86400000;

String _isoOf(int n) => DateTime.fromMillisecondsSinceEpoch(
  n * 86400000,
  isUtc: true,
).toIso8601String().substring(0, 10);

String kiraIso(DateTime d) =>
    '${d.year}-${d.month.toString().padLeft(2, '0')}-'
    '${d.day.toString().padLeft(2, '0')}';

class _Win {
  _Win(this.id, this.start, this.days, this.status)
    : hFrom = start,
      hTo = start + (days < 1 ? 1 : days) - 1,
      from = start,
      to = start + (days < 1 ? 1 : days) - 1;
  final String id;
  final int start;
  final int days;
  final String status;
  int hFrom, hTo, from, to;
  int? strongFrom, strongTo;
}

List<_Win> _windowsAround(int year) {
  final raw = <_Win>[];
  for (final y in [year - 1, year, year + 1]) {
    final h = kKiraHolidays[y] ?? const {};
    for (final e in h.entries) {
      for (final r in e.value) {
        raw.add(_Win(e.key, _dayOf(r.$1), r.$2, r.$3));
      }
    }
  }
  // Stable, like Array.prototype.sort.
  final idx = {for (var i = 0; i < raw.length; i++) raw[i]: i};
  raw.sort((a, b) {
    final c = a.start.compareTo(b.start);
    return c != 0 ? c : idx[a]!.compareTo(idx[b]!);
  });
  for (final w in raw) {
    final s = w.start;
    switch (w.id) {
      case 'newyear' || 'thaipusam' || 'wesak':
        w.from = s - 1;
        w.to = s + 1;
      case 'cny':
        w.from = s - 3;
        w.to = s + 14;
        w.strongTo = s + 1;
      case 'raya':
        w.from = s - 1;
        w.to = s + 14;
        w.strongTo = s + 2;
      case 'haji':
        w.from = s - 1;
        w.to = s + 3;
      case 'deepavali':
        w.from = s - 3;
        w.to = s + 3;
      case 'christmas':
        w.from = s - 5;
        w.to = s + 1;
      case 'ramadan':
        _Win? raya;
        for (final x in raw) {
          if (x.id == 'raya' && x.start > s) {
            raya = x;
            break;
          }
        }
        w.to = raya != null ? raya.start - 1 : s + 28;
        w.hFrom = 1;
        w.hTo = 0;
      case 'merdeka':
        final yy = _isoOf(s).substring(0, 4);
        w.from = _dayOf('$yy-08-01');
        w.to = s;
        w.strongTo = s;
        w.strongFrom = s;
      case 'malaysia_day':
        w.from = s - 15;
        w.to = s;
        w.strongFrom = s;
        w.strongTo = s;
    }
  }
  return raw;
}

_Win? _pick(List<_Win> list, int d) {
  if (list.isEmpty) return null;
  final sorted = [...list]
    ..sort((a, b) {
      final ha = d >= a.hFrom && d <= a.hTo ? 0 : 1;
      final hb = d >= b.hFrom && d <= b.hTo ? 0 : 1;
      if (ha != hb) return ha - hb;
      final da = (d - a.start).abs(), db = (d - b.start).abs();
      if (da != db) return da - db;
      return _order.indexOf(a.id) - _order.indexOf(b.id);
    });
  return sorted.first;
}

/// The festive season on [iso] (YYYY-MM-DD), or null on an ordinary day.
KiraSeason? kiraSeasonFor(String iso) {
  final d = _dayOf(iso);
  final year = int.parse(iso.substring(0, 4));
  final all = [
    for (final w in _windowsAround(year))
      if (d >= w.from && d <= w.to) w,
  ];
  if (all.isEmpty) return null;
  bool isHol(_Win w) => d >= w.hFrom && d <= w.hTo;
  _Win? find(bool Function(_Win) t) {
    for (final w in all) {
      if (t(w)) return w;
    }
    return null;
  }

  final ramadan = find((w) => w.id == 'ramadan');
  final flagSeason = find((w) => w.id == 'merdeka' || w.id == 'malaysia_day');
  var cands = [
    for (final w in all)
      if (!_backdrop.contains(w.id)) w,
  ];
  if (flagSeason != null && isHol(flagSeason)) cands.add(flagSeason);

  List<_Win>? shared;
  final nationalToday = [
    for (final w in cands)
      if (!_state.contains(w.id) && isHol(w)) w,
  ];
  if (nationalToday.isNotEmpty) {
    _Win? stateFirst;
    for (final w in cands) {
      if (_state.contains(w.id) && d == w.hFrom) {
        stateFirst = w;
        break;
      }
    }
    if (stateFirst != null) shared = [_pick(nationalToday, d)!, stateFirst];
    cands = [
      for (final w in cands)
        if (!_state.contains(w.id)) w,
    ];
  }

  var win = shared != null ? shared[0] : _pick(cands, d);
  String id, look;
  List<String> names;
  int start;
  _Win? other(String x) {
    for (final w in cands) {
      if (w.id == x) return w;
    }
    return null;
  }

  if (shared != null) {
    id = 'shared';
    look = 'festive';
    names = [shared[0].id, shared[1].id];
    start = d;
  } else if (win != null) {
    id = win.id;
    look = win.id == 'malaysia_day' ? 'merdeka' : win.id;
    names = [win.id];
    start = win.start;
    if ((win.id == 'raya' && other('cny') != null) ||
        (win.id == 'cny' && other('raya') != null)) {
      id = look = 'kongsi_raya';
      names = ['raya', 'cny'];
      start = other('raya')!.start;
    } else if ((win.id == 'raya' && other('deepavali') != null) ||
        (win.id == 'deepavali' && other('raya') != null)) {
      id = look = 'deepa_raya';
      names = ['raya', 'deepavali'];
      start = other('raya')!.start;
    }
    if (win.id == 'nuzul' && ramadan != null) {
      id = 'ramadan';
      names = ['ramadan'];
      start = ramadan.start;
    }
  } else if (ramadan != null) {
    win = ramadan;
    id = look = 'ramadan';
    names = ['ramadan'];
    start = ramadan.start;
  } else if (flagSeason != null) {
    win = flagSeason;
    id = flagSeason.id;
    look = 'merdeka';
    names = [flagSeason.id];
    start = flagSeason.start;
  } else {
    return null;
  }

  final calm = ramadan != null || _calmLooks.contains(look);
  if (ramadan != null && id != 'ramadan' && !names.contains('raya')) {
    names = [...names, 'ramadan'];
  }
  String? flag;
  if (look == 'merdeka') {
    flag = isHol(win!) ? 'big' : 'normal';
  } else if (flagSeason != null) {
    flag = 'small';
  }
  final w = win;
  final strong =
      w != null &&
      w.strongTo != null &&
      d >= (w.strongFrom ?? w.start) &&
      d <= w.strongTo!;
  return KiraSeason(
    id: id,
    look: look,
    calm: calm,
    flag: flag,
    strong: strong,
    holiday: w != null && isHol(w),
    names: names,
    key: '$id-${_isoOf(start)}',
    start: _isoOf(start),
    date: iso,
    expected: w != null && w.status != 'g',
  );
}
