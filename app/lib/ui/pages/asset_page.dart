import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:ledger_core/ledger_core.dart';

import '../../state/app_state.dart';
import '../../theme/app_theme.dart';
import '../widgets/asset_icon.dart';
import '../widgets/ledger_actions.dart' show friendlyError;

/// 资产管理：用户自己填写的现金、房产、股票、黄金、基金、负债等。
/// 数据只保存在本机，不上传云端，也不与账本/账单联动。
class AssetPage extends StatelessWidget {
  const AssetPage({super.key});

  Future<void> _add(BuildContext context, AssetKind kind) async {
    final state = AppScope.read(context);
    final result = await showDialog<_AssetEditResult>(
      context: context,
      builder: (_) => _AssetEditorDialog(initialKind: kind),
    );
    if (result == null || result.deleted) return;
    try {
      await state.addAssetAccount(
        name: result.name,
        kind: result.kind,
        category: result.category,
        balanceCents: result.balanceCents,
      );
      if (!context.mounted) return;
      _snack(context, '已添加${result.kind == AssetKind.liability ? '负债' : '资产'}「${result.name}」');
    } catch (e) {
      if (!context.mounted) return;
      _snack(context, '保存失败：${friendlyError(e)}');
    }
  }

  Future<void> _edit(BuildContext context, AssetAccount account) async {
    final state = AppScope.read(context);
    final result = await showDialog<_AssetEditResult>(
      context: context,
      builder: (_) => _AssetEditorDialog(account: account),
    );
    if (result == null || !context.mounted) return;
    try {
      if (result.deleted) {
        final confirmed = await showDialog<bool>(
          context: context,
          builder: (dialogContext) => AlertDialog(
            backgroundColor: const Color(0xFFFBF6F0),
            surfaceTintColor: Colors.transparent,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
            title: const Text('删除资产'),
            content: Text('确定删除「${account.name}」吗？删除后无法恢复。'),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(false),
                child: const Text('取消'),
              ),
              FilledButton(
                onPressed: () => Navigator.of(dialogContext).pop(true),
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.expense,
                  foregroundColor: Colors.white,
                ),
                child: const Text('删除'),
              ),
            ],
          ),
        );
        if (confirmed != true) return;
        await state.deleteAssetAccount(account.id);
        if (!context.mounted) return;
        _snack(context, '已删除「${account.name}」');
        return;
      }
      await state.updateAssetAccount(
        id: account.id,
        name: result.name,
        kind: result.kind,
        category: result.category,
        balanceCents: result.balanceCents,
      );
      if (!context.mounted) return;
      _snack(context, '已保存');
    } catch (e) {
      if (!context.mounted) return;
      _snack(context, '保存失败：${friendlyError(e)}');
    }
  }

  void _snack(BuildContext context, String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final assets = state.assets.where((a) => !a.isLiability).toList();
    final liabilities = state.assets.where((a) => a.isLiability).toList();
    final summary = state.assetSummary;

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
                          '资产管理',
                          style: TextStyle(
                            fontSize: 19,
                            fontWeight: FontWeight.w700,
                            color: AppColors.ink,
                          ),
                        ),
                        SizedBox(height: 1),
                        Text(
                          '仅保存在本机，不会同步到云端',
                          style: TextStyle(fontSize: 11, color: AppColors.ink3),
                        ),
                      ],
                    ),
                  ),
                  RoundIconButton(
                    icon: Icons.add,
                    tooltip: '添加资产',
                    onTap: () => _add(context, AssetKind.asset),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              _NetWorthCard(summary: summary),
              if (state.assets.isEmpty)
                _buildEmpty(context)
              else ...[
                if (assets.isNotEmpty) ...[
                  SectionTitle(
                    title: '资产 · ${assets.length} 项',
                    action: '＋ 添加资产',
                    onAction: () => _add(context, AssetKind.asset),
                  ),
                  _AccountCard(accounts: assets, onTap: (a) => _edit(context, a)),
                ],
                if (liabilities.isNotEmpty) ...[
                  SectionTitle(
                    title: '负债 · ${liabilities.length} 项',
                    action: '＋ 添加负债',
                    onAction: () => _add(context, AssetKind.liability),
                  ),
                  _AccountCard(
                      accounts: liabilities, onTap: (a) => _edit(context, a)),
                ],
                if (assets.isEmpty) ...[
                  SectionTitle(
                    title: '资产',
                    action: '＋ 添加资产',
                    onAction: () => _add(context, AssetKind.asset),
                  ),
                ],
                const SizedBox(height: 18),
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 8),
                  child: Text(
                    '金额由你手动填写。点击某项可修改名称、分类或金额，也可以删除。'
                    '资产和负债只在「我的 → 资产管理」里展示，不影响账本收支和预算。',
                    style: TextStyle(
                      fontSize: 11.5,
                      height: 1.6,
                      color: AppColors.ink3,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildEmpty(BuildContext context) {
    return GlassCard(
      margin: const EdgeInsets.only(top: 16),
      padding: const EdgeInsets.fromLTRB(18, 26, 18, 22),
      child: Column(
        children: [
          const Icon(Icons.savings_outlined, size: 36, color: AppColors.ink3),
          const SizedBox(height: 10),
          const Text(
            '还没有记录资产',
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w600,
              color: AppColors.ink,
            ),
          ),
          const SizedBox(height: 6),
          const Text(
            '把现金、房产、股票、黄金、基金、负债等记在这里，就能随时看到自己的净资产。',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 12.5, height: 1.55, color: AppColors.ink2),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: FilledButton.icon(
                  onPressed: () => _add(context, AssetKind.asset),
                  icon: const Icon(Icons.add, size: 18),
                  label: const Text('添加资产'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => _add(context, AssetKind.liability),
                  icon: const Icon(Icons.add, size: 18),
                  label: const Text('添加负债'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _NetWorthCard extends StatelessWidget {
  const _NetWorthCard({required this.summary});

  final AssetSummary summary;

  @override
  Widget build(BuildContext context) {
    final total = summary.totalAssetsCents + summary.totalLiabilitiesCents;
    final assetRatio = total == 0
        ? 0.0
        : summary.totalAssetsCents / total;
    return GlassCard(
      radius: 26,
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            '净资产',
            style: TextStyle(fontSize: 12.5, color: AppColors.ink2),
          ),
          const SizedBox(height: 4),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              formatAssetMoney(summary.netWorthCents),
              style: TextStyle(
                fontSize: 32,
                fontWeight: FontWeight.w700,
                letterSpacing: -0.5,
                height: 1.2,
                color: summary.netWorthCents < 0
                    ? AppColors.expense
                    : AppColors.ink,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
          const SizedBox(height: 2),
          const Text(
            '总资产 − 总负债',
            style: TextStyle(fontSize: 11, color: AppColors.ink3),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: _SummaryCell(
                  label: '总资产',
                  value: formatAssetMoney(summary.totalAssetsCents),
                  count: '${summary.assetCount} 项',
                  dot: AppColors.primary,
                ),
              ),
              Container(
                width: 1,
                height: 34,
                color: const Color(0x14463728),
              ),
              Expanded(
                child: _SummaryCell(
                  label: '总负债',
                  value: formatAssetMoney(summary.totalLiabilitiesCents),
                  count: '${summary.liabilityCount} 项',
                  dot: AppColors.expense,
                  padLeft: 14,
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          ClipRRect(
            borderRadius: BorderRadius.circular(3),
            child: SizedBox(
              height: 5,
              child: Row(
                children: [
                  if (assetRatio > 0)
                    Expanded(
                      flex: (assetRatio * 1000).round().clamp(1, 999),
                      child: const ColoredBox(color: AppColors.primary),
                    ),
                  Expanded(
                    flex: ((1 - assetRatio) * 1000).round().clamp(1, 999),
                    child: const ColoredBox(color: Color(0x22E5483C)),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SummaryCell extends StatelessWidget {
  const _SummaryCell({
    required this.label,
    required this.value,
    required this.count,
    required this.dot,
    this.padLeft = 0,
  });

  final String label;
  final String value;
  final String count;
  final Color dot;
  final double padLeft;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(left: padLeft),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 7,
                height: 7,
                decoration: BoxDecoration(color: dot, shape: BoxShape.circle),
              ),
              const SizedBox(width: 5),
              Text(label,
                  style: const TextStyle(fontSize: 11.5, color: AppColors.ink2)),
              const SizedBox(width: 4),
              Text(count,
                  style: const TextStyle(fontSize: 10.5, color: AppColors.ink3)),
            ],
          ),
          const SizedBox(height: 4),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              value,
              style: const TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w600,
                color: AppColors.ink,
                fontFeatures: [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _AccountCard extends StatelessWidget {
  const _AccountCard({required this.accounts, required this.onTap});

  final List<AssetAccount> accounts;
  final ValueChanged<AssetAccount> onTap;

  @override
  Widget build(BuildContext context) {
    return GlassCard(
      padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 6),
      child: Column(
        children: [
          for (var i = 0; i < accounts.length; i++) ...[
            if (i > 0)
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 12),
                child: Divider(),
              ),
            _AccountRow(account: accounts[i], onTap: () => onTap(accounts[i])),
          ],
        ],
      ),
    );
  }
}

class _AccountRow extends StatelessWidget {
  const _AccountRow({required this.account, required this.onTap});

  final AssetAccount account;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final amount = account.isLiability
        ? '−¥${formatCents(account.balanceCents)}'
        : '¥${formatCents(account.balanceCents)}';
    return InkWell(
      borderRadius: BorderRadius.circular(18),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 11),
        child: Row(
          children: [
            AssetCategoryIcon(category: account.category, size: 38, iconSize: 19),
            const SizedBox(width: 11),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    account.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: AppColors.ink,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    assetCategoryLabel(account.category),
                    style: const TextStyle(fontSize: 11, color: AppColors.ink3),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 150),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerRight,
                child: Text(
                  amount,
                  style: TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w600,
                    color: account.isLiability
                        ? AppColors.expense
                        : AppColors.ink,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
            ),
            const SizedBox(width: 2),
            const Icon(Icons.chevron_right, size: 18, color: AppColors.ink3),
          ],
        ),
      ),
    );
  }
}

class _AssetEditResult {
  const _AssetEditResult({
    required this.name,
    required this.kind,
    required this.category,
    required this.balanceCents,
  }) : deleted = false;

  const _AssetEditResult.deleted()
      : name = '',
        kind = AssetKind.asset,
        category = '',
        balanceCents = 0,
        deleted = true;

  final String name;
  final AssetKind kind;
  final String category;
  final int balanceCents;
  final bool deleted;
}

/// 新增 / 编辑资产或负债的对话框。
class _AssetEditorDialog extends StatefulWidget {
  const _AssetEditorDialog({this.account, this.initialKind = AssetKind.asset});

  final AssetAccount? account;
  final AssetKind initialKind;

  @override
  State<_AssetEditorDialog> createState() => _AssetEditorDialogState();
}

class _AssetEditorDialogState extends State<_AssetEditorDialog> {
  late AssetKind _kind;
  late String _category;
  late final TextEditingController _nameController;
  late final TextEditingController _balanceController;
  String? _nameError;
  String? _balanceError;

  bool get _editing => widget.account != null;

  @override
  void initState() {
    super.initState();
    final a = widget.account;
    _kind = a?.kind ?? widget.initialKind;
    _category = a?.category ?? assetCategoriesFor(_kind).first.key;
    _nameController = TextEditingController(text: a?.name ?? '');
    _balanceController = TextEditingController(
      text: a == null ? '' : formatCents(a.balanceCents, grouping: false),
    );
  }

  @override
  void dispose() {
    _nameController.dispose();
    _balanceController.dispose();
    super.dispose();
  }

  void _setKind(AssetKind kind) {
    if (_kind == kind) return;
    setState(() {
      _kind = kind;
      // Pick a sensible first category of the new kind.
      final cats = assetCategoriesFor(kind);
      if (!cats.any((c) => c.key == _category)) {
        _category = cats.first.key;
      }
    });
  }

  void _submit() {
    final name = _nameController.text.trim();
    final amountError = validateAssetAmountText(_balanceController.text);
    String? nameError;
    if (name.isEmpty) nameError = '请输入名称';
    if (name.length > 20) nameError = '名称最多 20 个字';
    if (nameError != null || amountError != null) {
      setState(() {
        _nameError = nameError;
        _balanceError = amountError;
      });
      return;
    }
    final cents = parseAssetCents(_balanceController.text)!;
    Navigator.of(context).pop(_AssetEditResult(
      name: name,
      kind: _kind,
      category: _category,
      balanceCents: cents,
    ));
  }

  @override
  Widget build(BuildContext context) {
    final categories = assetCategoriesFor(_kind);
    return Dialog(
      backgroundColor: const Color(0xFFFBF6F0),
      insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 10),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      _editing ? '编辑${_kind == AssetKind.liability ? '负债' : '资产'}' : '添加资产 / 负债',
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                        color: AppColors.ink,
                      ),
                    ),
                  ),
                  if (_editing)
                    IconButton(
                      tooltip: '删除',
                      visualDensity: VisualDensity.compact,
                      icon: const Icon(Icons.delete_outline_rounded,
                          size: 20, color: AppColors.ink3),
                      onPressed: () =>
                          Navigator.of(context).pop(const _AssetEditResult.deleted()),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              // 资产 / 负债切换
              Row(
                children: [
                  Expanded(
                    child: _KindButton(
                      key: const ValueKey('asset-kind-asset'),
                      label: '资产',
                      subtitle: '拥有的',
                      icon: Icons.trending_up_rounded,
                      selected: _kind == AssetKind.asset,
                      onTap: () => _setKind(AssetKind.asset),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _KindButton(
                      key: const ValueKey('asset-kind-liability'),
                      label: '负债',
                      subtitle: '欠别人的',
                      icon: Icons.trending_down_rounded,
                      selected: _kind == AssetKind.liability,
                      onTap: () => _setKind(AssetKind.liability),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              const Text('分类',
                  style: TextStyle(fontSize: 12, color: AppColors.ink2)),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final c in categories)
                    _CategoryChip(
                      category: c,
                      selected: c.key == _category,
                      onTap: () => setState(() => _category = c.key),
                    ),
                ],
              ),
              const SizedBox(height: 14),
              TextField(
                key: const ValueKey('asset-name-field'),
                controller: _nameController,
                maxLength: 20,
                textInputAction: TextInputAction.next,
                onChanged: (_) {
                  if (_nameError != null) setState(() => _nameError = null);
                },
                decoration: InputDecoration(
                  labelText: '名称',
                  hintText: _kind == AssetKind.liability
                      ? '例如：招行信用卡、房贷'
                      : '例如：工资卡、自住房、金条',
                  errorText: _nameError,
                  counterText: '',
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                key: const ValueKey('asset-balance-field'),
                controller: _balanceController,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                inputFormatters: [
                  FilteringTextInputFormatter.allow(RegExp(r'[0-9.,，]')),
                ],
                textInputAction: TextInputAction.done,
                onSubmitted: (_) => _submit(),
                onChanged: (_) {
                  if (_balanceError != null) setState(() => _balanceError = null);
                },
                decoration: InputDecoration(
                  labelText: _kind == AssetKind.liability ? '欠款金额' : '当前金额',
                  prefixText: '¥ ',
                  hintText: '例如 50000',
                  errorText: _balanceError,
                  helperText: _kind == AssetKind.liability
                      ? '填写目前还欠的金额，会从净资产中扣除'
                      : '填写当前大致价值，之后随时可以修改',
                  helperMaxLines: 2,
                ),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  TextButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text('取消'),
                  ),
                  const Spacer(),
                  FilledButton(
                    key: const ValueKey('asset-save-button'),
                    onPressed: _submit,
                    child: Text(_editing ? '保存' : '添加'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _KindButton extends StatelessWidget {
  const _KindButton({
    super.key,
    required this.label,
    required this.subtitle,
    required this.icon,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final String subtitle;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? AppColors.primary.withValues(alpha: 0.14) : Colors.transparent,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: selected ? AppColors.primary : const Color(0x1F463728),
              width: selected ? 1.4 : 1,
            ),
          ),
          child: Row(
            children: [
              Icon(icon,
                  size: 18,
                  color: selected ? AppColors.primaryDeep : AppColors.ink2),
              const SizedBox(width: 7),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      label,
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                        color: selected ? AppColors.primaryDeep : AppColors.ink,
                      ),
                    ),
                    Text(subtitle,
                        style: const TextStyle(fontSize: 10.5, color: AppColors.ink3)),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CategoryChip extends StatelessWidget {
  const _CategoryChip({
    required this.category,
    required this.selected,
    required this.onTap,
  });

  final AssetCategory category;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final visual = AssetVisual.of(category.key);
    return Semantics(
      button: true,
      selected: selected,
      label: category.label,
      child: InkWell(
        key: ValueKey('asset-category-${category.key}'),
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
          decoration: BoxDecoration(
            color: selected ? Colors.white : Colors.white.withValues(alpha: 0.45),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: selected ? AppColors.primary : const Color(0x1F463728),
              width: selected ? 1.4 : 1,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(visual.icon,
                  size: 16, color: selected ? AppColors.primaryDeep : visual.ink),
              const SizedBox(width: 5),
              Text(
                category.label,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                  color: selected ? AppColors.primaryDeep : AppColors.ink,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
