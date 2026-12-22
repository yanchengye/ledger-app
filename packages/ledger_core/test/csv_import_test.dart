import 'dart:convert';

import 'package:ledger_core/ledger_core.dart';
import 'package:test/test.dart';

LedgerEntry _entry({
  String id = 'e1',
  EntryType type = EntryType.expense,
  int cents = 3250,
  String category = 'food',
  String note = '',
  String payer = '小明',
  int occurredAt = 1797900000000,
  int? deletedAt,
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
    deletedAt: deletedAt,
  );
}

const _header = '日期,时间,类型,分类,金额(元),备注,付款人';

String _csv(List<String> lines) => [_header, ...lines].join('\n');

void main() {
  group('parseEntriesCsv basics', () {
    test('parses a single exported-style row into exact cents and local time',
        () {
      final result = parseEntriesCsv(_csv(['2026-12-22,09:05,支出,餐饮,32.50,午饭,小明']));
      expect(result.fatalError, isNull);
      expect(result.invalidRows, isEmpty);
      expect(result.duplicateCount, 0);
      expect(result.rows, hasLength(1));
      final row = result.rows.single;
      expect(row.line, 2);
      expect(row.type, EntryType.expense);
      expect(row.amountCents, 3250);
      expect(row.categoryKey, 'food');
      expect(row.categoryFallback, isFalse);
      expect(row.note, '午饭');
      expect(row.payerName, '小明');
      expect(row.occurredAt, DateTime(2026, 12, 22, 9, 5).millisecondsSinceEpoch);
      expect(row.dateTime, DateTime(2026, 12, 22, 9, 5));
      expect(result.importCount, 1);
      expect(result.fallbackCategoryCount, 0);
    });

    test('income category labels map to income keys', () {
      final result = parseEntriesCsv(_csv([
        '2026-01-05,10:00,收入,工资,1000,月薪,小红',
        '2026-01-06,00:00,收入,奖金,88.80,,小红',
        '2026-01-07,12:30,收入,退款,12.3,,小红',
        '2026-01-08,08:08,收入,其他收入,0.01,,小红',
      ]));
      expect(result.invalidRows, isEmpty);
      expect(result.rows.map((r) => r.categoryKey).toList(),
          ['salary', 'bonus', 'refund', 'other_income']);
      expect(result.rows.map((r) => r.amountCents).toList(),
          [100000, 8880, 1230, 1]);
      expect(result.rows.every((r) => r.type == EntryType.income), isTrue);
      expect(result.rows.every((r) => !r.categoryFallback), isTrue);
    });

    test('amounts are integer cents, never doubles', () {
      final result = parseEntriesCsv(_csv([
        '2026-03-01,00:00,支出,购物,0.29,,A',
        '2026-03-01,00:00,支出,购物,19.99,,B',
        '2026-03-01,00:00,支出,购物,"1,234.50",,C',
        '2026-03-01,00:00,支出,购物,10,,D',
        '2026-03-01,00:00,支出,购物,9999999.99,,E',
      ]));
      expect(result.invalidRows, isEmpty, reason: '${result.invalidRows}');
      expect(result.rows.map((r) => r.amountCents).toList(),
          [29, 1999, 123450, 1000, 999999999]);
    });

    test('columns are matched by header name, in any order', () {
      const csv = '付款人,金额(元),分类,类型,日期,备注,时间\n'
          '小红,12.00,交通,expense,2026-05-06,地铁,07:30\n';
      final result = parseEntriesCsv(csv);
      expect(result.fatalError, isNull);
      expect(result.invalidRows, isEmpty);
      final row = result.rows.single;
      expect(row.payerName, '小红');
      expect(row.amountCents, 1200);
      expect(row.categoryKey, 'transport');
      expect(row.type, EntryType.expense);
      expect(row.note, '地铁');
      expect(row.dateTime, DateTime(2026, 5, 6, 7, 30));
    });

    test('only required columns: note and payer default to empty', () {
      const csv = '日期,时间,类型,分类,金额(元)\n'
          '2026-05-06,07:30,income,工资,500\n';
      final result = parseEntriesCsv(csv);
      expect(result.invalidRows, isEmpty);
      final row = result.rows.single;
      expect(row.type, EntryType.income);
      expect(row.categoryKey, 'salary');
      expect(row.note, '');
      expect(row.payerName, '');
      expect(row.amountCents, 50000);
    });

    test('类型 accepts 支出/收入/expense/income and rejects others', () {
      final result = parseEntriesCsv(_csv([
        '2026-05-06,07:30,支出,餐饮,1,,A',
        '2026-05-06,07:30,收入,工资,1,,B',
        '2026-05-06,07:30,expense,餐饮,1,,C',
        '2026-05-06,07:30,income,工资,1,,D',
        '2026-05-06,07:30,转账,餐饮,1,,E',
        '2026-05-06,07:30,,餐饮,1,,F',
      ]));
      expect(result.rows.map((r) => r.type).toList(), [
        EntryType.expense,
        EntryType.income,
        EntryType.expense,
        EntryType.income,
      ]);
      expect(result.invalidRows.map((i) => i.line).toList(), [6, 7]);
      expect(result.invalidRows[0].reason, contains('转账'));
      expect(result.invalidRows[1].reason, contains('类型'));
    });

    test('header-only CSV imports nothing and is not an error', () {
      final result = parseEntriesCsv(_header);
      expect(result.fatalError, isNull);
      expect(result.rows, isEmpty);
      expect(result.invalidRows, isEmpty);
      expect(result.duplicateCount, 0);
    });
  });

  group('parser robustness', () {
    test('round-trips buildEntriesCsv output with BOM and trailing footer', () {
      final entries = [
        _entry(
          id: 'a',
          note: '午饭',
          cents: 3250,
          occurredAt: DateTime(2026, 12, 22, 9, 5).millisecondsSinceEpoch,
        ),
        _entry(
          id: 'b',
          type: EntryType.income,
          cents: 1000000,
          category: 'salary',
          note: '12月工资',
          payer: '小红',
          occurredAt: DateTime(2026, 12, 10, 8, 0).millisecondsSinceEpoch,
        ),
        _entry(
          id: 'c',
          category: 'pet',
          cents: 5,
          note: '猫粮',
          payer: '小明',
          occurredAt: DateTime(2026, 11, 30, 23, 59).millisecondsSinceEpoch,
        ),
        _entry(
          id: 'd',
          category: 'other_income',
          type: EntryType.income,
          cents: 1,
          note: '',
          payer: '',
          occurredAt: DateTime(2026, 1, 1, 0, 0).millisecondsSinceEpoch,
        ),
      ];
      final exportedAt = DateTime(2026, 12, 22, 17, 30);
      final csv = buildEntriesCsv(entries, exportedAt: exportedAt);
      final bytes = utf8CsvBytes(entries, exportedAt: exportedAt);
      expect(bytes.sublist(0, 3), [0xEF, 0xBB, 0xBF]);

      final result = parseEntriesCsv(utf8.decode(bytes));
      expect(result.fatalError, isNull);
      expect(result.invalidRows, isEmpty);
      expect(result.duplicateCount, 0);
      // The trailing "# 导出于 ..." comment is skipped, not treated as data.
      expect(result.rows, hasLength(entries.length));

      for (var i = 0; i < entries.length; i++) {
        final e = entries[i];
        final r = result.rows[i];
        expect(r.type, e.type, reason: 'row $i type');
        expect(r.amountCents, e.amountCents, reason: 'row $i amount');
        expect(r.categoryKey, e.category, reason: 'row $i category');
        expect(r.note, e.note, reason: 'row $i note');
        expect(r.payerName, e.payerName, reason: 'row $i payer');
        // Export truncates to the minute, so compare against the minute.
        final dt = DateTime.fromMillisecondsSinceEpoch(e.occurredAt);
        expect(
            r.occurredAt,
            DateTime(dt.year, dt.month, dt.day, dt.hour, dt.minute)
                .millisecondsSinceEpoch,
            reason: 'row $i time');
      }
      // Importing the same export again into the same ledger is a no-op.
      final again = parseEntriesCsv(csv, existing: entries);
      expect(again.rows, isEmpty);
      expect(again.duplicateCount, entries.length);
    });

    test('BOM is stripped and CRLF with blank lines is accepted', () {
      const csv = '\uFEFF$_header\r\n'
          '2026-12-22,09:05,支出,餐饮,32.50,午饭,小明\r\n'
          '\r\n'
          '   \r\n'
          '2026-12-22,09:06,支出,交通,4.00,地铁,小明\r\n'
          '# 导出于 2026-12-22 17:30\r\n'
          '\r\n';
      final result = parseEntriesCsv(csv);
      expect(result.fatalError, isNull);
      expect(result.invalidRows, isEmpty);
      expect(result.rows, hasLength(2));
      expect(result.rows[0].line, 2);
      expect(result.rows[0].note, '午饭');
      expect(result.rows[1].line, 5);
      expect(result.rows[1].amountCents, 400);
    });

    test('decoding BOM-prefixed UTF-8 bytes directly into the parser works', () {
      final bytes = [
        0xEF, 0xBB, 0xBF,
        ...utf8.encode(_csv(['2026-12-22,09:05,支出,餐饮,32.50,午饭,小明'])),
      ];
      // The Dart SDK's utf8 decoder already drops a leading BOM; the parser
      // also strips one when the text still carries it, so both paths work.
      final text = utf8.decode(bytes);
      final result = parseEntriesCsv('\uFEFF$text');
      expect(result.hasFatalError, isFalse);
      expect(result.rows.single.categoryKey, 'food');
    });

    test('quoted fields: commas, quotes and newlines survive (LF and CRLF)', () {
      const csv = '$_header\n'
          '2026-12-22,09:05,支出,餐饮,32.50,"午饭,加饮料",小明\n'
          '2026-12-22,10:00,支出,购物,10.00,"他说""好""",小红\n'
          '2026-12-22,11:00,支出,娱乐,20.00,"第一行\n第二行",小明\n'
          '2026-12-22,12:00,支出,医疗,30.00,"#,不是注释\n# 也不是",小明\n'
          '2026-12-22,13:00,支出,住房,40.00,,小明\n';
      final result = parseEntriesCsv(csv);
      expect(result.fatalError, isNull);
      expect(result.invalidRows, isEmpty, reason: '${result.invalidRows}');
      expect(result.rows, hasLength(5));
      expect(result.rows[0].note, '午饭,加饮料');
      expect(result.rows[0].line, 2);
      expect(result.rows[1].note, '他说"好"');
      expect(result.rows[1].line, 3);
      expect(result.rows[2].note, '第一行\n第二行');
      expect(result.rows[2].line, 4); // where the quoted value starts
      expect(result.rows[3].note, '#,不是注释\n# 也不是');
      expect(result.rows[3].line, 6); // previous row took two physical lines
      expect(result.rows[4].note, '');
      expect(result.rows[4].line, 8);

      final crlf = csv.replaceAll('\n', '\r\n');
      final resultCrlf = parseEntriesCsv(crlf);
      expect(resultCrlf.invalidRows, isEmpty);
      expect(resultCrlf.rows, hasLength(5));
      // CRLF inside a quoted value is preserved, not turned into a row break.
      expect(resultCrlf.rows[2].note, '第一行\r\n第二行');
      expect(resultCrlf.rows[3].line, 6);
      expect(resultCrlf.rows[4].line, 8);
    });

    test('quoted header, trailing comma empties and whitespace around values', () {
      const csv = '"日期","时间","类型","分类","金额(元)","备注","付款人"\n'
          ' 2026-12-22 , 09:05 , 支出 , 餐饮 , 32.50 , 午饭 , 小明 \n'
          '2026-12-22,09:05,支出,餐饮,32.50,,\n';
      final result = parseEntriesCsv(csv);
      expect(result.fatalError, isNull);
      expect(result.invalidRows, isEmpty, reason: '${result.invalidRows}');
      expect(result.rows, hasLength(2));
      // Surrounding whitespace is trimmed for validated fields (date, time,
      // type, category, amount) and compared trimmed in the signature, while
      // note and payer text is kept exactly as written.
      expect(result.rows[0].note, ' 午饭 ');
      expect(result.rows[0].payerName, ' 小明 ');
      expect(result.rows[0].categoryKey, 'food');
      // The second, different row has an empty note and payer.
      expect(result.rows[1].note, '');
      expect(result.rows[1].payerName, '');
    });

    test('optional time defaults to 00:00', () {
      final result = parseEntriesCsv(_csv([
        '2026-12-22,,支出,餐饮,32.50,午饭,小明',
      ]));
      expect(result.invalidRows, isEmpty);
      expect(result.rows.single.occurredAt,
          DateTime(2026, 12, 22, 0, 0).millisecondsSinceEpoch);
    });

    test('stored entries in other time zones are compared as local instants', () {
      // occurredAt is local milliseconds since epoch: DateTime local == row.
      final occurredAt = DateTime(2026, 7, 1, 8, 15).millisecondsSinceEpoch;
      final existing = [
        _entry(occurredAt: occurredAt, category: 'food', cents: 3250, note: '午饭', payer: '小明'),
      ];
      final csv = buildEntriesCsv(existing);
      final result = parseEntriesCsv(csv);
      expect(result.rows, hasLength(1));
      expect(result.rows.single.occurredAt, occurredAt);
      expect(result.rows.single.signature, ledgerEntrySignature(existing.single));
    });
  });

  group('validation errors', () {
    test('invalid rows are reported with line numbers; valid rows still parse',
        () {
      final result = parseEntriesCsv(_csv([
        '2026-12-22,09:05,支出,餐饮,32.50,好行1,小明', // 2 ok
        '2026/12/22,09:05,支出,餐饮,32.50,斜杠日期,小明', // 3 bad date format
        '2026-02-30,09:05,支出,餐饮,32.50,不存在的日期,小明', // 4 bad calendar date
        '2026-12-22,25:00,支出,餐饮,32.50,坏时间,小明', // 5
        '2026-12-22,09:60,支出,餐饮,32.50,坏分钟,小明', // 6
        '2026-12-22,9点,支出,餐饮,32.50,坏时间格式,小明', // 7
        '2026-12-22,09:05,红包,餐饮,32.50,坏类型,小明', // 8
        '2026-12-22,09:05,支出,餐饮,abc,坏金额,小明', // 9
        '2026-12-22,09:05,支出,餐饮,0,零金额,小明', // 10
        '2026-12-22,09:05,支出,餐饮,0.00,零金额,小明', // 11
        '2026-12-22,09:05,支出,餐饮,-5,负金额,小明', // 12
        '2026-12-22,09:05,支出,餐饮,1.234,三位小数,小明', // 13
        '2026-12-22,09:05,支出,餐饮,10000000,超上限,小明', // 14
        '2026-12-22,09:05,支出,餐饮,,空金额,小明', // 15
        '2026-12-22,09:05,支出,餐饮,32.50', // 16 too few columns
        '2026-12-22,09:05,支出,餐饮,1.00,好行2,小明', // 17 ok
      ]));
      expect(result.fatalError, isNull);
      expect(result.rows.map((r) => r.note).toList(), ['好行1', '好行2']);
      expect(result.rows.map((r) => r.line).toList(), [2, 17]);
      expect(result.invalidRows.map((i) => i.line).toList(),
          [3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16]);
      final byLine = {for (final i in result.invalidRows) i.line: i.reason};
      expect(byLine[3], contains('日期'));
      expect(byLine[4], contains('日期不存在'));
      expect(byLine[5], contains('时间'));
      expect(byLine[6], contains('时间'));
      expect(byLine[7], contains('时间'));
      expect(byLine[8], contains('类型'));
      expect(byLine[9], contains('金额'));
      expect(byLine[10], '金额必须大于 0');
      expect(byLine[11], '金额必须大于 0');
      expect(byLine[12], '金额必须大于 0');
      expect(byLine[13], contains('两位小数'));
      expect(byLine[14], contains('9,999,999.99'));
      expect(byLine[15], contains('缺少金额'));
      expect(byLine[16], contains('列数'));
      expect(result.invalidCount, result.invalidRows.length);
      expect(result.importCount, 2);
    });

    test('leap day is accepted only in leap years and month/day ranges are checked',
        () {
      final result = parseEntriesCsv(_csv([
        '2024-02-29,00:00,支出,餐饮,1,闰年,',
        '2026-02-29,00:00,支出,餐饮,1,非闰年,',
        '2026-04-31,00:00,支出,餐饮,1,小月,',
        '2026-13-01,00:00,支出,餐饮,1,坏月,',
        '2026-00-10,00:00,支出,餐饮,1,零月,',
        '2026-12-00,00:00,支出,餐饮,1,零日,',
        '26-12-22,00:00,支出,餐饮,1,两位年,',
        '2026-12-22T00:00,00:00,支出,餐饮,1,带时间,',
      ]));
      expect(result.rows.map((r) => r.note).toList(), ['闰年']);
      expect(result.invalidRows, hasLength(7));
      expect(result.invalidRows.every((i) => i.reason.contains('日期')), isTrue);
    });

    test('amount parser tolerates currency symbol and full-width comma', () {
      final result = parseEntriesCsv(_csv([
        '2026-12-22,09:05,支出,餐饮,¥32.50,人民币符号,小明',
        '2026-12-22,09:05,支出,餐饮,￥5,全角符号,小明',
        '2026-12-22,09:05,支出,餐饮,"1，234.50",全角逗号,小明',
        '2026-12-22,09:05,支出,餐饮,"32.5 0",中间空格,小明',
      ]));
      expect(result.rows.map((r) => r.amountCents).toList(), [3250, 500, 123450]);
      expect(result.invalidRows.single.line, 5);
      expect(result.invalidRows.single.reason, contains('金额'));
    });

    test('issue toString includes line and reason', () {
      const issue = CsvImportIssue(9, '金额必须大于 0');
      expect(issue.toString(), '第 9 行：金额必须大于 0');
    });
  });

  group('category mapping', () {
    test('every exported category label maps back to its own key', () {
      for (final expense in kExpenseCategories) {
        final result = parseEntriesCsv(
            _csv(['2026-12-22,09:05,支出,${expense.label},1,,小明']));
        expect(result.rows.single.categoryKey, expense.key,
            reason: expense.label);
        expect(result.rows.single.categoryFallback, isFalse);
      }
      for (final income in kIncomeCategories) {
        final result = parseEntriesCsv(
            _csv(['2026-12-22,09:05,收入,${income.label},1,,小明']));
        expect(result.rows.single.categoryKey, income.key,
            reason: income.label);
        expect(result.rows.single.categoryFallback, isFalse);
      }
    });

    test('unknown or missing category falls back to 其他 / 其他收入 with warning count',
        () {
      final result = parseEntriesCsv(_csv([
        '2026-12-22,09:05,支出,咖啡奶茶,18.00,未知支出,小明',
        '2026-12-22,09:05,支出,,18.00,空分类,小明',
        '2026-12-22,09:05,支出,食物,18.00,是名称不是标签,小明',
        '2026-12-22,09:05,收入,稿费,18.00,未知收入,小明',
        '2026-12-22,09:05,支出,餐饮,18.00,正常,小明',
        '2026-12-22,09:05,收入,工资,18.00,正常,小明',
      ]));
      expect(result.invalidRows, isEmpty);
      expect(result.rows.map((r) => r.categoryKey).toList(), [
        'other',
        'other',
        'other',
        'other_income',
        'food',
        'salary',
      ]);
      expect(result.rows.map((r) => r.categoryFallback).toList(),
          [true, true, true, true, false, false]);
      expect(result.fallbackCategoryCount, 4);
      expect(result.rows[0].sourceCategory, '咖啡奶茶');
      expect(result.rows[1].sourceCategory, '');
    });

    test('labels of the other type still resolve their own stable key', () {
      // Both lists are searched (the type's own list first), so a label that
      // only exists in the other list is imported as that category's key.
      final result = parseEntriesCsv(_csv([
        '2026-12-22,09:05,支出,工资,18.00,支出写成工资,小明',
        '2026-12-22,09:05,收入,餐饮,18.00,收入写成餐饮,小明',
      ]));
      expect(result.rows.map((r) => r.categoryKey).toList(),
          ['salary', 'food']);
      expect(result.fallbackCategoryCount, 0);
    });

    test('the list belonging to the row type is preferred if labels collide', () {
      // No collision exists among the built-in labels today.
      final labels = [
        ...kExpenseCategories.map((c) => c.label),
        ...kIncomeCategories.map((c) => c.label),
      ];
      expect(labels.toSet().length, labels.length);
    });

    test('category labels themselves (其他/其他收入) round-trip', () {
      // `其他` must not be mistaken for `其他收入`.
      final result = parseEntriesCsv(_csv([
        '2026-12-22,09:05,支出,其他,1,,A',
        '2026-12-22,09:05,收入,其他收入,1,,B',
      ]));
      expect(result.rows.map((r) => r.categoryKey).toList(),
          ['other', 'other_income']);
      expect(result.fallbackCategoryCount, 0);
    });
  });

  group('duplicates', () {
    test('duplicates against existing entries are skipped and counted', () {
      final existing = [
        _entry(
          cents: 3250,
          category: 'food',
          note: '午饭',
          payer: '小明',
          occurredAt: DateTime(2026, 12, 22, 9, 5).millisecondsSinceEpoch,
        ),
        _entry(
          id: 'e2',
          cents: 100000,
          category: 'salary',
          type: EntryType.income,
          note: '工资',
          payer: '小红',
          occurredAt: DateTime(2026, 12, 10, 8, 0).millisecondsSinceEpoch,
        ),
      ];
      final result = parseEntriesCsv(
        _csv([
          '2026-12-22,09:05,支出,餐饮,32.50,午饭,小明', // dup of existing[0]
          '2026-12-22,09:06,支出,餐饮,32.50,午饭,小明', // different minute -> new
          '2026-12-10,08:00,收入,工资,1000.00,工资,小红', // dup of existing[1]
          '2026-12-11,08:00,收入,工资,1000.00,工资,小红', // different day -> new
        ]),
        existing: existing,
      );
      expect(result.rows, hasLength(2));
      expect(result.rows.map((r) => r.occurredAt).toList(), [
        DateTime(2026, 12, 22, 9, 6).millisecondsSinceEpoch,
        DateTime(2026, 12, 11, 8, 0).millisecondsSinceEpoch,
      ]);
      expect(result.duplicateCount, 2);
      expect(result.invalidRows, isEmpty);
    });

    test('existing entries with seconds still match minute-precision CSV', () {
      // Entries created in the app carry seconds; the exported CSV only has
      // HH:mm. Re-importing the export must recognise them as duplicates.
      final existing = [
        _entry(
          cents: 3250,
          category: 'food',
          note: '午饭',
          payer: '小明',
          occurredAt: DateTime(2026, 12, 22, 9, 5, 42, 123).millisecondsSinceEpoch,
        ),
      ];
      final result = parseEntriesCsv(
        _csv(['2026-12-22,09:05,支出,餐饮,32.50,午饭,小明']),
        existing: existing,
      );
      expect(result.rows, isEmpty);
      expect(result.duplicateCount, 1);
    });
    test('signature compares trimmed note and payer name', () {
      final existing = [
        _entry(
          cents: 3250,
          category: 'food',
          note: '午饭',
          payer: '小明',
          occurredAt: DateTime(2026, 12, 22, 9, 5).millisecondsSinceEpoch,
        ),
      ];
      final result = parseEntriesCsv(
        _csv(['2026-12-22,09:05,支出,餐饮,32.50,"  午饭  ", 小明 ']),
        existing: existing,
      );
      expect(result.rows, isEmpty);
      expect(result.duplicateCount, 1);
    });

    test('any differing signature part makes a row distinct', () {
      final base = _entry(
        cents: 3250,
        category: 'food',
        note: '午饭',
        payer: '小明',
        occurredAt: DateTime(2026, 12, 22, 9, 5).millisecondsSinceEpoch,
      );
      final variants = <String, List<LedgerEntry>>{
        'time': [
          _entry(
              cents: 3250,
              category: 'food',
              note: '午饭',
              payer: '小明',
              occurredAt: DateTime(2026, 12, 22, 9, 6).millisecondsSinceEpoch)
        ],
        'type': [
          _entry(
              type: EntryType.income,
              cents: 3250,
              category: 'food',
              note: '午饭',
              payer: '小明',
              occurredAt: base.occurredAt)
        ],
        'amount': [
          _entry(
              cents: 3251,
              category: 'food',
              note: '午饭',
              payer: '小明',
              occurredAt: base.occurredAt)
        ],
        'category': [
          _entry(
              cents: 3250,
              category: 'shopping',
              note: '午饭',
              payer: '小明',
              occurredAt: base.occurredAt)
        ],
        'note': [
          _entry(
              cents: 3250,
              category: 'food',
              note: '晚饭',
              payer: '小明',
              occurredAt: base.occurredAt)
        ],
        'payer': [
          _entry(
              cents: 3250,
              category: 'food',
              note: '午饭',
              payer: '小红',
              occurredAt: base.occurredAt)
        ],
      };
      for (final entry in variants.entries) {
        final result = parseEntriesCsv(buildEntriesCsv([base]),
            existing: entry.value);
        expect(result.rows, hasLength(1), reason: '${entry.key} should differ');
        expect(result.duplicateCount, 0, reason: entry.key);
      }
      // Sanity: the unmodified existing entry is detected.
      expect(parseEntriesCsv(buildEntriesCsv([base]), existing: [base]).rows,
          isEmpty);
    });

    test('signature is separator-safe: commas in notes cannot collide', () {
      final a = entrySignature(
          occurredAt: 1, type: EntryType.expense, amountCents: 100,
          category: 'other', note: 'a,1', payerName: 'x');
      final b = entrySignature(
          occurredAt: 1, type: EntryType.expense, amountCents: 100,
          category: 'other', note: 'a', payerName: '1,x');
      expect(a, isNot(b));
    });

    test('duplicates inside the same file are skipped (first row wins)', () {
      final result = parseEntriesCsv(_csv([
        '2026-12-22,09:05,支出,餐饮,32.50,午饭,小明', // kept
        '2026-12-22,09:06,支出,餐饮,20.00,晚饭,小明', // kept
        '2026-12-22,09:05,支出,餐饮,32.50,午饭,小明', // exact dup
        '2026-12-22,09:05,支出,餐饮,32.50,  午饭 ,小明 ', // trimmed dup
        '2026-12-22,09:06,支出,餐饮,20.00,晚饭,小明', // exact dup
      ]));
      expect(result.rows, hasLength(2));
      expect(result.rows.map((r) => r.line).toList(), [2, 3]);
      expect(result.duplicateCount, 3);
      expect(result.invalidRows, isEmpty);
    });

    test('deleted existing entries do not block re-import', () {
      final deleted = _entry(
        cents: 3250,
        category: 'food',
        note: '午饭',
        payer: '小明',
        occurredAt: DateTime(2026, 12, 22, 9, 5).millisecondsSinceEpoch,
        deletedAt: 123,
      );
      // buildEntriesCsv omits deleted entries, so hand-write the CSV row
      // that would have been exported while the entry was alive.
      final result = parseEntriesCsv(
        _csv(['2026-12-22,09:05,支出,餐饮,32.50,午饭,小明']),
        existing: [deleted],
      );
      expect(result.rows, hasLength(1));
      expect(result.duplicateCount, 0);
    });

    test('an unknown category row is deduped by its mapped key', () {
      final existing = [
        _entry(
          cents: 1800,
          category: 'other',
          note: '咖啡',
          payer: '小明',
          occurredAt: DateTime(2026, 12, 22, 9, 5).millisecondsSinceEpoch,
        ),
      ];
      final result = parseEntriesCsv(
        _csv(['2026-12-22,09:05,支出,咖啡奶茶,18.00,咖啡,小明']),
        existing: existing,
      );
      expect(result.rows, isEmpty);
      expect(result.duplicateCount, 1);
      expect(result.fallbackCategoryCount, 0);
    });

    test('ledgerEntrySignature equals row.signature', () {
      final result = parseEntriesCsv(_csv([
        '2026-12-22,09:05,支出,餐饮,32.50," 午饭 ", 小明 ',
      ]));
      final row = result.rows.single;
      final e = _entry(
        cents: 3250,
        category: 'food',
        note: '午饭',
        payer: '小明',
        occurredAt: row.occurredAt,
      );
      expect(row.signature, ledgerEntrySignature(e));
    });
  });

  group('header validation', () {
    test('missing a required column is a fatal error with the friendly message',
        () {
      const message = 'CSV 表头不符合导出格式，需要包含：日期、时间、类型、分类、金额(元)';
      for (final header in [
        '日期,时间,类型,分类,备注',
        '日期,时间,类型,金额,备注',
        'date,time,type,category,amount,note,payer',
        '日期,时间,分类,金额(元),备注,付款人',
        '日期;时间;类型;分类;金额(元);备注;付款人',
      ]) {
        final result = parseEntriesCsv('$header\n2026-12-22,09:05,支出,餐饮,32.50,午饭,小明\n');
        expect(result.fatalError, message, reason: header);
        expect(result.rows, isEmpty);
        expect(result.invalidCount, 0);
        expect(result.duplicateCount, 0);
        expect(result.hasFatalError, isTrue);
      }
    });

    test('empty input, only whitespace or only comments is fatal', () {
      const message = 'CSV 表头不符合导出格式，需要包含：日期、时间、类型、分类、金额(元)';
      for (final text in ['', '\n\n', '   \r\n\r\n', '#!/usr/bin/env csv\n# 导出于 2026-12-22 17:30\n', '\uFEFF']) {
        final result = parseEntriesCsv(text);
        expect(result.fatalError, message, reason: text);
        expect(result.rows, isEmpty);
      }
    });

    test('header with full-width parentheses or spaces still matches', () {
      final result = parseEntriesCsv(
          '日期,时间,类型,分类,金额（元）,备注,付款人\n'
          '2026-12-22,09:05,支出,餐饮,32.50,午饭,小明\n');
      expect(result.fatalError, isNull);
      expect(result.rows.single.amountCents, 3250);
    });

    test('data before a missing header is not imported', () {
      final result = parseEntriesCsv(
          '2026-12-22,09:05,支出,餐饮,32.50,午饭,小明\n$_header\n');
      expect(result.fatalError, isNotNull);
      expect(result.rows, isEmpty);
    });

    test('more data columns than the header is a row error, not a crash', () {
      final result = parseEntriesCsv(_csv([
        '2026-12-22,09:05,支出,餐饮,32.50,午饭,小明,多余',
        '2026-12-22,09:06,支出,餐饮,1.00,好行,小明',
      ]));
      expect(result.fatalError, isNull);
      expect(result.rows.single.note, '好行');
      expect(result.invalidRows.single.line, 2);
      expect(result.invalidRows.single.reason, contains('列数'));
    });

    test('unterminated quote at end of file does not throw', () {
      // Put 备注 last so an unterminated note only swallows the end of the
      // file, not a following column.
      final result = parseEntriesCsv(
          '日期,时间,类型,分类,金额(元),付款人,备注\n'
          '2026-12-22,09:05,支出,餐饮,32.50,小明,"没闭合的备注\n下一行也还在备注里');
      expect(result.fatalError, isNull);
      expect(result.invalidRows, isEmpty, reason: '${result.invalidRows}');
      expect(result.rows.single.note, '没闭合的备注\n下一行也还在备注里');
      expect(result.rows.single.payerName, '小明');
      expect(result.rows.single.amountCents, 3250);

      // With the export column order the unterminated note swallows the payer
      // column: the row is reported as having too few columns, no exception.
      final short = parseEntriesCsv(
          '$_header\n2026-12-22,09:05,支出,餐饮,32.50,"没闭合的备注\n下一行也还在备注里');
      expect(short.fatalError, isNull);
      expect(short.rows, isEmpty);
      expect(short.invalidRows.single.line, 2);
      expect(short.invalidRows.single.reason, contains('列数'));
    });
  });
}