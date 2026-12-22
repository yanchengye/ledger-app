import 'dart:typed_data';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:ledger_core/ledger_core.dart';

import '../../services/csv_transfer_service.dart';
import '../../state/app_state.dart';
import '../../theme/app_theme.dart';

/// 导入导出页：把当前账本的账单导出为 CSV，或从 CSV 文件导入账单到当前账本。
///
/// 入口（「我的」页）由外部负责跳转：`Navigator.of(context).push(
/// MaterialPageRoute(builder: (_) => const CsvTransferPage()))`。
class CsvTransferPage extends StatefulWidget {
  const CsvTransferPage({super.key});

  @override
  State<CsvTransferPage> createState() => _CsvTransferPageState();
}

class _CsvTransferPageState extends State<CsvTransferPage> {
  CsvExportRange _range = CsvExportRange.all;

  bool _exporting = false;
  bool _importBusy = false;

  /// 当前区间内将要导出的条数；正在加载时为 null。
  int? _exportCount;

  /// 防止旧的计数请求覆盖新的结果。
  int _countRequest = 0;

  String? _lastLedgerId;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // AppScope 是 InheritedNotifier：状态每次通知都会走到这里。只有当前账本
    // 变了才重新统计，避免每次 notify 都查库。
    final ledgerId = AppScope.of(context).activeLedger?.id;
    if (ledgerId != _lastLedgerId) {
      _lastLedgerId = ledgerId;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _refreshCount();
      });
    }
  }

  Future<void> _refreshCount() async {
    final state = AppScope.read(context);
    final ledger = state.activeLedger;
    final request = ++_countRequest;
    if (ledger == null) {
      if (mounted) setState(() => _exportCount = 0);
      return;
    }
    if (mounted) setState(() => _exportCount = null);
    try {
      final entries = await csvExportEntriesFor(state, ledger, _range);
      if (!mounted || request != _countRequest) return;
      setState(() => _exportCount = entries.length);
    } catch (_) {
      if (!mounted || request != _countRequest) return;
      setState(() => _exportCount = null);
    }
  }

  void _snack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(message, maxLines: 3, overflow: TextOverflow.ellipsis),
        ),
      );
  }

  void _selectRange(CsvExportRange range) {
    if (_range == range || _exporting) return;
    setState(() => _range = range);
    _refreshCount();
  }

  // ------------------------------------------------------------------ export

  Future<void> _export() async {
    if (_exporting) return;
    final state = AppScope.read(context);
    if (state.activeLedger == null) {
      _snack('没有可导出的账本');
      return;
    }
    setState(() => _exporting = true);
    try {
      final result = await exportLedgerCsv(
        state,
        range: _range,
        now: DateTime.now(),
      );
      if (!mounted) return;
      if (result.canceled) {
        _snack('已取消导出');
      } else if (result.message != null) {
        _snack('导出失败：${result.message}');
      } else if (result.savedPath != null) {
        _snack('CSV 已保存：${result.savedPath}');
      } else {
        _snack('已生成 CSV，请在分享面板中选择保存位置');
      }
    } catch (e) {
      _snack('导出失败：$e');
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  // ------------------------------------------------------------------ import

  Future<void> _pickAndImport() async {
    if (_importBusy) return;
    final state = AppScope.read(context);
    final ledger = state.activeLedger;
    if (ledger == null) {
      _snack('没有可导入的账本');
      return;
    }
    setState(() => _importBusy = true);
    try {
      final XFile? file = await openFile(
        acceptedTypeGroups: const [
          XTypeGroup(label: 'CSV 文件', extensions: ['csv', 'txt']),
        ],
      );
      if (file == null) return; // 用户取消选择

      final int size;
      try {
        size = await file.length();
      } catch (_) {
        // 个别平台不提供长度：读出来再判断。
        final bytes = await file.readAsBytes();
        return await _importBytes(state, ledger, bytes);
      }
      if (size > kCsvImportMaxBytes) {
        _snack('文件过大（超过 5 MB），无法导入');
        return;
      }
      final bytes = await file.readAsBytes();
      await _importBytes(state, ledger, bytes);
    } catch (e) {
      if (mounted) _snack('读取文件失败：${_friendly(e)}');
    } finally {
      if (mounted) setState(() => _importBusy = false);
    }
  }

  Future<void> _importBytes(
    AppState state,
    Ledger ledger,
    Uint8List bytes,
  ) async {
    if (bytes.length > kCsvImportMaxBytes) {
      _snack('文件过大（超过 5 MB），无法导入');
      return;
    }
    final text = decodeCsvUtf8(bytes);
    if (text == null) {
      _snack('文件不是有效的 UTF-8 文本');
      return;
    }
    final CsvImportResult preview;
    try {
      preview = await prepareCsvImport(state, text, ledger);
    } catch (e) {
      _snack('解析 CSV 失败：${_friendly(e)}');
      return;
    }
    if (!mounted) return;
    // 文件已经读完、解析完成：先停掉按钮上的转圈，再弹对话框 / 执行导入。
    setState(() => _importBusy = false);
    if (preview.hasFatalError) {
      await _showFatalDialog(preview.fatalError!);
      return;
    }

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (_) => _ImportPreviewDialog(
        preview: preview,
        ledgerName: ledger.name,
      ),
    );
    if (confirmed != true || !mounted) return;
    if (preview.rows.isEmpty) return;

    setState(() => _importBusy = true);
    try {
      final result = await applyCsvImport(state, preview, ledger);
      if (!mounted) return;
      var message = result.message;
      if (result.skippedCount > 0) {
        message = '$message（重复跳过 ${result.skippedCount} 条）';
      }
      _snack(message);
      _refreshCount();
    } catch (e) {
      if (mounted) _snack('导入失败：${_friendly(e)}');
    } finally {
      if (mounted) setState(() => _importBusy = false);
    }
  }

  Future<void> _showFatalDialog(String message) async {
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: const Color(0xFFFBF6F0),
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
        title: const Text('无法导入'),
        content: Text(message, style: const TextStyle(height: 1.5)),
        actions: [
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('知道了'),
          ),
        ],
      ),
    );
  }

  String _friendly(Object error) {
    var text = error.toString();
    if (text.startsWith('Bad state: ')) {
      text = text.substring('Bad state: '.length);
    } else if (text.startsWith('Exception: ')) {
      text = text.substring('Exception: '.length);
    }
    return text;
  }

  // -------------------------------------------------------------------- view

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final ledger = state.activeLedger;
    return Scaffold(
      backgroundColor: const Color(0xFFF3E9DF),
      body: AppBackground(
        child: SafeArea(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(18, 10, 18, 40),
            children: [
              Row(
                children: [
                  RoundIconButton(
                    icon: Icons.arrow_back,
                    tooltip: '返回',
                    onTap: () => Navigator.of(context).maybePop(),
                  ),
                  const SizedBox(width: 10),
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '导入导出',
                          style: TextStyle(
                            fontSize: 19,
                            fontWeight: FontWeight.w700,
                            color: AppColors.ink,
                          ),
                        ),
                        SizedBox(height: 1),
                        Text(
                          'CSV 文件保存在本机，由你决定发给谁',
                          style: TextStyle(fontSize: 11, color: AppColors.ink3),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              _buildExportCard(state, ledger),
              const SizedBox(height: 14),
              _buildImportCard(state, ledger),
              const SizedBox(height: 16),
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 8),
                child: Text(
                  'CSV 是通用表格格式，可以用 Excel、WPS 或 Numbers 打开查看。'
                  '导入只读取日期、时间、类型、分类、金额、备注、付款人这几列，'
                  '不会修改或删除已有账单。',
                  style: TextStyle(
                    fontSize: 11.5,
                    height: 1.6,
                    color: AppColors.ink3,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildExportCard(AppState state, Ledger? ledger) {
    final rangeDetail = switch (_range) {
      CsvExportRange.month => '${state.month.year}年${state.month.month}月',
      CsvExportRange.year => '${state.month.year}年',
      CsvExportRange.all => '这个账本的全部账单',
    };
    final countText = _exportCount == null
        ? '正在统计…'
        : '共 $_exportCount 条账单';

    return GlassCard(
      padding: const EdgeInsets.fromLTRB(18, 18, 18, 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: AppColors.primary.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Icon(
                  Icons.file_upload_outlined,
                  size: 19,
                  color: AppColors.primaryDeep,
                ),
              ),
              const SizedBox(width: 10),
              const Expanded(
                child: Text(
                  '导出账单 CSV',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: AppColors.ink,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            ledger == null ? '还没有可用账本' : '当前账本「${ledger.name}」',
            style: const TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: AppColors.ink,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            '导出范围：$rangeDetail · $countText',
            style: const TextStyle(fontSize: 12, color: AppColors.ink2),
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final range in CsvExportRange.values)
                GlassPill(
                  active: _range == range,
                  onTap: _exporting ? null : () => _selectRange(range),
                  child: Text(range.label),
                ),
            ],
          ),
          const SizedBox(height: 16),
          SizedBox(
            width: double.infinity,
            height: 46,
            child: FilledButton.icon(
              onPressed: (_exporting || ledger == null) ? null : _export,
              icon: _exporting
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : const Icon(Icons.file_download_outlined, size: 18),
              label: Text(_exporting ? '正在导出…' : '导出 CSV'),
            ),
          ),
          const SizedBox(height: 8),
          const Text(
            'Windows 上会弹出「另存为」让你选择保存位置；手机上生成文件后会打开分享面板，'
            '由你决定存到哪里或发给谁。',
            style: TextStyle(fontSize: 11.5, height: 1.55, color: AppColors.ink3),
          ),
        ],
      ),
    );
  }

  Widget _buildImportCard(AppState state, Ledger? ledger) {
    return GlassCard(
      padding: const EdgeInsets.fromLTRB(18, 18, 18, 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: AppColors.primary.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Icon(
                  Icons.file_download_outlined,
                  size: 19,
                  color: AppColors.primaryDeep,
                ),
              ),
              const SizedBox(width: 10),
              const Expanded(
                child: Text(
                  '导入账单 CSV',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: AppColors.ink,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            ledger == null
                ? '支持本 App 导出的 CSV（列：日期,时间,类型,分类,金额(元),备注,付款人）。'
                : '支持本 App 导出的 CSV（列：日期,时间,类型,分类,金额(元),备注,付款人）。'
                    '导入到当前账本「${ledger.name}」；重复或格式错误的行会跳过，分类对不上会归入「其他」。',
            style: const TextStyle(
              fontSize: 12.5,
              height: 1.6,
              color: AppColors.ink2,
            ),
          ),
          const SizedBox(height: 14),
          SizedBox(
            width: double.infinity,
            height: 46,
            child: OutlinedButton.icon(
              onPressed: (_importBusy || ledger == null) ? null : _pickAndImport,
              icon: _importBusy
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.folder_open_outlined, size: 18),
              label: Text(_importBusy ? '正在处理…' : '选择 CSV 文件'),
            ),
          ),
          const SizedBox(height: 8),
          const Text(
            '仅支持 UTF-8 编码的 .csv / .txt 文件，大小不超过 5 MB。'
            '选择文件后先显示预览，确认后才会写入账本。',
            style: TextStyle(fontSize: 11.5, height: 1.55, color: AppColors.ink3),
          ),
        ],
      ),
    );
  }
}

/// 导入预览对话框：展示将导入 / 重复跳过 / 格式错误的条数，以及前几条错误原因。
class _ImportPreviewDialog extends StatelessWidget {
  const _ImportPreviewDialog({
    required this.preview,
    required this.ledgerName,
  });

  final CsvImportResult preview;
  final String ledgerName;

  static const int _maxIssuesShown = 8;

  @override
  Widget build(BuildContext context) {
    final importRows = preview.rows;
    final invalid = preview.invalidRows;
    final shownIssues = invalid.take(_maxIssuesShown).toList();
    final hiddenIssues = invalid.length - shownIssues.length;
    final fallback = preview.fallbackCategoryCount;

    return AlertDialog(
      backgroundColor: const Color(0xFFFBF6F0),
      surfaceTintColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 22, vertical: 24),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
      titlePadding: const EdgeInsets.fromLTRB(22, 20, 22, 6),
      contentPadding: const EdgeInsets.fromLTRB(22, 6, 22, 8),
      actionsPadding: const EdgeInsets.fromLTRB(12, 4, 12, 10),
      title: const Text(
        '导入预览',
        style: TextStyle(
          fontSize: 18,
          fontWeight: FontWeight.w700,
          color: AppColors.ink,
        ),
      ),
      content: SizedBox(
        width: 380,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 320),
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                _statLine(
                  '将导入 ${importRows.length} 条',
                  color: AppColors.primaryDeep,
                  bold: true,
                ),
                const SizedBox(height: 6),
                _statLine(
                  '重复跳过 ${preview.duplicateCount} 条',
                  color: AppColors.ink2,
                ),
                const SizedBox(height: 6),
                _statLine(
                  '格式错误 ${invalid.length} 条',
                  color: invalid.isEmpty ? AppColors.ink2 : AppColors.expense,
                ),
                if (fallback > 0) ...[
                  const SizedBox(height: 8),
                  Text(
                    '其中 $fallback 条分类无法识别，将归入「其他」或「其他收入」。',
                    style: const TextStyle(
                      fontSize: 12,
                      height: 1.5,
                      color: AppColors.warmInk,
                    ),
                  ),
                ],
                const SizedBox(height: 12),
                Text(
                  '导入到账本「$ledgerName」',
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: AppColors.ink,
                  ),
                ),
                if (invalid.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  const Text(
                    '格式错误的行（将被跳过）',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: AppColors.ink2,
                    ),
                  ),
                  const SizedBox(height: 4),
                  for (final issue in shownIssues)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 2),
                      child: Text(
                        '第 ${issue.line} 行：${issue.reason}',
                        style: const TextStyle(
                          fontSize: 12,
                          height: 1.45,
                          color: AppColors.expense,
                        ),
                      ),
                    ),
                  if (hiddenIssues > 0)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(
                        '……还有 $hiddenIssues 条格式错误未显示',
                        style: const TextStyle(
                          fontSize: 12,
                          color: AppColors.ink3,
                        ),
                      ),
                    ),
                ],
                if (importRows.isEmpty) ...[
                  const SizedBox(height: 12),
                  const Text(
                    '没有可导入的账单。',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: AppColors.warmInk,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed:
              importRows.isEmpty ? null : () => Navigator.of(context).pop(true),
          child: Text('导入 ${importRows.length} 条'),
        ),
      ],
    );
  }

  Widget _statLine(String text, {required Color color, bool bold = false}) {
    return Text(
      text,
      style: TextStyle(
        fontSize: 14,
        fontWeight: bold ? FontWeight.w700 : FontWeight.w500,
        color: color,
      ),
    );
  }
}