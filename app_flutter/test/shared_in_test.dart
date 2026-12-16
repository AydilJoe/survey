// Share / Open with Duitful, with a fake phone side: a PDF opens the
// statement import, photos ask, and nothing is taken during the setup.
import 'dart:convert';
import 'dart:io';

import 'package:duitful/data/sample.dart';
import 'package:duitful/data/state.dart';
import 'package:duitful/data/vault.dart';
import 'package:duitful/main.dart';
import 'package:duitful/onboarding/setup_core.dart' show emptyOnboard;
import 'package:duitful/scan/phone_kit.dart';
import 'package:duitful/scan/receipt_scan.dart';
import 'package:duitful/share/shared_in.dart';
import 'package:duitful/statement/statement_read.dart';
import 'package:duitful/statement/statement_sheet.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'receipt_scan_test.dart' show FakeKit, receipt;
import 'statement_sheet_test.dart' show caseIndex, linesOf, cases;

final _now = DateTime(2026, 11, 6, 9);

class FakeShared implements SharedInSource {
  FakeShared(this.files);
  List<SharedFile> files;
  int takes = 0;
  VoidCallback? listener;

  @override
  set onShared(VoidCallback? f) => listener = f;

  @override
  Future<List<SharedFile>> take() async {
    takes++;
    final out = files;
    files = const [];
    return out;
  }
}

/// A real file in a temp folder, so the clean-up can be checked.
SharedFile _file(Directory dir, String name, String mime, [String body = 'x']) {
  final f = File('${dir.path}/$name')..writeAsStringSync(body);
  return (path: f.path, mime: mime, name: name);
}

Future<DuitfulState> _pump(
  WidgetTester tester, {
  void Function(Json)? edit,
}) async {
  tester.view.devicePixelRatio = 3;
  tester.view.physicalSize = const Size(390 * 3, 900 * 3);
  addTearDown(tester.view.reset);
  final st = sampleState(_now);
  edit?.call(st.raw);
  await tester.pumpWidget(
    DuitfulApp(vault: VaultController.unlocked(st), now: _now),
  );
  await tester.pumpAndSettle();
  return st;
}

void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('shared'));
  tearDown(() {
    sharedInSource = ChannelSharedIn();
    phoneKit = const ChannelPhoneKit();
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  });

  test('a PDF is a statement, photos ask, anything else is refused', () {
    SharedFile f(String name, String mime) =>
        (path: '/x/$name', mime: mime, name: name);
    expect(
      sharedRoute([f('a.jpg', 'image/jpeg'), f('s.pdf', 'application/pdf')]),
      SharedRoute.statement,
    );
    expect(sharedRoute([f('a.jpg', 'image/jpeg')]), SharedRoute.ask);
    expect(sharedRoute([f('n.txt', 'text/plain')]), SharedRoute.none);
  });

  testWidgets('a shared PDF opens the statement import, read at once', (
    tester,
  ) async {
    final i = caseIndex('maybankCard');
    final pdf = _file(dir, 'statement.pdf', 'application/pdf', 'file-$i.pdf');
    sharedInSource = FakeShared([pdf]);
    // Sync: real async file reads never finish inside a widget test.
    stmtReadBytes = (p) async => File(p).readAsBytesSync();
    stmtReadPdf = (data, {password}) async {
      final name = utf8.decode(data);
      final n = int.parse(RegExp(r'\d+').firstMatch(name)!.group(0)!);
      return StmtRead(linesOf(cases[n]));
    };
    await _pump(tester);
    expect(find.byKey(const Key('stmt-sheet')), findsOneWidget);
    expect(find.byKey(const Key('stmt-summary')), findsOneWidget);
    // The copy is gone once handled.
    await tester.tap(find.byKey(const Key('stmt-close')).first);
    await tester.pumpAndSettle();
    expect(File(pdf.path).existsSync(), isFalse);
  });

  testWidgets('a shared photo asks, then reads it as a receipt', (
    tester,
  ) async {
    final kit = FakeKit(receipt);
    phoneKit = kit;
    photoPicker = () async => null;
    final photo = _file(dir, 'IMG_1.jpg', 'image/jpeg');
    sharedInSource = FakeShared([photo]);
    final st = await _pump(tester);
    expect(find.byKey(const Key('shared-in')), findsOneWidget);
    expect(find.text('1 photo shared to Duitful.'), findsOneWidget);
    expect(find.text('A receipt'), findsOneWidget);
    await tester.tap(find.byKey(const Key('shared-in-receipt')));
    await tester.pumpAndSettle();
    expect(kit.reads, 1);
    expect(find.byKey(const Key('scan-dialog')), findsOneWidget);
    final before = (st.raw['dailyExpenses'] as List).length;
    await tester.ensureVisible(find.byKey(const Key('scan-apply')));
    await tester.tap(find.byKey(const Key('scan-apply')));
    await tester.pumpAndSettle();
    expect((st.raw['dailyExpenses'] as List).length, before + 1);
    expect(File(photo.path).existsSync(), isFalse);
  });

  testWidgets('something new while open is picked up', (tester) async {
    final fake = FakeShared(const []);
    sharedInSource = fake;
    await _pump(tester);
    expect(find.byKey(const Key('shared-in')), findsNothing);
    fake.files = [
      _file(dir, 'a.jpg', 'image/jpeg'),
      _file(dir, 'b.jpg', 'image/jpeg'),
    ];
    fake.listener!();
    await tester.pumpAndSettle();
    expect(find.text('2 photos shared to Duitful.'), findsOneWidget);
    expect(find.text('Receipts'), findsOneWidget);
    await tester.tap(find.byKey(const Key('shared-in-cancel')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('shared-in')), findsNothing);
  });

  testWidgets('a file Duitful does not open says so', (tester) async {
    sharedInSource = FakeShared([_file(dir, 'n.txt', 'text/plain')]);
    await _pump(tester);
    expect(find.text('Duitful opens PDFs and photos only.'), findsOneWidget);
  });

  testWidgets('nothing is taken while the first-run setup is open', (
    tester,
  ) async {
    final fake = FakeShared([_file(dir, 'a.jpg', 'image/jpeg')]);
    sharedInSource = fake;
    await _pump(tester, edit: (raw) => raw['onboard'] = emptyOnboard());
    expect(find.byKey(const Key('setup')), findsOneWidget);
    expect(fake.takes, 0);
  });
}
