import 'package:duitful/capture/capture_ai.dart';
import 'package:duitful/capture/capture_queue.dart';
import 'package:duitful/data/js.dart';
import 'package:duitful/data/state.dart' show Json;
import 'package:flutter_test/flutter_test.dart';

/// What the cards do with alerts read by a template: doubles, top ups and
/// other currencies. All alerts here are made up.
const mae = 'com.maybank2u.life';
const tng = 'my.com.tngdigital.ewallet';
const gw = 'com.google.android.apps.walletnfcrel';
const cimb = 'com.cimb.cimbocto';
final t0 = DateTime.utc(2026, 12, 20, 4);

class Desk {
  Desk([Json? extra]) : st = {'pendingTxns': <Json>[], ...?extra};
  final Json st;
  var n = 0, at = 0;
  late final book = CaptureBook(
    st,
    now: () => t0.add(Duration(seconds: at)),
    newId: () => 'i${++n}',
  );

  /// One alert, [sec] seconds after the start.
  bool say(String pkg, String text, {int sec = 0, String title = ''}) {
    at = sec;
    return book.captureByRules((
      pkg: pkg,
      title: title,
      text: text,
      postedAt: t0.add(Duration(seconds: sec)).millisecondsSinceEpoch,
    ));
  }

  List<Json> get cards => book.pending;
  String get kinds =>
      cards.map((p) => p['kind'] == null ? 'spend' : '${p['kind']}').join(' ');
}

String mbCard(String shop, [String rm = '50.00']) =>
    "You've just spent RM $rm at $shop with your MAYBANK VISA ending 1234. View your receipt now.";
String mbFpx(String who, [String rm = '50.00']) =>
    'Successful payment of RM$rm to $who on 20 Dec 2026 12:00:10. Did not perform this transaction? Please call 03-00000000. FPX ID: 0000000000000123';
const reload =
    "Your money is in! RM50.00 has been reloaded to your Touch 'n Go eWallet balance. Reference No. 0000000000000000000000000000000123";

