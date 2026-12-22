/// CSV import helpers (pure Dart, easy to unit-test).
///
/// The parser is a tolerant RFC 4180 reader that understands the format
/// written by `csv_export.dart`:
///
/// * UTF-8 text with an optional BOM (`\uFEFF`) at the very start.
/// * Columns are matched by header name, so their order does not matter.
///   Required columns: 日期, 时间, 类型, 分类, 金额(元).
///   Optional columns: 备注, 付款人.
/// * Fields may be quoted with `"`; `""` inside a quoted field is a literal
///   quote and commas / line breaks inside quotes belong to the field.
/// * Both CRLF and LF (and lone CR) line endings are accepted.
/// * Blank lines and lines starting with `#` (such as the export footer
///   `# 导出于 ...`) are ignored. A `#` inside a quoted field is data.
///
/// Every data row is validated on its own: invalid rows are reported with
/// their line number and Chinese reason while the remaining rows still import.
/// Amounts are converted to integer cents, local date/time text becomes local
/// `millisecondsSinceEpoch`, category labels are mapped back to category keys
/// (unknown labels fall back to `other` / `other_income`) and duplicates are
/// detected with [entrySignature].
library;

import 'dart:convert';

import 'categories.dart';
import 'models.dart';
import 'money.dart';

/// Header names without which a CSV file is rejected.
const List<String> kCsvImportRequiredColumns = [
  '日期',
  '时间',
  '类型',
  '分类',
  '金额(元)',
];

/// Optional note column.
const String kCsvImportNoteColumn = '备注';

/// Optional payer column.
const String kCsvImportPayerColumn = '付款人';

const String _badHeaderMessage =
    'CSV 表头不符合导出格式，需要包含：日期、时间、类型、分类、金额(元)';

/// Builds the duplicate-detection signature of one entry.
///
/// Two entries are considered the same record when all of these match:
/// [occurredAt] (same minute; seconds are ignored because CSV only stores
/// `HH:mm`), [type], [amountCents],
/// [category] (category key), [note] after `trim()` and [payerName] after
/// `trim()`. The parts are JSON encoded so that a note containing separators
/// can never make two different entries collide.
String entrySignature({
  required int occurredAt,
  required EntryType type,
  required int amountCents,
  required String category,
  required String note,
  required String payerName,
}) {
  return jsonEncode(<Object>[
    // CSV export writes dates/times with minute precision; entries created in
    // the app carry seconds. Truncate to the minute so re-importing an export
    // recognises the original rows as duplicates instead of doubling them.
    DateTime.fromMillisecondsSinceEpoch(occurredAt).millisecondsSinceEpoch ~/
        60000,
    type.wire,
    amountCents,
    category,
    note.trim(),
    payerName.trim(),
  ]);
}

/// [entrySignature] of a stored [LedgerEntry]. Reuse this in the app to build
/// the set of already existing entries of a ledger.
String ledgerEntrySignature(LedgerEntry entry) {
  return entrySignature(
    occurredAt: entry.occurredAt,
    type: entry.type,
    amountCents: entry.amountCents,
    category: entry.category,
    note: entry.note,
    payerName: entry.payerName,
  );
}

/// One valid, non-duplicate CSV data row that is ready to be saved.
class CsvImportRow {
  const CsvImportRow({
    required this.line,
    required this.type,
    required this.amountCents,
    required this.categoryKey,
    required this.sourceCategory,
    required this.categoryFallback,
    required this.note,
    required this.payerName,
    required this.occurredAt,
  });

  /// 1-based physical line number in the CSV file where this row starts
  /// (the header is line 1). Rows with quoted line breaks span several lines.
  final int line;

  /// 支出 / 收入.
  final EntryType type;

  /// Amount in integer cents; always > 0 and <= [kMaxAmountCents].
  final int amountCents;

  /// Category key understood by the app, e.g. `food`, `salary`, `other`.
  final String categoryKey;

  /// The category text exactly as written in the CSV (trimmed).
  final String sourceCategory;

  /// True when [sourceCategory] matched no known category label, so the row
  /// fell back to `other` (expense) or `other_income` (income).
  final bool categoryFallback;

  /// Note text as written in the CSV (not trimmed, formatting preserved).
  final String note;

  /// Payer text as written in the CSV. Compare with `trim()`; the app decides
  /// how to map it to a user.
  final String payerName;

  /// Local wall-clock date/time of the entry, milliseconds since epoch.
  final int occurredAt;

  /// Local date/time this row will be stored with.
  DateTime get dateTime => DateTime.fromMillisecondsSinceEpoch(occurredAt);

  /// Duplicate-detection signature, see [entrySignature].
  String get signature => entrySignature(
        occurredAt: occurredAt,
        type: type,
        amountCents: amountCents,
        category: categoryKey,
        note: note,
        payerName: payerName,
      );
}

