import 'dart:convert';
import 'dart:math';

import 'package:duitful/backup/cloud_backup.dart';
import 'package:duitful/backup/cloud_card.dart';
import 'package:duitful/backup/drive_transport.dart';
import 'package:duitful/backup/icloud_transport.dart';
import 'package:duitful/data/local_store.dart';
import 'package:duitful/data/vault.dart';
import 'package:duitful/data/vault_crypto.dart';
import 'package:duitful/theme/theme.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

Future<VaultKey> fastDerive(String p, String s) =>
    VaultKey.derive(p, s, rounds: 1000);

/// A provider that keeps the backup in memory.
class FakeCloud extends CloudTransport {
  FakeCloud(this.id, {this.on = true});
  @override
  final String id;
  bool on;
  Map<String, Object?>? record;
  Map<String, String>? props;
  int uploads = 0;
  bool fail = false;

  @override
  String get name => id == 'icloud' ? 'iCloud' : 'Google Drive';
  @override
  bool get configured => true;
  @override
  bool get signedIn => on;
  @override
  CloudStatus get status => const CloudStatus();
  @override
  Future<CloudMeta?> remoteMeta() async => props == null
      ? null
      : CloudMeta(lastEditedAt: props!['lastEditedAt'] ?? '');
  @override
  Future<void> upload(Map<String, Object?> r, Map<String, String> p) async {
    if (fail) throw Exception('offline');
    uploads++;
    record = r;
    props = p;
  }

  @override
  Future<Map<String, Object?>?> download() async => record;
}

class FakeBridge implements ICloudBridge {
  String? data;
  bool available = true;
  @override
  Future<Map<Object?, Object?>> status() async => {
    'available': available,
    'reason': available ? '' : 'no-account',
  };
  @override
  Future<String?> read() async => data;
  @override
  Future<void> write(String d) async => data = d;
}

class FakeAuth implements DriveAuth {
  @override
  bool get available => true;
  @override
  Future<String?> restore() async => 'ali@example.com';
  @override
  Future<String> signIn() async => 'ali@example.com';
  @override
  Future<void> signOut() async {}
  @override
  Future<Map<String, String>> headers() async => {'Authorization': 'Bearer t'};
}

