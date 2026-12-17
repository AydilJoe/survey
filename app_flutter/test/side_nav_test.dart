import 'package:duitful/shell/side_nav.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  // The web app's rule (folds/fold-lab.js navFor, app/styles.css v1.52).
  test('navFor picks the bar, rail or sidebar like the web app', () {
    expect(navFor(390, 844), NavMode.bottom); // iPhone upright
    expect(navFor(430, 932), NavMode.bottom); // Pro Max upright
    expect(navFor(412, 700), NavMode.bottom); // under 440: keeps the bar
    expect(navFor(476, 676), NavMode.rail); // iPhone Duo outer screen
    expect(navFor(540, 720), NavMode.bottom); // 720 tall is not short
    expect(navFor(820, 1180), NavMode.rail); // iPad Air upright
    expect(navFor(844, 390), NavMode.rail); // iPhone on its side
    expect(navFor(999, 700), NavMode.rail);
    expect(navFor(1000, 700), NavMode.sidebar);
    expect(navFor(1180, 820), NavMode.sidebar); // iPad Air on its side
  });

  test('sidebar widens from 1400px', () {
    expect(sidebarWidth(1180), 232);
    expect(sidebarWidth(1400), 256);
    expect(sideNavWidth(NavMode.rail, 820), kRailWidth);
    expect(sideNavWidth(NavMode.bottom, 390), 0);
  });
}
