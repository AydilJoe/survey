// The recognition tile on a debt row (brandResolve, brandMonogram,
// brandAutoColor and brandInkFor in app/brands.js): a known brand's colours,
// else the row's own colour, else one picked from its name; and a two-letter
// monogram. The catalogue comes from the web app (web_tables.g.dart).
import 'dart:math' as math;

import 'state.dart';
import 'web_tables.g.dart';

class BrandLook {
  const BrandLook({
    required this.id,
    required this.label,
    required this.color,
    required this.ink,
    required this.monogram,
  });

  /// The catalogue id, or '' for a debt with no known brand.
  final String id;
  final String label;

  /// '#rrggbb'.
  final String color;
  final String ink;
  final String monogram;
}

Map<String, Object>? brandById(Object? id) {
  if (id is! String || id.isEmpty) return null;
  for (final b in kDebtBrands) {
    if (b['id'] == id) return b;
  }
  return null;
}

/// Deterministic, so a name always gets the same colour on every device.
Map<String, String> brandAutoColor(String name) {
  final s = name.toLowerCase().trim();
  var h = 0;
  for (var i = 0; i < s.length; i++) {
    h = (h * 31 + s.codeUnitAt(i)) & 0xFFFFFFFF;
  }
  return kBrandFallbackPalette[h % kBrandFallbackPalette.length];
}

const _monogramSkip = {'the', 'my', 'dan', 'and', 'sdn', 'bhd', 'berhad'};
final _notWord = RegExp(r'[^\p{L}\p{N}\s]', unicode: true);
final _spaces = RegExp(r'\s+');

/// Up to two characters: "Bank Islam" → "BI", "Atome" → "AT".
String brandMonogram(String name) {
  final words = name
      .replaceAll(_notWord, ' ')
      .split(_spaces)
      .where((w) => w.isNotEmpty && !_monogramSkip.contains(w.toLowerCase()))
      .toList();
  if (words.isEmpty) {
    final bare = name.trim();
    return bare.isEmpty ? '?' : bare.substring(0, 1).toUpperCase();
  }
  if (words.length == 1) {
    final w = words.first;
    return (w.length > 2 ? w.substring(0, 2) : w).toUpperCase();
  }
  return (words[0][0] + words[1][0]).toUpperCase();
}

final _hex = RegExp(
  r'^#([0-9a-f]{2})([0-9a-f]{2})([0-9a-f]{2})$',
  caseSensitive: false,
);

/// Black or white ink for a colour the person picked (relative luminance).
String brandInkFor(String hex) {
  final m = _hex.firstMatch(hex);
  if (m == null) return '#ffffff';
  double lin(String v) {
    final c = int.parse(v, radix: 16) / 255;
    return c <= 0.03928
        ? c / 12.92
        : math.pow((c + 0.055) / 1.055, 2.4).toDouble();
  }

  final l = 0.2126 * lin(m[1]!) + 0.7152 * lin(m[2]!) + 0.0722 * lin(m[3]!);
  return l > 0.45 ? '#17181a' : '#ffffff';
}

BrandLook brandResolve(Json d) {
  final name = '${d['name'] ?? ''}';
  final brand = brandById(d['brand']);
  final c = d['color'];
  final custom = c is String && _hex.hasMatch(c) ? c : '';
  final auto = brandAutoColor(name);
  return BrandLook(
    id: brand == null ? '' : brand['id'] as String,
    label: brand == null ? name : brand['name'] as String,
    color: brand != null
        ? brand['color'] as String
        : (custom.isNotEmpty ? custom : auto['color']!),
    ink: brand != null
        ? brand['ink'] as String
        : (custom.isNotEmpty ? brandInkFor(custom) : auto['ink']!),
    monogram: brandMonogram(brand == null ? name : brand['name'] as String),
  );
}