/// One data row that failed validation.
class CsvImportIssue {
  const CsvImportIssue(this.line, this.reason);

  /// 1-based physical line number where the row starts.
  final int line;

  /// Chinese explanation shown to the user.
  final String reason;

  @override
  String toString() => '第 $line 行：$reason';
}

/// Result of [parseEntriesCsv].
class CsvImportResult {
  const CsvImportResult({
    required this.rows,
    required this.invalidRows,
    required this.duplicateCount,
    required this.fallbackCategoryCount,
    this.fatalError,
  });

  /// The whole file is unusable (missing header / not a ledger CSV).
  const CsvImportResult.fatal(String message)
      : rows = const [],
        invalidRows = const [],
        duplicateCount = 0,
        fallbackCategoryCount = 0,
        fatalError = message;

  /// Valid, non-duplicate rows in file order. Only these should be imported.
  final List<CsvImportRow> rows;

  /// Invalid rows in file order; each carries its line number and a reason.
  final List<CsvImportIssue> invalidRows;

  /// Number of valid rows skipped because an identical entry already exists
  /// in the file itself or in the `existing` entries handed to the parser.
  final int duplicateCount;

  /// How many of [rows] had an unrecognised category and fell back to the
  /// default category for their type.
  final int fallbackCategoryCount;

  /// Non-null when nothing can be imported from the file at all.
  final String? fatalError;

  bool get hasFatalError => fatalError != null;

  /// Number of rows that would be imported.
  int get importCount => rows.length;

  /// Number of rows that failed validation.
  int get invalidCount => invalidRows.length;

  /// True when there is nothing to import.
  bool get isEmpty => rows.isEmpty;
}

/// Parses [csvText] into validated import rows.
///
/// [existing] are the entries already present in the target ledger; any CSV
/// row whose [entrySignature] matches one of them (or an earlier row of the
/// same file) is skipped and counted in [CsvImportResult.duplicateCount].
/// Deleted entries in [existing] are ignored.
///
/// Never throws for malformed content: a bad header yields a result with
/// [CsvImportResult.fatalError] set and no rows; bad rows end up in
/// [CsvImportResult.invalidRows].
CsvImportResult parseEntriesCsv(
  String csvText, {
  Iterable<LedgerEntry> existing = const [],
}) {
  final records = _CsvReader(csvText).readAll();
  if (records.isEmpty) return const CsvImportResult.fatal(_badHeaderMessage);

  final header = records.first.fields.map(_normalizeHeader).toList();
  int? column(String name) {
    final index = header.indexOf(name);
    return index < 0 ? null : index;
  }

  final dateCol = column('日期');
  final timeCol = column('时间');
  final typeCol = column('类型');
  final categoryCol = column('分类');
  final amountCol = column('金额(元)');
  if (dateCol == null ||
      timeCol == null ||
      typeCol == null ||
      categoryCol == null ||
      amountCol == null) {
    return const CsvImportResult.fatal(_badHeaderMessage);
  }
  final noteCol = column(kCsvImportNoteColumn);
  final payerCol = column(kCsvImportPayerColumn);

  final existingSignatures = <String>{
    for (final e in existing)
      if (!e.isDeleted) ledgerEntrySignature(e),
  };
  final seenSignatures = <String>{};
  final rows = <CsvImportRow>[];
  final invalid = <CsvImportIssue>[];
  var duplicateCount = 0;
  var fallbackCount = 0;

  for (final record in records.skip(1)) {
    final fields = record.fields;
    if (fields.length != header.length) {
      invalid.add(CsvImportIssue(
        record.line,
        '列数为 ${fields.length}，与表头的 ${header.length} 列不一致'
            '（备注里有逗号时需要用英文双引号括起来）',
      ));
      continue;
    }

    final outcome = _parseRow(
      fields,
      line: record.line,
      dateCol: dateCol,
      timeCol: timeCol,
      typeCol: typeCol,
      categoryCol: categoryCol,
      amountCol: amountCol,
      noteCol: noteCol,
      payerCol: payerCol,
    );
    if (outcome.error != null) {
      invalid.add(CsvImportIssue(record.line, outcome.error!));
      continue;
    }
    final row = outcome.row!;
    final signature = row.signature;
    if (existingSignatures.contains(signature) ||
        !seenSignatures.add(signature)) {
      duplicateCount++;
      continue;
    }
    rows.add(row);
    if (row.categoryFallback) fallbackCount++;
  }

  return CsvImportResult(
    rows: List.unmodifiable(rows),
    invalidRows: List.unmodifiable(invalid),
    duplicateCount: duplicateCount,
    fallbackCategoryCount: fallbackCount,
  );
}

