// Split from a receipt scan (splitStartScan / splitApplyScan): the scan sheet
// says "Use in split", and its answer fills the composer, not a spend.
// Synthetic receipts only.
import 'package:duitful/data/sample.dart';
import 'package:duitful/data/state.dart';
import 'package:duitful/data/vault.dart';
import 'package:duitful/main.dart';
import 'package:duitful/scan/phone_kit.dart';
import 'package:duitful/scan/receipt_scan.dart';
import 'package:duitful/split/split_compose.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

final now = DateTime(2026, 12, 10, 9);

class FakeKit implements PhoneKit {
  FakeKit(this.text);
  String text;
  @override
  Future<OcrResult?> recognizeText(String path) async =>
      OcrResult(text, const []);

  @override
  Future<ScanOutcome> scanDocument({int pages = 1}) async =>
      const ScanPages(['/nowhere/page.jpg']);
}

const receipt =
    'KEDAI MAKAN CONTOH\nDate: 05/12/2026\nNasi lemak 12.00\n'
    'Teh tarik 2.50\nRoti canai 3.50\nSubtotal 18.00\nTOTAL 18.00\n'
    'CASH 20.00\nCHANGE 2.00';

Future<DuitfulState> pumpDebts(WidgetTester tester) async {
  tester.view.devicePixelRatio = 3;
  tester.view.physicalSize = const Size(360 * 3, 3200 * 3);
  addTearDown(tester.view.reset);
  final st = sampleState(now);
  await tester.pumpWidget(
    DuitfulApp(vault: VaultController.unlocked(st), now: now),
  );
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const Key('tab-debts')));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const Key('debts-side-lent')));
  await tester.pumpAndSettle();
  return st;
}

Future<void> tapKey(WidgetTester tester, String key) async {
  await tester.ensureVisible(find.byKey(Key(key)));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(Key(key)));
  await tester.pumpAndSettle();
}

String textOf(WidgetTester tester, String key) =>
    tester.widget<TextField>(find.byKey(Key(key))).controller!.text;

void main() {
  late FakeKit kit;
  setUp(() {
    kit = FakeKit(receipt);
    phoneKit = kit;
    photoPicker = () async => null;
  });
  tearDown(() => phoneKit = const ChannelPhoneKit());

  testWidgets('by person: total, title and date come from the scan', (
    tester,
  ) async {
    final st = await pumpDebts(tester);
    final spends = st.dailyExpenses.length;
    await tapKey(tester, 'split-compose');
    await tapKey(tester, 'split-scan');
    expect(find.text('Scan receipt to split'), findsOneWidget);
    expect(find.text('Use in split'), findsOneWidget);
    await tapKey(tester, 'scan-apply');
    expect(find.byKey(const Key('scan-dialog')), findsNothing);
    expect(find.byKey(const Key('split-sheet')), findsOneWidget);
    expect(textOf(tester, 'split-total'), '18.00');
    expect(textOf(tester, 'split-title'), 'Kedai Makan Contoh');
    expect(st.dailyExpenses.length, spends, reason: 'no spend from the scan');
    expect((st.raw['ocrUsage'] as Map)['scans'], 1);
  });

  testWidgets('by item: the lines become item rows, everyone ticked', (
    tester,
  ) async {
    await pumpDebts(tester);
    await tapKey(tester, 'split-compose');
    await tapKey(tester, 'split-method-item');
    await tapKey(tester, 'split-scan');
    await tapKey(tester, 'scan-apply');
    expect(
      find.text('3 items read — check them before you split'),
      findsOneWidget,
    );
    await tapKey(tester, 'split-next');
    expect(find.text('Nasi lemak'), findsOneWidget);
    expect(find.text('Roti canai'), findsOneWidget);
  });

  test('applyScan keeps a category already chosen and a bad date out', () {
    final d = SplitDraft(date: '2026-12-10', category: 'Groceries');
    final n = d.applyScan(
      amount: 42.5,
      vendor: '  Kedai   Contoh ',
      date: '12/05',
      category: 'Food',
      raw: '',
    );
    expect(n, isNull);
    expect(d.total, 42.5);
    expect(d.title, 'Kedai Contoh');
    expect(d.category, 'Groceries');
    expect(d.date, '2026-12-10');
  });

  test('by item with no readable lines says so (0 items)', () {
    final d = SplitDraft(date: '2026-12-10', method: SplitMethod.item);
    expect(
      d.applyScan(amount: 0, vendor: '', date: '', category: '', raw: 'x'),
      0,
    );
    expect(d.items, isEmpty);
  });
}