void main() {
  late MemoryLocalStore store;
  late DateTime now;

  Future<VaultController> vaultWith(String code) async {
    final v = VaultController(
      store: store,
      derive: fastDerive,
      clock: () => now,
      random: Random(3),
    );
    await v.boot();
    await v.setup(code, code);
    return v;
  }

  setUp(() {
    store = MemoryLocalStore();
    now = DateTime.utc(2026, 12, 10, 9);
  });

  test('automatic backup is Pro, after 5 s; Back up now is free', () async {
    final v = await vaultWith('1357');
    final drive = FakeCloud('drive');
    final cb = CloudBackup(
      vault: v,
      transports: [drive],
      clock: () => now,
      debounce: const Duration(milliseconds: 20),
    );
    await v.save();
    expect(cb.uploadPending, isFalse); // free: nothing automatic
    await cb.upload();
    expect(drive.uploads, 0);
    await cb.upload(only: 'drive');
    expect(drive.uploads, 1);
    expect(drive.props!['schema'], '1');
    expect(drive.props!['lastEditedAt'], v.state.raw['lastEditedAt']);
    expect(drive.record!['salt'], isA<String>());

    v.state.raw['pro'] = true;
    await v.save();
    await v.save(); // coalesced
    expect(cb.uploadPending, isTrue);
    await Future<void>.delayed(const Duration(milliseconds: 60));
    expect(drive.uploads, 2);

    // Its switch off: no automatic upload.
    await cb.setAuto('drive', false);
    await Future<void>.delayed(const Duration(milliseconds: 60));
    expect(drive.uploads, 2);
  });

  test('one provider failing still backs up to the other', () async {
    final v = await vaultWith('1357');
    final ic = FakeCloud('icloud')..fail = true;
    final dr = FakeCloud('drive');
    final cb = CloudBackup(vault: v, transports: [ic, dr], clock: () => now);
    v.state.raw['pro'] = true;
    await expectLater(cb.upload(), throwsException);
    expect(dr.uploads, 1);
  });

  test('a newer backup is offered; an older one gets this copy', () async {
    final v = await vaultWith('1357');
    await v.save();
    final dr = FakeCloud('drive');
    final cb = CloudBackup(
      vault: v,
      transports: [dr],
      clock: () => now,
      debounce: const Duration(milliseconds: 10),
    );
    v.state.raw['pro'] = true;
    // Empty provider: push.
    expect(await cb.checkAfterUnlock(), isNull);
    expect(cb.uploadPending, isTrue);
    await Future<void>.delayed(const Duration(milliseconds: 40));
    expect(dr.uploads, 1);
    // Someone edited later on another phone.
    dr.props = {...dr.props!, 'lastEditedAt': '2027-01-01T00:00:00.000Z'};
    final newer = await cb.checkAfterUnlock();
    expect(newer?.transport, dr);
    expect(newer?.lastEditedAt, '2027-01-01T00:00:00.000Z');
    // iCloud with its switch off isn't looked at.
    v.state.raw['icloudBackup'] = false;
    final ic = FakeCloud('icloud')
      ..props = {'lastEditedAt': '2028-01-01T00:00:00.000Z'};
    final cb2 = CloudBackup(vault: v, transports: [ic], clock: () => now);
    expect(await cb2.checkAfterUnlock(), isNull);
  });

  test('restore: another passcode is asked, then kept under ours', () async {
    // A backup made on another phone with passcode 2468.
    final other = await vaultWith('2468');
    other.state.raw['income'] = [
      {'id': 'i1', 'name': 'Salary', 'amount': 4200, 'month': '2026-12'},
    ];
    await other.save();
    final otherRec = jsonDecode((await other.encryptedRecord())!) as Map;

    store = MemoryLocalStore();
    final v = await vaultWith('1357');
    final dr = FakeCloud('drive')..record = otherRec.cast<String, Object?>();
    final cb = CloudBackup(vault: v, transports: [dr], clock: () => now);
    expect(await cb.restore('drive'), RestoreOutcome.needsPasscode);
    expect(
      await cb.restore('drive', passcode: '0000'),
      RestoreOutcome.needsPasscode,
    );
    expect(
      await cb.restore('drive', passcode: '2468'),
      RestoreOutcome.restored,
    );
    expect(v.state.raw['income'], isNotEmpty);
    // Stored again under this phone's passcode.
    expect(await v.passcodeMatches('1357'), isTrue);
    expect(await v.passcodeMatches('2468'), isFalse);
    dr.record = null;
    expect(await cb.restore('drive'), RestoreOutcome.none);
  });

  test('a backup from a vault without a passcode opens by itself', () async {
    final open = VaultController(
      store: store,
      derive: fastDerive,
      clock: () => now,
      random: Random(5),
    );
    await open.boot();
    await open.setup(kOpenPasscode, kOpenPasscode, open: true);
    open.state.raw['currency'] = 'SGD';
    await open.save();
    final rec = jsonDecode((await open.encryptedRecord())!) as Map;
    store = MemoryLocalStore();
    final v = await vaultWith('1357');
    final cb = CloudBackup(
      vault: v,
      transports: [FakeCloud('icloud')..record = rec.cast<String, Object?>()],
      clock: () => now,
    );
    expect(await cb.restore('icloud'), RestoreOutcome.restored);
    expect(v.state.raw['currency'], 'SGD');
  });

  test('iCloud keeps the Capacitor app\'s body', () async {
    final bridge = FakeBridge()
      ..data = jsonEncode({
        'schema': 1,
        'savedAt': '2026-11-30T10:00:00.000Z',
        'appProperties': {'lastEditedAt': '2026-11-30T09:59:00.000Z'},
        'record': {'v': 1, 'salt': 's', 'iv': 'i', 'cipher': 'c'},
      });
    final ic = ICloudTransport(
      bridge: bridge,
      store: store,
      supported: true,
      clock: () => now,
    );
    await ic.refresh();
    expect(ic.signedIn, isTrue);
    expect((await ic.remoteMeta())!.lastEditedAt, '2026-11-30T09:59:00.000Z');
    expect((await ic.download())!['cipher'], 'c');

    await ic.upload({'v': 1, 'salt': 'a'}, {'lastEditedAt': 'x'});
    final body = jsonDecode(bridge.data!) as Map;
    expect(body['schema'], 1);
    expect(body['savedAt'], '2026-12-10T09:00:00.000Z');
    expect(body['appProperties'], {'lastEditedAt': 'x'});
    expect(body['record'], {'v': 1, 'salt': 'a'});
    expect(ic.status.lastSyncedAt, '2026-12-10T09:00:00.000Z');

    bridge.available = false;
    await ic.refresh();
    expect(ic.signedIn, isFalse);
    expect(ic.unavailableReason, 'no-account');
    // Android has no iCloud.
    final none = ICloudTransport(
      bridge: bridge,
      store: store,
      supported: false,
    );
    expect(none.configured, isFalse);
  });

  test('Drive: one file in appDataFolder, created then updated', () async {
    final seen = <http.BaseRequest>[];
    final bodies = <String>[];
    String? fileId;
    final client = MockClient((req) async {
      seen.add(req);
      bodies.add(req.body);
      final u = req.url.toString();
      if (u.contains('/drive/v3/files?spaces=appDataFolder')) {
        return http.Response(
          jsonEncode({
            'files': [
              if (fileId != null) {'id': fileId},
            ],
          }),
          200,
        );
      }
      if (u.contains('/upload/drive/v3/files')) {
        fileId = 'F1';
        return http.Response(jsonEncode({'id': 'F1'}), 200);
      }
      if (u.endsWith('alt=media')) {
        return http.Response(jsonEncode({'v': 1, 'salt': 'z'}), 200);
      }
      if (u.contains('/drive/v3/files/F1?')) {
        return http.Response(
          jsonEncode({
            'id': 'F1',
            'appProperties': {'lastEditedAt': '2026-12-01T00:00:00Z'},
          }),
          200,
        );
      }
      return http.Response('', 404);
    });
    final d = DriveTransport(
      auth: FakeAuth(),
      store: store,
      client: client,
      clock: () => now,
      random: Random(1),
    );
    await d.signIn();
    expect(d.accountEmail, 'ali@example.com');
    await d.upload({'v': 1, 'salt': 'q'}, {'lastEditedAt': 'L', 'schema': '1'});
    final create = seen.last;
    expect(create.method, 'POST');
    expect(create.headers['Authorization'], 'Bearer t');
    expect(create.headers['Content-Type'], startsWith('multipart/related'));
    expect(bodies.last, contains('"name":"duitful-backup.enc"'));
    expect(bodies.last, contains('"parents":["appDataFolder"]'));
    expect(bodies.last, contains('"lastEditedAt":"L"'));
    expect(bodies.last, contains('{"v":1,"salt":"q"}'));

    await d.upload({'v': 1}, {'lastEditedAt': 'M'});
    expect(seen.last.method, 'PATCH');
    expect(seen.last.url.path, endsWith('/files/F1'));
    expect(bodies.last, isNot(contains('"name"')));

    expect((await d.remoteMeta())!.lastEditedAt, '2026-12-01T00:00:00Z');
    expect((await d.download())!['salt'], 'z');
    expect(d.status.lastSyncedAt, '2026-12-10T09:00:00.000Z');

    // Connected again on the next start.
    final again = DriveTransport(
      auth: FakeAuth(),
      store: store,
      client: client,
    );
    await again.refresh();
    expect(again.signedIn, isTrue);
    await d.signOut();
    final gone = DriveTransport(auth: FakeAuth(), store: store, client: client);
    await gone.refresh();
    expect(gone.signedIn, isFalse);
  });

  testWidgets('the card: free sees the Pro line, Back up now works', (
    tester,
  ) async {
    late VaultController v;
    late CloudBackup cb;
    late FakeCloud dr;
    await tester.runAsync(() async {
      v = await vaultWith('1357');
      dr = FakeCloud('drive');
      cb = CloudBackup(
        vault: v,
        transports: [FakeCloud('icloud', on: false), dr],
        clock: () => now,
      );
    });
    await tester.pumpWidget(
      MaterialApp(
        theme: buildDuitfulTheme(Brightness.light),
        home: Scaffold(
          body: SingleChildScrollView(
            child: CloudBackupCard(cloud: cb, now: now),
          ),
        ),
      ),
    );
    expect(find.byKey(const Key('drive-pro-hint')), findsOneWidget);
    expect(find.byKey(const Key('icloud-why')), findsOneWidget);
    expect(find.byKey(const Key('btn-icloud-recheck')), findsOneWidget);
    final auto = tester.widget<SwitchListTile>(
      find.byKey(const Key('drive-auto')),
    );
    expect(auto.onChanged, isNull);
    await tester.runAsync(() async {
      await tester.tap(find.byKey(const Key('btn-drive-now')));
      await Future<void>.delayed(const Duration(milliseconds: 50));
    });
    await tester.pump();
    expect(dr.uploads, 1);
    expect(find.text('Backed up to Google Drive.'), findsOneWidget);
  });
}
