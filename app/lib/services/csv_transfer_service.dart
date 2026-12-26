/// CSV 导入导出服务：把核心层的纯 Dart CSV 能力接到 [AppState] / 本地存储
/// 与系统文件选择、分享面板上。
///
/// * 导出：读取当前账本在所选区间内的账单 → [buildEntriesCsv]/[utf8CsvBytes]
///   → Windows 用「另存为」对话框写到用户挑选的位置；Android/iOS（以及
///   对话框不可用时）写到临时目录后打开系统分享面板。
/// * 导入：解析 CSV → [CsvImportResult] 预览 → 用户确认后逐条调用
///   [AppState.addEntry]。
///
/// 所有对外函数都不会把异常抛给界面：失败时在返回结果里给出中文原因。
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart' show debugPrint;
import 'package:ledger_core/ledger_core.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../state/app_state.dart';

/// 导入文件的大小上限（5 MB）：超过后直接提示，不读取解析。
const int kCsvImportMaxBytes = 5 * 1024 * 1024;

/// 导出范围：当前选中月 / 当前选中年 / 整个账本。
enum CsvExportRange {
  month('本月', '本月'),
  year('本年', '本年'),
  all('全部', '全部账单');

  const CsvExportRange(this.label, this.filePart);

  /// 界面上的胶囊文字：本月 / 本年 / 全部。
  final String label;

  /// 文件名里的范围部分：本月 / 本年 / 全部账单。
  final String filePart;
}

// ------------------------------------------------------------------- export

/// 一次导出的结果。
class CsvExportResult {
  const CsvExportResult({
    this.savedPath,
    this.tempPath,
    this.count = 0,
    this.canceled = false,
    this.viaShare = false,
    this.shareStatus,
    this.message,
  });

  /// Windows「另存为」成功后用户选择的保存路径。
  final String? savedPath;

  /// 分享方式导出时，临时文件的路径（位于系统临时目录）。
  final String? tempPath;

  /// 本次导出的账单条数（已删除的账单不计入）。
  final int count;

  /// 用户在保存对话框里点了取消。
  final bool canceled;

  /// 是否已生成临时文件并调用了系统分享面板。
  final bool viaShare;

  /// 分享面板的返回状态；[ShareResultStatus.unavailable] 表示平台不提供
  /// 结果反馈（文件仍已生成），[ShareResultStatus.dismissed] 表示用户关掉
  /// 了分享面板。两种情况都不算导出失败。
  final ShareResultStatus? shareStatus;

  /// 失败原因（中文）；成功或取消时为 null。
  final String? message;

  /// 成功（保存到用户选择的位置，或已生成文件并打开分享面板）。
  bool get ok => message == null && !canceled;

  @override
  String toString() => 'CsvExportResult(savedPath: $savedPath, tempPath: $tempPath, '
      'count: $count, canceled: $canceled, viaShare: $viaShare, '
      'shareStatus: $shareStatus, message: $message)';
}

/// 计算导出区间的毫秒边界；`null` 表示不设该边界（全部账单）。
({int? fromMs, int? toMs}) csvExportRangeBounds(
  AppState state,
  CsvExportRange range,
) {
  switch (range) {
    case CsvExportRange.month:
      return (fromMs: state.month.fromMs, toMs: state.month.toMs);
    case CsvExportRange.year:
      final y = state.month.year;
      return (
        fromMs: DateTime(y, 1, 1).millisecondsSinceEpoch,
        toMs: DateTime(y + 1, 1, 1).millisecondsSinceEpoch,
      );
    case CsvExportRange.all:
      return (fromMs: null, toMs: null);
  }
}

/// 将要被导出的账单（未删除，按发生时间倒序），界面用它的长度显示条数。
Future<List<LedgerEntry>> csvExportEntriesFor(
  AppState state,
  Ledger ledger,
  CsvExportRange range,
) async {
  final bounds = csvExportRangeBounds(state, range);
  final entries = await state.store.entriesForLedger(
    ledger.id,
    fromMs: bounds.fromMs,
    toMs: bounds.toMs,
  );
  return entries.where((e) => !e.isDeleted).toList(growable: false);
}

/// 清理文件名片段：替换 Windows 不允许的字符与控制字符、压缩空白、去掉
/// 末尾的点和空格，并按字符（rune）限制长度。结果永远非空。
String sanitizeCsvFileNamePart(String raw, {int maxLength = 40}) {
  var text = raw
      .replaceAll(RegExp(r'[\\/:*?"<>|\x00-\x1F\x7F]'), '_')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim()
      .replaceAll(RegExp(r'[. ]+$'), '');
  final runes = text.runes.toList();
  if (runes.length > maxLength) {
    text = String.fromCharCodes(runes.sublist(0, maxLength));
    text = text.replaceAll(RegExp(r'[. ]+$'), '').trim();
  }
  if (text.isEmpty || text == '.' || text == '..') return '账本';
  return text;
}

