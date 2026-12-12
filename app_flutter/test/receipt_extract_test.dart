// The web's "receipt extraction" checks (tests/e2e.mjs, v1.55.2), same
// synthetic receipts, same answers.
import 'package:duitful/scan/receipt_extract.dart';
import 'package:duitful/scan/receipt_items.dart';
import 'package:flutter_test/flutter_test.dart';

const ny = [
  'NYONYA TINGKAT, BANGSAR UTAMA', 'NYONYA NOOK SDN BHD (1234567-X)', //
  'Lot 12, Jalan Telawi 3, Bangsar Baru', '59100 Kuala Lumpur',
  'Tel: 03-2201 1234', 'Date: 03/11/2026 Time: 13:05', 'Table: 12 Pax: 4',
  'Order No: 00123', '2 LS02 NYONYA ASAM LAKSA (18.90/ea) 37.80',
  '1 LS05 NASI KERABU AYAM PERCIK 26.90', '1 LS03 CHICKEN HOR FUN SOUP 19.90',
  '1 LS05 NASI KERABU AYAM PERCIK 26.90', '1 LS02 NYONYA ASAM LAKSA 18.90',
  '1 LS04 NASI LEMAK AYAM PENYET 20.90', '7 Qty', 'Subtotal 151.30',
  'SERVICE CHARGE (10%) 15.13', 'Bill rounding 0.02', 'Total (MYR) 166.45',
  'VISA 166.45', 'Change 0.00', 'Tax & Charges Summary',
  'Service Charge 10% Taxable 151.30 15.13', 'Thank you',
];

TotalChoice pick(String t) => receiptChooseTotal(receiptTotalCandidates(t));

void main() {
  final text = ny.join('\n');

  test('the Nyonya receipt: RM 166.45, all three agree, high', () {
    final ex = receiptExtract(text, today: '2026-11-06');
    expect(ex.total.value, 166.45);
    expect(ex.total.confidence, Confidence.high);
    expect(ex.total.agree, hasLength(3));
    expect(receiptAgreeLabel(ex.total), 'Matches Total & VISA');
    expect(ex.vendor.value, 'Nyonya Tingkat');
    expect(ex.date.value, '2026-11-03');
    expect(ex.category.value, 'Food');
    expect(ex.items.match, isTrue);
    expect(ex.items.basis, 'subtotal');
    expect(ex.items.sum, 151.3);
  });

  test('total selection', () {
    final two = pick(text.replaceFirst('VISA 166.45', 'VISA 196.45'));
    expect((two.value, two.confidence), (166.45, Confidence.medium));
    final none = pick(
      text
          .replaceFirst('Total (MYR) 166.45', 'Total (MYR) 166.48')
          .replaceFirst('VISA 166.45', 'VISA 196.45')
          .replaceFirst('Subtotal 151.30', 'Subtotal 154.30'),
    );
    expect(none.value, isNull);
    expect(none.confidence, Confidence.low);
    expect(none.candidates, hasLength(3));
    expect(pick('Nasi lemak 12.00\nSubtotal 12.00\nSST 6% 0.72').value, isNull);
    final only = pick('KEDAI\nRoti 3.00\nTOTAL 3.00');
    expect((only.value, only.confidence), (3.0, Confidence.medium));
    final cash = pick('KEDAI\nRoti 3.00\nTOTAL 18.50\nTUNAI 20.00\nBAKI 1.50');
    expect((cash.value, cash.confidence), (18.5, Confidence.medium));
    final tax = pick(
      'A 10.00\nSubtotal 10.00\nTOTAL 10.00\nCASH 10.00\nTax Summary\n'
      'Taxable 10.00 Total 99.00',
    );
    expect((tax.value, tax.confidence), (10.0, Confidence.high));
  });

  test('items vs subtotal: a gap is measured', () {
    final r = receiptItemsCheck('Roti 3.00\nTeh 2.00\nSubtotal 6.00\nTOTAL 6.00', 6);
    expect(r.match, isFalse);
    expect(r.off, -1);
  });

  test('vendor cleanup and saved shops', () {
    expect(
      [
        receiptVendor('OLD TOWN KOPITIAM SDN BHD (716269-X)\nNo 5 Jalan SS2/24\nTOTAL 12.00').value,
        receiptVendor('MYDIN MOHAMED HOLDINGS BERHAD\n(3184-H)\nTOTAL 12.00').value,
        receiptVendor('BANGS: AR UTAMA\nTOTAL 1.00', vendors: ['Bangsar Utama']).value,
        receiptVendor('NYONYA TINGKAT\nTOTAL 1.00', vendors: ['Nyonya Tingkat Bangsar']).value,
      ],
      ['Old Town Kopitiam', 'Mydin Mohamed', 'Bangsar Utama', 'Nyonya Tingkat'],
    );
  });

  test('category rules', () {
    expect(
      [
        receiptCategory('TNB\nBil Elektrik\nJumlah 120.00').value,
        receiptCategory('99 SPEED MART\nBeras 10kg 32.00\nTOTAL 32.00', vendor: '99 Speed Mart').value,
        receiptCategory('KEDAI X\nNasi lemak 12.00\nBill rounding 0.02\nTOTAL 12.00').value,
        receiptCategory('MAXIS BERHAD\nPostpaid 98.00').value,
        receiptCategory(
          'NYONYA TINGKAT\nTOTAL 1.00',
          vendor: 'Nyonya Tingkat',
          history: (v) => v == 'Nyonya Tingkat' ? 'Dates' : '',
        ).value,
      ],
      ['Bills', 'Groceries', 'Food', 'Bills', 'Dates'],
    );
  });

  test('items: the laksa row splits into two plates by its unit price', () {
    final r = splitParseReceiptItems(text);
    expect(r.items.where((i) => i.name == 'NYONYA ASAM LAKSA'), hasLength(3));
    expect(r.items.first.price, 18.9);
    expect(r.itemSum, 151.3);
  });

  test('rows rebuilt from word boxes: name and price on one row', () {
    final rows = splitReconstructRows(const [
      OcrWord('12.00', 300, 101, 340, 111),
      OcrWord('Nasi', 10, 100, 40, 110),
      OcrWord('lemak', 45, 102, 80, 112),
      OcrWord('Teh', 10, 130, 40, 140),
      OcrWord('2.50', 300, 131, 340, 141),
      OcrWord('T', 350, 131, 356, 141),
    ]);
    expect(rows.map((r) => r.text), ['Nasi lemak 12.00', 'Teh 2.50']);
  });

  test('a misread digit is near; two are not', () {
    expect(receiptDigitsNear(37.89, 37.80), isTrue);
    expect(receiptDigitsNear(26.23, 26.90), isFalse);
    expect(splitApportion(1000, [1, 1, 1]), [334, 333, 333]);
    expect(splitApportionOrganiser(1000, [1, 1, 1]), [334, 333, 333]);
  });
}