void main() {
  test('the bank and Google Wallet make one card, either way round', () {
    for (final first in [true, false]) {
      final d = Desk();
      void bank(int s) => d.say(mae, mbCard('KFC BANGSAR MYS'), sec: s);
      void phone(int s) =>
          d.say(gw, 'RM50.00 with Maybank Visa ••1234', title: 'KFC', sec: s);
      if (first) {
        bank(0);
        phone(20);
      } else {
        phone(0);
        bank(20);
      }
      expect(d.cards, hasLength(1), reason: '$first');
      expect(d.cards.single['providerId'], 'maybank-mae');
      expect(d.cards.single['merchant'], startsWith('KFC BANGSAR'));
    }
  });

  test('a second real tap of the same amount keeps its own card', () {
    final d = Desk();
    d.say(mae, mbCard('KFC BANGSAR'));
    d.say(gw, 'RM50.00 with Maybank Visa', title: 'KFC', sec: 10);
    d.say(gw, 'RM50.00 with Other Card', title: 'SHELL', sec: 100);
    expect(d.cards, hasLength(2));
  });

  test('added before the second alert came: no new card', () {
    final d = Desk();
    d.say(mae, mbCard('KFC BANGSAR'));
    d.book.acceptSpend(d.cards.single['id'] as String);
    expect(
      d.say(gw, 'RM50.00 with Maybank Visa', title: 'KFC', sec: 40),
      isFalse,
    );
    expect(d.cards, isEmpty);
    expect((d.st['dailyExpenses'] as List), hasLength(1));
  });

  group('a wallet top up', () {
    test('joins the bank payment to the wallet, in any order', () {
      final twin = mbCard('FPX-CREDIT CARD-RPS KUALA LUMPUR MYS');
      final steps = <String, void Function(Desk, int)>{
        'reload': (d, s) => d.say(tng, reload, sec: s),
        'fpx': (d, s) => d.say(mae, mbFpx('TNG DIGITAL SDN BHD'), sec: s),
        'twin': (d, s) => d.say(mae, twin, sec: s),
      };
      for (final order in [
        ['reload', 'fpx'],
        ['fpx', 'reload'],
        ['reload', 'fpx', 'twin'],
        ['fpx', 'reload', 'twin'],
        ['twin', 'reload', 'fpx'],
        ['twin', 'fpx', 'reload'],
        ['reload', 'twin', 'fpx'],
        ['fpx', 'twin', 'reload'],
      ]) {
        final d = Desk();
        for (var i = 0; i < order.length; i++) {
          steps[order[i]]!(d, i * 15);
        }
        expect(d.kinds, 'move', reason: '$order');
        expect((d.cards.single['from'] as Map)['providerId'], 'maybank-mae');
        expect((d.cards.single['to'] as Map)['providerId'], 'tng');
      }
    });

    test('never swallows a shop or a friend of the same amount', () {
      var d = Desk();
      d.say(tng, reload);
      d.say(mae, mbCard('PETRONAS AMPANG'), sec: 240);
      expect(d.kinds, 'move spend');

      d = Desk();
      d.say(mae, mbCard('PETRONAS AMPANG'));
      d.say(tng, reload, sec: 60);
      d.say(mae, mbFpx('TNG DIGITAL SDN BHD'), sec: 70);
      expect(d.kinds, 'spend move');
      expect(d.cards.first['merchant'], startsWith('PETRONAS'));

      d = Desk();
      d.say(
        cimb,
        'CIMB: FPX Payment RM50.00 to GPAY NETWORK accepted on 20-Dec-2026, 12:00:10.',
      );
      d.say(
        tng,
        'SITI AMINAH has transferred RM 50.00 to you. Tap here to check the transaction details.',
        title: "You've received money!",
        sec: 60,
      );
      expect(d.cards.where((p) => p['kind'] == 'income'), hasLength(1));
    });

    test('confirmed before the bank spoke: no spend after it', () {
      final d = Desk();
      d.say(tng, reload);
      d.book.acceptMove(d.cards.single['id'] as String);
      d.say(mae, mbFpx('TNG DIGITAL SDN BHD'), sec: 30);
      expect(d.cards, isEmpty);
      // Only the one: the next top up of the same amount is its own.
      d.say(mae, mbFpx('TNG DIGITAL SDN BHD'), sec: 300);
      expect(d.cards, hasLength(1));
    });

    test('"Not a move" stays apart', () {
      final d = Desk();
      d.say(tng, reload);
      d.say(mae, mbFpx('TNG DIGITAL SDN BHD'), sec: 10);
      d.book.splitMove(d.cards.single['id'] as String);
      d.say(mae, mbFpx('TNG DIGITAL SDN BHD'), sec: 12);
      expect(d.kinds, 'spend income');
    });
  });

  group('another currency', () {
    test('is never booked as ringgit', () {
      final d = Desk();
      d.say(
        mae,
        mbCard('KEDAI CONTOH SG').replaceFirst('RM 50.00', 'SGD 12.70'),
      );
      final p = d.cards.single;
      expect(p['currency'], 'SGD');
      expect(jsNumber(p['amount']), 12.7);
      expect(d.book.acceptSpend(p['id'] as String), isNull);
      expect(d.cards, hasLength(1));
      expect(d.st['dailyExpenses'], isNull);
    });

    test('is home for someone who keeps the app in it', () {
      final d = Desk({'currency': 'SGD'});
      d.say(gw, r'$8.80 with DBS Visa', title: 'KOPI CONTOH');
      final p = d.cards.single;
      expect(p['currency'], 'SGD');
      expect(d.book.acceptSpend(p['id'] as String), isNotNull);
    });

    test('the entity reader refuses it', () {
      final d = Desk();
      final ok = d.book.queueFromEntities(
        (
          pkg: 'com.mbb.malaysia.android',
          title: '',
          text: r'S$12.70 purchase KOPI',
          postedAt: 0,
        ),
        [
          {'text': '12.70', 'currency': r'S$'},
        ],
      );
      expect(ok, isFalse);
    });

    test('two currencies never pair', () {
      final d = Desk();
      d.say(tng, 'You have successfully transferred RM 50.00 to ALI BIN ABU.');
      d.say('com.dbs.dbspaylah', r'SITI AMINAH has sent you S$50.00.', sec: 20);
      expect(d.kinds, 'spend income');
    });
  });

  test('a known alert that is not money is not handed to the AI', () {
    const d = (
      pkg: tng,
      title: 'Cash In Successful',
      text: 'You have successfully cashed in RM11.50 into your GO+ account.',
      postedAt: 0,
    );
    final desk = Desk();
    expect(desk.book.captureByRules(d), isFalse);
    expect(CaptureBook.settled(d), isTrue);
    expect(CaptureBook.whyNot(d), 'known alert, not a payment');
  });

  test('real money beside words about later is still read', () {
    for (final (text, amount) in [
      (
        'RM50.00 has been credited to your account. Funds can be withdrawn immediately.',
        50,
      ),
      (
        'You have paid RM50.00 to KFC. The shop will be paid in 3 days.',
        50,
      ),
      ('RM50.00 was debited for KEDAI. A fee of RM1.00 will be charged.', 50),
      (
        'Your payment of RM30.00 to UNIFI is successful. Being processed by UNIFI.',
        30,
      ),
    ]) {
      final d = Desk();
      expect(
        d.say('com.rhbgroup.rhbmobilebanking', text),
        isTrue,
        reason: text,
      );
      expect(jsNumber(d.cards.single['amount']), amount, reason: text);
    }
  });

  test('one bank\'s app is not another\'s', () {
    final d = Desk({
      'wallets': [
        {
          'id': 'w1',
          'name': 'BCA',
          'type': 'bank',
          'apps': ['com.bca'],
        },
      ],
    });
    expect(d.book.walletForPkg('com.bcadigital.blu'), isNull);
    expect(d.book.walletForPkg('com.bca'), isNotNull);
  });
}