String _two(int n) => n.toString().padLeft(2, '0');

/// 导出文件名，例如 `爱记账-我的账本-全部账单-20261222-1730.csv`。
/// [appName] 为用户自定义的应用名称（默认「爱记账」）。
String csvExportFileName({
  required String ledgerName,
  required CsvExportRange range,
  required DateTime at,
  String appName = '爱记账',
}) {
  final safeName = sanitizeCsvFileNamePart(ledgerName);
  final stamp = '${at.year.toString().padLeft(4, '0')}${_two(at.month)}'
      '${_two(at.day)}-${_two(at.hour)}${_two(at.minute)}';
  final safeApp = sanitizeCsvFileNamePart(appName);
  final fileName = '$safeApp-$safeName-${range.filePart}-$stamp.csv';
  // 整个文件名也走一遍替换，保证任何输入都得到合法的 Windows 文件名。
  return fileName.replaceAll(RegExp(r'[\\/:*?"<>|\x00-\x1F\x7F]'), '_');
}

String _describeError(Object error) {
  var text = error.toString();
  const badState = 'Bad state: ';
  if (text.startsWith(badState)) {
    text = text.substring(badState.length);
  } else if (text.startsWith('Exception: ')) {
    text = text.substring('Exception: '.length);
  }
  return text.trim();
}

/// 把当前账本在 [range] 区间内的账单导出为 CSV。
///
/// * Windows：弹出「另存为」对话框，用户取消则返回 `canceled: true`；
///   对话框不可用（抛异常）时退回到「临时文件 + 分享面板」。
/// * Android/iOS 等：写入临时目录后调用 [SharePlus.instance.share]，
///   `dismissed` / `unavailable` 都不视为失败。
/// * 任何失败都体现在返回值的 [CsvExportResult.message] 中，不抛异常。
Future<CsvExportResult> exportLedgerCsv(
  AppState state, {
  CsvExportRange range = CsvExportRange.all,
  DateTime? now,
}) async {
  final now0 = now ?? DateTime.now();
  var count = 0;
  try {
    final ledger = state.activeLedger;
    if (ledger == null) {
      return const CsvExportResult(message: '没有可导出的账本');
    }
    final entries = await csvExportEntriesFor(state, ledger, range);
    count = entries.length;
    final bytes = Uint8List.fromList(utf8CsvBytes(entries, exportedAt: now0));
    final fileName = csvExportFileName(
      ledgerName: ledger.name,
      range: range,
      at: now0,
      appName: state.appName,
    );

    if (Platform.isWindows) {
      FileSaveLocation? location;
      var dialogUnavailable = false;
      try {
        location = await getSaveLocation(
          suggestedName: fileName,
          acceptedTypeGroups: const [
            XTypeGroup(label: 'CSV', extensions: ['csv']),
          ],
        );
      } catch (e) {
        // getSaveLocation 在没有对话框实现的平台上会抛异常：退回分享方式，
        // 让用户仍然能把文件存下来。
        dialogUnavailable = true;
        debugPrint('CSV 另存为对话框不可用，改用分享方式: $e');
      }
      if (!dialogUnavailable) {
        if (location == null) {
          return CsvExportResult(count: count, canceled: true);
        }
        var path = location.path;
        if (p.extension(path).isEmpty) path = '$path.csv';
        await File(path).writeAsBytes(bytes, flush: true);
        return CsvExportResult(savedPath: path, count: count);
      }
    }

    return await _shareCsvBytes(
      bytes,
      fileName: fileName,
      range: range,
      ledgerName: ledger.name,
      count: count,
      appName: state.appName,
    );
  } catch (e) {
    return CsvExportResult(
      count: count,
      message: '无法保存 CSV 文件：${_describeError(e)}',
    );
  }
}

Future<CsvExportResult> _shareCsvBytes(
  Uint8List bytes, {
  required String fileName,
  required CsvExportRange range,
  required String ledgerName,
  required int count,
  String appName = '爱记账',
}) async {
  final dir = await getTemporaryDirectory();
  final path = p.join(dir.path, fileName);
  final file = File(path);
  await file.writeAsBytes(bytes, flush: true);
  final subject = '$appName账单 · ${sanitizeCsvFileNamePart(ledgerName)} · ${range.filePart}';
  try {
    final result = await SharePlus.instance.share(
      ShareParams(
        files: [XFile(file.path, mimeType: 'text/csv', name: fileName)],
        subject: subject,
        title: '导出账单 CSV',
      ),
    );
    // dismissed（用户关掉分享面板）与 unavailable（平台不反馈结果）时文件
    // 都已生成，按「已生成 CSV」处理，不报错。
    return CsvExportResult(
      tempPath: path,
      count: count,
      viaShare: true,
      shareStatus: result.status,
    );
  } catch (e) {
    return CsvExportResult(
      tempPath: path,
      count: count,
      message: '已生成 CSV 文件，但无法打开分享面板：${_describeError(e)}',
    );
  }
}

