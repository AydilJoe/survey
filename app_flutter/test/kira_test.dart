import 'package:duitful/data/state.dart';
import 'package:duitful/data/vault.dart';
import 'package:duitful/kira/kira.dart';
import 'package:duitful/kira/kira_seasons.dart';
import 'package:duitful/main.dart';
import 'package:duitful/theme/theme.dart';
import 'package:duitful/theme/tokens.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

Future<VaultController> pumpAt(
  WidgetTester tester,
  DateTime now, {
  bool pro = false,
}) async {
  tester.view.devicePixelRatio = 3;
  tester.view.physicalSize = const Size(360 * 3, 780 * 3);
  addTearDown(tester.view.reset);
  final st = DuitfulState.empty();
  if (pro) st.raw['pro'] = true;
  final v = VaultController.unlocked(st);
  await tester.pumpWidget(DuitfulApp(vault: v, now: now));
  await tester.pumpAndSettle();
  return v;
}

void main() {
  group('kiraSvgString (kira.js kiraSvg)', () {
    String svg(String mood, {bool ai = false, String? day}) => kiraSvgString(
      mood,
      c: DuitfulColors.light,
      dark: false,
      ai: ai,
      season: day == null ? null : kiraSeasonFor(day),
    );

    test('the sempoa draws only for the on-device AI', () {
      expect(svg('counting'), isNot(contains('kira-sp-back')));
      expect(svg('counting'), svg('happy'));
      expect(svg('counting', ai: true), contains('<rect'));
    });

    test('every class becomes an inline style', () {
      for (final m in kKiraMoodNames) {
        expect(svg(m, ai: true), isNot(contains('class=')), reason: m);
      }
      expect(svg('happy', day: '2026-12-25'), isNot(contains('class=')));
    });

    test('a calm season never parties; Christmas gets the santa hat', () {
      // 1 Mar 2026 is Ramadan: party turns proud, no confetti.
      expect(svg('party', day: '2026-03-01'), svg('proud', day: '2026-03-01'));
      final xmas = svg('happy', day: '2026-12-25');
      expect(xmas, contains('#c8322b')); // kf-red
      expect(xmas.length, greaterThan(svg('happy').length));
    });
  });

  testWidgets("Kira's story: no hat, not even at Christmas", (tester) async {
    Future<BytesLoader> face(String mood, DateTime day) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: buildDuitfulTheme(Brightness.light),
          home: KiraScope(
            festive: true,
            today: day,
            child: KiraFace(mood: mood),
          ),
        ),
      );
      await tester.pump();
      return tester.widget<SvgPicture>(find.byType(SvgPicture)).bytesLoader;
    }

    String drawn(BytesLoader l) => (l as SvgStringLoader).provideSvg(null);
    for (final m in ['happy', 'proud', 'worried', 'party']) {
      final plain = drawn(await face(m, DateTime(2026, 7, 8)));
      expect(drawn(await face(m, DateTime(2026, 12, 25))), plain, reason: m);
      expect(plain, isNot(contains('M24 6l8-18 8 18z')), reason: m);
    }
  });

  testWidgets('Christmas: the greeting shows once, ✕ puts it away', (
    tester,
  ) async {
    final v = await pumpAt(tester, DateTime(2026, 12, 25, 9));
    expect(find.byKey(const Key('kira-greet')), findsOneWidget);
    expect(find.text('Merry Christmas'), findsOneWidget);
    // One Kira on Home: the greeting has it, so Today's line doesn't.
    expect(find.byKey(const Key('today-kira')), findsNothing);
    expect(v.kiraGreet.seen['christmas-2026-12-25'], '2026-12-25');
    await tester.tap(find.byKey(const Key('kira-greet-close')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('kira-greet')), findsNothing);
    expect(v.kiraGreet.seen['christmas-2026-12-25'], 'x');
    expect(find.byKey(const Key('today-kira')), findsOneWidget);
  });

  testWidgets('a greeting seen yesterday stays away', (tester) async {
    tester.view.devicePixelRatio = 3;
    tester.view.physicalSize = const Size(360 * 3, 780 * 3);
    addTearDown(tester.view.reset);
    final v = VaultController.unlocked(DuitfulState.empty());
    v.kiraGreet.seen['christmas-2026-12-25'] = '2026-12-24';
    await tester.pumpWidget(
      DuitfulApp(vault: v, now: DateTime(2026, 12, 25, 9)),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('kira-greet')), findsNothing);
  });

  testWidgets('Festive Kira off: no greeting', (tester) async {
    tester.view.devicePixelRatio = 3;
    tester.view.physicalSize = const Size(360 * 3, 780 * 3);
    addTearDown(tester.view.reset);
    final v = VaultController.unlocked(DuitfulState.empty());
    v.festiveKira = false;
    await tester.pumpWidget(
      DuitfulApp(vault: v, now: DateTime(2026, 12, 25, 9)),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('kira-greet')), findsNothing);
  });

  testWidgets('Free: Kira beside Today; a Kira tier: on the bubble', (
    tester,
  ) async {
    await pumpAt(tester, DateTime(2026, 12, 10, 9));
    expect(find.byKey(const Key('today-kira')), findsOneWidget);
    expect(find.byKey(const Key('bubble-kira')), findsNothing);
  });

  testWidgets('Pro: the bubble is Kira and Today leaves her out', (
    tester,
  ) async {
    await pumpAt(tester, DateTime(2026, 12, 10, 9), pro: true);
    expect(find.byKey(const Key('bubble-kira')), findsOneWidget);
    expect(find.byKey(const Key('today-kira')), findsNothing);
  });
}
