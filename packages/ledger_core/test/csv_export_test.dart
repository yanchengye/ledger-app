import 'dart:convert';

import 'package:ledger_core/ledger_core.dart';
import 'package:test/test.dart';

LedgerEntry e({
  required String id,
  EntryType type = EntryType.expense,
  int cents = 1250,
  String category = 'food',
  String note = '',
  String payer = '小明',
  int occurredAt = 1797900000000,
}) {
  return LedgerEntry(
    id: id,
    ledgerId: 'l1',
    createdBy: 'u1',
    payerId: 'u1',
    payerName: payer,
    type: type,
    amountCents: cents,
    category: category,
    note: note,
    occurredAt: occurredAt,
    createdAt: occurredAt,
    updatedAt: occurredAt,
  );
}

void main() {
  test('CSV has a header row and one line per entry', () {
    final csv = buildEntriesCsv([
      e(id: '1', note: '午饭', cents: 3250),
      e(
        id: '2',
        type: EntryType.income,
        cents: 100000,
        category: 'salary',
        note: '工资',
        payer: '小红',
      ),
    ]);
    final lines = csv.trim().split('\n');
    expect(lines.first, '日期,时间,类型,分类,金额(元),备注,付款人');
    expect(lines, hasLength(3));
    expect(lines[1], contains(',支出,餐饮,32.50,午饭,小明'));
    expect(lines[2], contains(',收入,工资,1000.00,工资,小红'));
    expect(lines[1].split(',')[0], matches(RegExp(r'^\d{4}-\d{2}-\d{2}$')));
  });

  test('CSV quotes commas, quotes and newlines', () {
    expect(csvField('a,b'), '"a,b"');
    expect(csvField('say "hi"'), '"say ""hi"""');
    expect(csvField('line1\nline2'), '"line1\nline2"');
    expect(csvField('plain'), 'plain');
    expect(csvField(''), '');
  });

  test('CSV neutralises formula injection in text fields', () {
    expect(csvField('=SUM(A1)'), "'=SUM(A1)");
    expect(csvField('+1'), "'+1");
    expect(csvField('-1'), "'-1");
    expect(csvField('@cmd'), "'@cmd");
    final csv = buildEntriesCsv([e(id: 'x', note: '=HYPERLINK("http://evil")')]);
    expect(csv, contains("'=HYPERLINK"));
  });

  test('deleted entries are skipped and BOM bytes are produced', () {
    final deleted = e(id: 'd').copyWith(deletedAt: 1);
    final entries = [e(id: 'a'), deleted, e(id: 'b')];
    final csv = buildEntriesCsv(entries);
    expect(csv.trim().split('\n'), hasLength(3)); // header + 2 live rows
    final bytes = utf8CsvBytes(entries);
    expect(bytes.sublist(0, 3), [0xEF, 0xBB, 0xBF]);
    // 中文 survives UTF-8 encoding round trip.
    expect(utf8.decode(bytes.sublist(3)), startsWith('日期,时间'));
  });

  test('empty list still yields a valid header CSV', () {
    expect(buildEntriesCsv([]).trim(), '日期,时间,类型,分类,金额(元),备注,付款人');
  });
}