// ---------------------------------------------------------------- validation

({CsvImportRow? row, String? error}) _parseRow(
  List<String> fields, {
  required int line,
  required int dateCol,
  required int timeCol,
  required int typeCol,
  required int categoryCol,
  required int amountCol,
  required int? noteCol,
  required int? payerCol,
}) {
  // ---- 日期 (required, yyyy-MM-dd)
  final dateText = fields[dateCol].trim();
  final dateMatch = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$').firstMatch(dateText);
  if (dateMatch == null) {
    return (
      row: null,
      error: dateText.isEmpty
          ? '缺少日期（格式 yyyy-MM-dd，例如 2026-12-22）'
          : '日期格式不正确，应为 yyyy-MM-dd（例如 2026-12-22）',
    );
  }
  final year = int.parse(dateMatch.group(1)!);
  final month = int.parse(dateMatch.group(2)!);
  final day = int.parse(dateMatch.group(3)!);
  final date = DateTime(year, month, day);
  if (date.year != year || date.month != month || date.day != day) {
    return (row: null, error: '日期不存在：$dateText');
  }

  // ---- 时间 (optional, HH:mm; defaults to 00:00)
  final timeText = fields[timeCol].trim();
  var hour = 0;
  var minute = 0;
  if (timeText.isNotEmpty) {
    final timeMatch = RegExp(r'^(\d{1,2}):(\d{2})$').firstMatch(timeText);
    if (timeMatch == null) {
      return (row: null, error: '时间格式不正确，应为 HH:mm（例如 09:05）');
    }
    hour = int.parse(timeMatch.group(1)!);
    minute = int.parse(timeMatch.group(2)!);
    if (hour > 23 || minute > 59) {
      return (row: null, error: '时间不存在：$timeText');
    }
  }

  // ---- 类型 (支出/收入, also expense/income)
  final typeText = fields[typeCol].trim();
  final lowerType = typeText.toLowerCase();
  final EntryType type;
  if (typeText == '支出' || lowerType == 'expense') {
    type = EntryType.expense;
  } else if (typeText == '收入' || lowerType == 'income') {
    type = EntryType.income;
  } else {
    return (
      row: null,
      error: typeText.isEmpty
          ? '缺少类型，应为「支出」或「收入」'
          : '类型「${_clip(typeText)}」无法识别，应为「支出」或「收入」',
    );
  }

  // ---- 金额(元) -> integer cents
  final amountOutcome = _parseAmount(fields[amountCol]);
  if (amountOutcome.cents == null) {
    return (row: null, error: amountOutcome.error);
  }

  // ---- 分类 label -> key, unknown labels fall back to the default category
  final sourceCategory = fields[categoryCol].trim();
  final matchedKey = _matchCategoryLabel(sourceCategory, type);
  final fallback = matchedKey == null;
  final categoryKey =
      matchedKey ?? (type == EntryType.expense ? 'other' : 'other_income');

  final note = noteCol == null ? '' : fields[noteCol];
  final payerName = payerCol == null ? '' : fields[payerCol];
  final occurredAt = DateTime(year, month, day, hour, minute)
      .millisecondsSinceEpoch;

  return (
    row: CsvImportRow(
      line: line,
      type: type,
      amountCents: amountOutcome.cents!,
      categoryKey: categoryKey,
      sourceCategory: sourceCategory,
      categoryFallback: fallback,
      note: note,
      payerName: payerName,
      occurredAt: occurredAt,
    ),
    error: null,
  );
}

({int? cents, String? error}) _parseAmount(String raw) {
  var text = raw.trim();
  while (text.startsWith('¥') || text.startsWith('￥')) {
    text = text.substring(1).trimLeft();
  }
  if (text.isEmpty) return (cents: null, error: '缺少金额');
  if (text.startsWith('-') || text.startsWith('−')) {
    return (cents: null, error: '金额必须大于 0');
  }
  final cents = parseCents(text);
  if (cents != null) return (cents: cents, error: null);

  // parseCents returned null: explain why, for a friendlier message.
  final plain = text.replaceAll(',', '').replaceAll('，', '').trim();
  final match = RegExp(r'^(\d+)(?:\.(\d+))?$').firstMatch(plain);
  if (match != null) {
    final whole = BigInt.parse(match.group(1)!);
    final frac = match.group(2) ?? '';
    final fracValue = frac.isEmpty ? BigInt.zero : BigInt.parse(frac);
    if (whole == BigInt.zero && fracValue == BigInt.zero) {
      return (cents: null, error: '金额必须大于 0');
    }
    if (frac.length > 2) {
      return (cents: null, error: '金额最多保留两位小数');
    }
    return (cents: null, error: '金额不能超过 9,999,999.99 元');
  }
  return (cents: null, error: '金额格式不正确，应为正数金额（例如 32.50）');
}

