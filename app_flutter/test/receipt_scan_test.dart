// Scan receipt from the bubble, end to end with a fake phone kit.
import 'package:duitful/data/sample.dart';
import 'package:duitful/data/state.dart';
import 'package:duitful/data/vault.dart';
import 'package:duitful/main.dart';
import 'package:duitful/scan/phone_kit.dart';
import 'package:duitful/scan/receipt_scan.dart';
import 'package:duitful/scan/scan_data.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

final now = DateTime(2026, 11, 6, 9);

class FakeKit implements PhoneKit {
  FakeKit(this.text, {this.scan});
  String text;
  ScanOutcome? scan;
  int reads = 0;
  @override
  Future<OcrResult?> recognizeText(String path) async {
    reads++;
    return OcrResult(text, const []);
  }

  @override
  Future<ScanOutcome> scanDocument({int pages = 1}) async =>
      scan ?? const ScanPages(['/nowhere/page.jpg']);
}

const receipt =
    'KEDAI MAKAN SERI\nDate: 05/11/2026\nNasi lemak 12.00\n'
    'Teh tarik 2.50\nSubtotal 14.50\nTOTAL 14.50\nCASH 20.00\nCHANGE 5.50';

Future<DuitfulState> pumpApp(
  WidgetTester tester, {
  void Function(Json)? edit,
}) async {
  tester.view.devicePixelRatio = 3;
  tester.view.physicalSize = const Size(360 * 3, 780 * 3);
  addTearDown(tester.view.reset);
  final st = sampleState(now);
  edit?.call(st.raw);
  await tester.pumpWidget(
    DuitfulApp(vault: VaultController.unlocked(st), now: now),
  );
  await tester.pumpAndSettle();
  return st;
}

Future<void> tapScan(WidgetTester tester) async {
  await tester.tap(find.byKey(const Key('kira-bubble')));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const Key('radial-scan')));
  await tester.pumpAndSettle();
}

void main() {
  late FakeKit kit;
  setUp(() {
    kit = FakeKit(receipt);
    phoneKit = kit;
    photoPicker = () async => null;
  });
  tearDown(() => phoneKit = const ChannelPhoneKit());

  testWidgets('read, check, add: a spend on the printed date', (tester) async {
    final st = await pumpApp(tester);
    final before = (st.raw['dailyExpenses'] as List).length;
    await tapScan(tester);
    expect(find.byKey(const Key('scan-dialog')), findsOneWidget);
    final amount = tester.widget<TextField>(
      find.byKey(const Key('scan-amount')),
    );
    expect(amount.controller!.text, '14.50');
    expect(find.textContaining('Matches Total & cash'), findsOneWidget);
    expect(
      tester
          .widget<TextField>(find.byKey(const Key('scan-vendor')))
          .controller!
          .text,
      'Kedai Makan Seri',
    );
    expect(find.text('4 of 5 free scans left this month'), findsOneWidget);
    await tester.ensureVisible(find.byKey(const Key('scan-apply')));
    await tester.tap(find.byKey(const Key('scan-apply')));
    await tester.pumpAndSettle();
    final list = st.raw['dailyExpenses'] as List;
    expect(list.length, before + 1);
    final e = list.last as Map;
    expect(e['amount'], 14.5);
    expect(e['date'], '2026-11-05');
    expect(e['note'], 'Kedai Makan Seri');
    expect(e['category'], 'Food');
    expect(find.textContaining('Spending added'), findsOneWidget);
  });

  testWidgets('iPhone: scan with the camera or choose a photo', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    var picked = 0;
    photoPicker = () async {
      picked++;
      return '/nowhere/photo.jpg';
    };
    await pumpApp(tester);
    await tapScan(tester);
    expect(find.byKey(const Key('scan-source')), findsOneWidget);
    expect(find.text('Scan with camera'), findsOneWidget);
    await tester.tap(find.byKey(const Key('scan-source-photo')));
    await tester.pumpAndSettle();
    expect(picked, 1);
    expect(kit.reads, 1);
    expect(find.byKey(const Key('scan-dialog')), findsOneWidget);
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('iPhone: closing the choice scans nothing', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    final st = await pumpApp(tester);
    await tapScan(tester);
    await tester.tap(find.byKey(const Key('scan-source-close')));
    await tester.pumpAndSettle();
    expect(kit.reads, 0);
    expect(st.raw['ocrUsage'], isNot(containsPair('scans', 1)));
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('Android: the scanner opens straight away', (tester) async {
    await pumpApp(tester);
    await tapScan(tester);
    expect(find.byKey(const Key('scan-source')), findsNothing);
    expect(kit.reads, 1);
  });

  testWidgets('nothing readable: the scan is given back', (tester) async {
    kit.text = '';
    final st = await pumpApp(tester);
    await tapScan(tester);
    expect(find.byKey(const Key('scan-dialog')), findsNothing);
    expect(find.textContaining("Couldn't read this receipt"), findsOneWidget);
    expect((st.raw['ocrUsage'] as Map)['scans'], 0);
  });

  testWidgets('the sixth free scan opens the paywall instead', (tester) async {
    await pumpApp(
      tester,
      edit: (raw) {
        raw['ocrUsage'] = {'month': '2026-11', 'scans': kFreeOcrMonthly};
      },
    );
    await tapScan(tester);
    expect(kit.reads, 0);
    expect(find.byKey(const Key('scan-dialog')), findsNothing);
  });

  testWidgets('a total the receipt does not back is picked, not filled', (
    tester,
  ) async {
    kit.text = 'KEDAI\nRoti 3.00\nSubtotal 3.00\nTOTAL 4.00\nVISA 5.00';
    await pumpApp(tester);
    await tapScan(tester);
    final amount = tester.widget<TextField>(
      find.byKey(const Key('scan-amount')),
    );
    expect(amount.controller!.text, '');
    await tester.tap(find.byKey(const Key('scan-use-4.00')));
    await tester.pump();
    expect(amount.controller!.text, '4.00');
  });

  testWidgets('Retake scans again', (tester) async {
    await pumpApp(tester);
    await tapScan(tester);
    await tester.ensureVisible(find.byKey(const Key('scan-retake')));
    await tester.tap(find.byKey(const Key('scan-retake')));
    await tester.pumpAndSettle();
    expect(kit.reads, 2);
    expect(find.byKey(const Key('scan-dialog')), findsOneWidget);
  });
}