// ------------------------------------------------------------------- import

/// 读取 CSV 文件内容并解析成预览结果。
///
/// 会先从本地库取出目标账本现有的全部账单（未删除），把它们的
/// [ledgerEntrySignature] 交给 [parseEntriesCsv] 做重复检测。只读，不会写入
/// 任何数据。
Future<CsvImportResult> prepareCsvImport(
  AppState state,
  String csvText,
  Ledger ledger,
) async {
  final existing = await state.store.entriesForLedger(ledger.id);
  return parseEntriesCsv(csvText, existing: existing);
}

/// 把文件字节解码为文本；不是合法 UTF-8 时返回 null（界面提示
/// 「文件不是有效的 UTF-8 文本」）。开头的 BOM 由解析器负责去掉。
String? decodeCsvUtf8(Uint8List bytes) {
  try {
    return utf8.decode(bytes, allowMalformed: false);
  } on FormatException {
    return null;
  }
}

/// 一次导入执行后的统计。
class CsvImportApplyResult {
  const CsvImportApplyResult({
    required this.importedCount,
    required this.failedCount,
    required this.skippedCount,
    this.firstError,
  });

  /// 成功写入的条数。
  final int importedCount;

  /// 写入时出错的条数。
  final int failedCount;

  /// 写入前复查时发现已存在（或本次已写入过）而跳过的条数。
  final int skippedCount;

  /// 第一条失败原因，便于界面补充说明。
  final String? firstError;

  /// 给 SnackBar 用的一句话，例如「已导入 3 条账单」或「已导入 2 条账单，失败 1 条」。
  String get message {
    if (failedCount > 0) {
      return '已导入 $importedCount 条账单，失败 $failedCount 条';
    }
    return '已导入 $importedCount 条账单';
  }

  @override
  String toString() => 'CsvImportApplyResult(imported: $importedCount, '
      'failed: $failedCount, skipped: $skippedCount, firstError: $firstError)';
}

/// 把 [parsed] 里校验通过的账单逐条写入 [ledger]。
///
/// 付款人映射：
/// * 家庭账本：按 `displayName.trim()` 匹配 `membersOf(familyId)`，命中则用
///   该成员的 `userId` / `displayName`；
/// * 个人账本或没有匹配到成员：记为当前用户（`state.userId` /
///   `state.displayName`）。
///
/// 写入前会再取一次账本现有账单做去重（防止预览之后数据已变化，或同一次预览
/// 被确认两次）；已存在的行计入 [CsvImportApplyResult.skippedCount]，不会重复
/// 写入。单条失败不会中断其余账单。不向调用方抛异常（除非取现有账单本身失败，
/// 此时由界面统一捕获并提示）。
Future<CsvImportApplyResult> applyCsvImport(
  AppState state,
  CsvImportResult parsed,
  Ledger ledger,
) async {
  var imported = 0;
  var failed = 0;
  var skipped = 0;
  String? firstError;

  final existing = await state.store.entriesForLedger(ledger.id);
  final known = <String>{
    for (final e in existing)
      if (!e.isDeleted) ledgerEntrySignature(e),
  };

  // 家庭账本：付款人昵称 -> 成员。个人账本不做映射，一律记为当前用户。
  final payerByNickname = <String, FamilyMember>{};
  final familyId = ledger.familyId;
  if (ledger.isFamily && familyId != null) {
    try {
      final members = await state.store.membersOf(familyId);
      for (final m in members) {
        payerByNickname.putIfAbsent(m.displayName.trim(), () => m);
      }
    } catch (e) {
      // 成员列表取不到时按「未匹配」处理：账单仍导入，付款人记为当前用户。
      debugPrint('读取家庭成员失败，付款人将记为当前用户: $e');
    }
  }

  for (final row in parsed.rows) {
    // 复查：预览之后数据可能已变化，或者同一份预览被确认了两次。
    if (!known.add(row.signature)) {
      skipped++;
      continue;
    }
    final payer = ledger.isFamily
        ? payerByNickname[row.payerName.trim()]
        : null;
    final payerId = payer?.userId ?? state.userId;
    final payerName = payer?.displayName ?? state.displayName;
    try {
      await state.addEntry(
        type: row.type,
        amountCents: row.amountCents,
        category: row.categoryKey,
        note: row.note,
        occurredAt: row.occurredAt,
        payerId: payerId,
        payerName: payerName,
        ledgerId: ledger.id,
      );
      imported++;
    } catch (e) {
      failed++;
      firstError ??= _describeError(e);
    }
  }

  return CsvImportApplyResult(
    importedCount: imported,
    failedCount: failed,
    skippedCount: skipped,
    firstError: firstError,
  );
}