/// Maps a category label (e.g. `餐饮`) back to its stable key (e.g. `food`).
/// Both the expense and the income category lists are searched; the list that
/// belongs to [type] is checked first. Returns null when nothing matches.
String? _matchCategoryLabel(String label, EntryType type) {
  if (label.isEmpty) return null;
  final primary = categoriesFor(type);
  final secondary =
      type == EntryType.expense ? kIncomeCategories : kExpenseCategories;
  for (final c in primary) {
    if (c.label == label) return c.key;
  }
  for (final c in secondary) {
    if (c.label == label) return c.key;
  }
  return null;
}

String _clip(String text, [int max = 16]) {
  final flat = text.replaceAll(RegExp(r'\s+'), ' ');
  return flat.length <= max ? flat : '${flat.substring(0, max)}…';
}

String _normalizeHeader(String raw) {
  return raw
      .replaceAll('\uFEFF', '')
      .trim()
      .replaceAll(RegExp(r'\s+'), '')
      .replaceAll('（', '(')
      .replaceAll('）', ')');
}

// ------------------------------------------------------------ RFC 4180 lexer

class _CsvRecord {
  _CsvRecord(this.line, this.fields);

  /// 1-based physical line on which this record starts.
  final int line;
  final List<String> fields;
}

/// Tolerant RFC 4180 reader that remembers line numbers.
///
/// Lenient details: quotes inside an unquoted field are literal characters,
/// text after a closing quote is kept, and an unterminated quote at end of
/// file simply runs to the end of the text. None of these can throw.
class _CsvReader {
  _CsvReader(String input)
      : _s = input.startsWith('\uFEFF') ? input.substring(1) : input;

  final String _s;
  int _pos = 0;
  int _line = 1;

  bool get _eof => _pos >= _s.length;

  List<_CsvRecord> readAll() {
    final out = <_CsvRecord>[];
    while (true) {
      _skipIgnorableLines();
      if (_eof) break;
      out.add(_readRecord());
    }
    return out;
  }

  /// Skips blank lines and `#` comment lines. Only called at a record
  /// boundary, so a `#` inside a quoted multi-line field is never touched.
  void _skipIgnorableLines() {
    while (!_eof) {
      var end = _pos;
      while (end < _s.length && _s[end] != '\n' && _s[end] != '\r') {
        end++;
      }
      final lineText = _s.substring(_pos, end);
      final trimmed = lineText.trimLeft();
      if (trimmed.isNotEmpty && !trimmed.startsWith('#')) return;
      _pos = end;
      if (_eof) return;
      _consumeNewline();
    }
  }

  /// Consumes `\r\n`, `\n` or a lone `\r` at [_pos] and advances the line.
  void _consumeNewline() {
    final c = _s[_pos];
    _pos++;
    if (c == '\r' && !_eof && _s[_pos] == '\n') _pos++;
    _line++;
  }

  _CsvRecord _readRecord() {
    final startLine = _line;
    final fields = <String>[];
    while (true) {
      if (!_eof && _s[_pos] == '"') {
        fields.add(_readQuotedField());
      } else {
        final start = _pos;
        while (!_eof) {
          final c = _s[_pos];
          if (c == ',' || c == '\r' || c == '\n') break;
          _pos++;
        }
        fields.add(_s.substring(start, _pos));
      }
      if (_eof) break;
      final c = _s[_pos];
      if (c == ',') {
        _pos++;
        continue; // another field follows, possibly empty (trailing comma)
      }
      _consumeNewline();
      break;
    }
    return _CsvRecord(startLine, fields);
  }

  String _readQuotedField() {
    final buffer = StringBuffer();
    _pos++; // opening quote
    while (!_eof) {
      final c = _s[_pos];
      if (c == '"') {
        if (_pos + 1 < _s.length && _s[_pos + 1] == '"') {
          buffer.write('"');
          _pos += 2;
          continue;
        }
        _pos++; // closing quote
        break;
      }
      if (c == '\r' || c == '\n') {
        // Keep embedded line breaks exactly as written (CRLF stays CRLF).
        if (c == '\r' && _pos + 1 < _s.length && _s[_pos + 1] == '\n') {
          buffer.write('\r\n');
          _pos += 2;
        } else {
          buffer.write(c);
          _pos++;
        }
        _line++;
        continue;
      }
      buffer.write(c);
      _pos++;
    }
    // Lenient: stray characters between a closing quote and the delimiter are
    // part of the field instead of being dropped or treated as an error.
    while (!_eof) {
      final c = _s[_pos];
      if (c == ',' || c == '\r' || c == '\n') break;
      buffer.write(c);
      _pos++;
    }
    return buffer.toString();
  }
}
