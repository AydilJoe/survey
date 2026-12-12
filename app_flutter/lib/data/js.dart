// JavaScript's own rules for numbers and text, where the web app's files
// depend on them: a CSV or a vault written by either app must read the same
// in the other, so `Number("")`, `String(5200)` and `JSON.stringify` behave
// here exactly as they do in app/*.js.
import 'dart:convert';

/// `Number(x)`: `null` stands for `undefined` (NaN); a string is trimmed,
/// "" is 0, and anything that isn't a whole numeric literal is NaN.
double jsNumber(Object? v) {
  if (v == null) return double.nan;
  if (v is num) return v.toDouble();
  if (v is bool) return v ? 1 : 0;
  if (v is! String) return double.nan;
  final s = v.trim();
  if (s.isEmpty) return 0;
  switch (s) {
    case 'Infinity':
    case '+Infinity':
      return double.infinity;
    case '-Infinity':
      return double.negativeInfinity;
  }
  final radix = RegExp(r'^0([xXoObB])([0-9a-fA-F]+)$').firstMatch(s);
  if (radix != null) {
    final base = switch (radix[1]!.toLowerCase()) {
      'x' => 16,
      'o' => 8,
      _ => 2,
    };
    final n = BigInt.tryParse(radix[2]!, radix: base);
    return n == null ? double.nan : n.toDouble();
  }
  if (!RegExp(r'^[+-]?(\d+\.?\d*|\.\d+)([eE][+-]?\d+)?$').hasMatch(s)) {
    return double.nan;
  }
  return double.parse(s);
}

/// `JSON.stringify(n)`-style text for a number, also what `String(n)` gives:
/// 5200 not 5200.0, NaN / Infinity spelled the JavaScript way.
String jsNumStr(num n) {
  if (n is int) return n.toString();
  final d = n.toDouble();
  if (d.isNaN) return 'NaN';
  if (d.isInfinite) return d > 0 ? 'Infinity' : '-Infinity';
  if (d == d.truncateToDouble() && d.abs() < 1e21) {
    return d == 0 ? '0' : BigInt.from(d).toString();
  }
  var s = d.toString();
  // Dart writes 1e-7 as "1e-7" like JavaScript, but small fractions that
  // JavaScript keeps positional (down to 1e-6) Dart may not; normalise.
  final m = RegExp(r'^(-?)(\d)(?:\.(\d+))?e([+-]?)(\d+)$').firstMatch(s);
  if (m != null) {
    final exp = int.parse(m[5]!) * (m[4] == '-' ? -1 : 1);
    if (exp < 0 && exp >= -6) {
      final digits = '${m[2]}${m[3] ?? ''}';
      s = '${m[1]}0.${'0' * (-exp - 1)}$digits';
    } else {
      s = '${m[1]}${m[2]}${m[3] != null ? '.${m[3]}' : ''}e${exp < 0 ? '-' : '+'}${exp.abs()}';
    }
  }
  return s;
}

/// `String(v)`, with `null` as `undefined`/`null` → "" the way the CSV
/// writer's `v ?? ""` treats it.
String jsString(Object? v) {
  if (v == null) return '';
  if (v is String) return v;
  if (v is num) return jsNumStr(v);
  if (v is bool) return v ? 'true' : 'false';
  if (v is List) return v.map((x) => x == null ? '' : jsString(x)).join(',');
  if (v is Map) return '[object Object]';
  return v.toString();
}

/// `Math.round`: halves go up (towards +∞), not away from zero.
double jsRound(double x) {
  if (!x.isFinite) return x;
  final f = x.floorToDouble();
  return x - f >= 0.5 ? f + 1 : f;
}

/// `Number.isFinite(Number(v)) ? Number(v) : 0`.
double finiteOr0(Object? v) {
  final n = jsNumber(v);
  return n.isFinite ? n : 0;
}

/// JavaScript truthiness.
bool jsTruthy(Object? v) {
  if (v == null || v == false) return false;
  if (v is num) return v != 0 && !v.isNaN;
  if (v is String) return v.isNotEmpty;
  return true;
}

/// `JSON.stringify(v)` (compact). Maps keep their insertion order, like
/// JavaScript objects with string keys.
String jsStringify(Object? v) {
  final b = StringBuffer();
  void write(Object? x) {
    if (x == null) {
      b.write('null');
    } else if (x is String) {
      b.write(jsonEncode(x));
    } else if (x is num) {
      b.write(x.isFinite ? jsNumStr(x) : 'null');
    } else if (x is bool) {
      b.write(x ? 'true' : 'false');
    } else if (x is List) {
      b.write('[');
      for (var i = 0; i < x.length; i++) {
        if (i > 0) b.write(',');
        write(x[i]);
      }
      b.write(']');
    } else if (x is Map) {
      b.write('{');
      var first = true;
      for (final k in jsKeys(x)) {
        if (!first) b.write(',');
        first = false;
        b.write(jsonEncode(k));
        b.write(':');
        write(x[k]);
      }
      b.write('}');
    } else {
      b.write(jsonEncode(x.toString()));
    }
  }

  write(v);
  return b.toString();
}

final _arrayIndex = RegExp(r'^(0|[1-9]\d*)$');

/// A JavaScript object's own key order: array-index keys ("2025", "7")
/// first, in numeric order, then the rest in insertion order. It decides the
/// order of `Object.entries` and `JSON.stringify`.
List<String> jsKeys(Map m) {
  final ints = <String>[];
  final rest = <String>[];
  for (final k in m.keys) {
    final s = '$k';
    if (_arrayIndex.hasMatch(s) &&
        s.length <= 10 &&
        int.parse(s) < 4294967295) {
      ints.add(s);
    } else {
      rest.add(s);
    }
  }
  ints.sort((a, b) => int.parse(a).compareTo(int.parse(b)));
  return [...ints, ...rest];
}

/// A stable sort (merge sort), like `Array.prototype.sort` in every current
/// JavaScript engine: equal items keep their order.
List<T> stableSorted<T>(Iterable<T> items, int Function(T a, T b) compare) {
  final list = List<T>.of(items);
  if (list.length < 2) return list;
  final tmp = List<T>.of(list);
  void sort(int lo, int hi) {
    if (hi - lo < 2) return;
    final mid = (lo + hi) >> 1;
    sort(lo, mid);
    sort(mid, hi);
    var i = lo, j = mid, k = lo;
    while (i < mid && j < hi) {
      tmp[k++] = compare(list[j], list[i]) < 0 ? list[j++] : list[i++];
    }
    while (i < mid) {
      tmp[k++] = list[i++];
    }
    while (j < hi) {
      tmp[k++] = list[j++];
    }
    for (var x = lo; x < hi; x++) {
      list[x] = tmp[x];
    }
  }

  sort(0, list.length);
  return list;
}

/// Sorting by date text, the way the web's `(a, b) => a.date < b.date ? -1 : 1`
/// leaves equal dates in their order.
int byDateText(Object? a, Object? b) => '$a'.compareTo('$b');

/// A JSON value copied deeply into growable maps and lists.
Object? jsonCopy(Object? v) {
  if (v is Map) {
    return <String, dynamic>{
      for (final e in v.entries) '${e.key}': jsonCopy(e.value),
    };
  }
  if (v is List) return [for (final x in v) jsonCopy(x)];
  return v;
}

final _isoDay = RegExp(r'^\d{4}-\d{2}-\d{2}$');
final _isoMonth = RegExp(r'^\d{4}-\d{2}$');

bool isIsoDay(Object? v) => v is String && _isoDay.hasMatch(v);
bool isIsoMonth(Object? v) => v is String && _isoMonth.hasMatch(v);
