import 'package:duitful/money.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  // The web app's Intl.NumberFormat("en-MY", MYR) output, no-break space.
  test('formats ringgit like en-MY', () {
    expect(formatRm(123450), 'RM${nbsp}1,234.50');
    expect(formatRm(-1200), '-RM${nbsp}12.00');
    expect(formatRm(0), 'RM${nbsp}0.00');
    expect(formatRm(123456789), 'RM${nbsp}1,234,567.89');
    expect(formatRm(5), 'RM${nbsp}0.05');
  });

  test('short form drops .00 only', () {
    expect(formatRmShort(10400), 'RM${nbsp}104');
    expect(formatRmShort(10450), 'RM${nbsp}104.50');
  });

  test('splits the balance into currency, whole and cents', () {
    final p = MoneyParts.of(-210650);
    expect(p.prefix, '-RM$nbsp');
    expect(p.whole, '2,106');
    expect(p.cents, '.50');
  });
}
