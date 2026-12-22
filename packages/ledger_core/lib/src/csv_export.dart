/// CSV export helpers (pure Dart, easy to unit-test).
///
/// The app writes UTF-8 with a BOM so Excel / WPS on Windows and phones detect
/// Chinese text correctly. Every field containing a comma, quote or newline
/// is quoted, quotes are doubled (RFC 4180), and text that a spreadsheet
/// would treat as a formula (=, +, -, @) is neutralised with a leading `'`
/// to prevent CSV injection from user notes/names.
library;

import 'dart:convert';

import 'categories.dart';
import 'models.dart';
import 'money.dart';

/// Escapes one CSV field.
String csvField(Object? value) {
  var text = value == null ? '' : value.toString();
  // Guard against spreadsheet formula injection. Amounts are written as plain
  // decimal strings without a sign prefix, so this only affects text fields.
  if (text.isNotEmpty && '=+-@\t\r'.contains(text[0])) {
    text = "'$text";
  }
  final needsQuote = text.contains(',') ||
      text.contains('"') ||
      text.contains('\n') ||
      text.contains('\r');
  if (!needsQuote) return text;
  return '"${text.replaceAll('"', '""')}"';
}

String _two(int n) => n.toString().padLeft(2, '0');

/// `2026-12-22 09:05` in local time.
String csvDateTime(int ms) {
  final dt = DateTime.fromMillisecondsSinceEpoch(ms);
  return '${dt.year}-${_two(dt.month)}-${_two(dt.day)} '
      '${_two(dt.hour)}:${_two(dt.minute)}';
}

/// Builds the CSV document for a list of entries.
///
/// Columns: 日期, 时间, 类型, 分类, 金额(元), 备注, 付款人.
/// The amount is a positive decimal number; the 类型 column says 支出/收入.
/// Deleted entries are skipped. Returns the text WITHOUT the UTF-8 BOM.
String buildEntriesCsv(
  Iterable<LedgerEntry> entries, {
  DateTime? exportedAt,
}) {
  final buffer = StringBuffer();
  buffer.writeln('日期,时间,类型,分类,金额(元),备注,付款人');
  for (final e in entries) {
    if (e.isDeleted) continue;
    final dt = DateTime.fromMillisecondsSinceEpoch(e.occurredAt);
    buffer.writeln([
      csvField('${dt.year}-${_two(dt.month)}-${_two(dt.day)}'),
      csvField('${_two(dt.hour)}:${_two(dt.minute)}'),
      csvField(e.type == EntryType.income ? '收入' : '支出'),
      csvField(categoryLabel(e.category)),
      csvField(formatCents(e.amountCents, grouping: false)),
      csvField(e.note),
      csvField(e.payerName),
    ].join(','));
  }
  if (exportedAt != null) {
    buffer.writeln('# 导出于 ${csvDateTime(exportedAt.millisecondsSinceEpoch)}');
  }
  return buffer.toString();
}

/// UTF-8 bytes of [buildEntriesCsv] with a BOM prefix for spreadsheet apps.
List<int> utf8CsvBytes(Iterable<LedgerEntry> entries, {DateTime? exportedAt}) {
  return [
    0xEF, 0xBB, 0xBF,
    ...utf8.encode(buildEntriesCsv(entries, exportedAt: exportedAt)),
  ];
}