import 'package:duitful/home/home_screen.dart' show pageColumns;
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('card columns follow the web grid', () {
    expect(pageColumns(390, 390), 1); // phone
    expect(pageColumns(476, 396), 1); // iPhone Duo outer, rail beside
    expect(pageColumns(820, 740), 2); // iPad Air portrait
    expect(pageColumns(1180, 948), 2); // iPad Air landscape, capped at 2
    expect(pageColumns(1440, 1184), 3); // wide screen
  });
}
