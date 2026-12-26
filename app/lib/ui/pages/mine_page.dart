import 'package:flutter/material.dart';
import 'package:ledger_core/ledger_core.dart';

import '../../state/app_state.dart';
import '../../theme/app_theme.dart';
import '../../services/avatar_service.dart';
import '../../services/app_window.dart';
import '../widgets/asset_icon.dart';
import '../widgets/database_capacity_card.dart';
import '../widgets/family_notification_switch.dart';
import '../widgets/ledger_actions.dart';
import '../widgets/user_avatar.dart';
import 'auth_page.dart';
import 'asset_page.dart';
import 'csv_transfer_page.dart';

/// Bottom-tab page: profile, ledger switcher, sync status and about info.
class MinePage extends StatefulWidget {
  const MinePage({super.key});

  @override
  State<MinePage> createState() => _MinePageState();
}

class _MinePageState extends State<MinePage> {
  bool _syncBusy = false;

  Future<void> _openAuth() async {
    await Navigator.of(
      context,
    ).push(MaterialPageRoute<void>(builder: (_) => const AuthPage()));
  }

  Future<void> _openAssets() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => const AssetPage()),
    );
  }

  Future<void> _openCsvTransfer() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => const CsvTransferPage()),
    );
  }

  /// 点击头像：从相册/文件选择一张图片，裁剪成 256 像素正方形 JPEG，
  /// 转成 base64 保存到本机并上传到服务器 profile。也可移除头像。
  Future<void> _editAvatar(AppState state) async {
    final hasAvatar = state.myAvatarBase64 != null;
    final action = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: const Color(0xFFFBF6F0),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: 10),
            Container(
              width: 36,
              height: 4,
              decoration: BoxDecoration(
                color: const Color(0x33463728),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            const SizedBox(height: 8),
            ListTile(
              leading: const Icon(Icons.photo_library_outlined,
                  color: AppColors.primaryDeep),
              title: Text(hasAvatar ? '更换头像' : '选择头像',
                  style: const TextStyle(fontWeight: FontWeight.w600)),
              onTap: () => Navigator.of(sheetContext).pop('pick'),
            ),
            if (hasAvatar)
              ListTile(
                leading: const Icon(Icons.delete_outline_rounded,
                    color: AppColors.expense),
                title: const Text('移除头像',
                    style: TextStyle(color: AppColors.expense)),
                onTap: () => Navigator.of(sheetContext).pop('remove'),
              ),
            ListTile(
              title: const Text('取消', textAlign: TextAlign.center),
              onTap: () => Navigator.of(sheetContext).pop(),
            ),
            const SizedBox(height: 6),
          ],
        ),
      ),
    );
    if (action == null || !mounted) return;
    String value = '';
    if (action == 'pick') {
      try {
        final picked = await AvatarPicker.pick();
        if (picked.canceled || picked.avatarBase64 == null) return;
        value = picked.avatarBase64!;
      } catch (e) {
        if (!mounted) return;
        _showSnack('选择头像失败：${e.toString().replaceFirst('FormatException: ', '')}');
        return;
      }
    }
    if (!mounted) return;
    try {
      final uploadError = await state.updateAvatar(value);
      if (!mounted) return;
      if (uploadError != null) {
        _showSnack('头像已保存在本机，但上传服务器失败：$uploadError');
      } else {
        _showSnack(value.isEmpty ? '已移除头像' : '头像已更新');
      }
    } catch (e) {
      if (!mounted) return;
      _showSnack('保存头像失败：$e');
    }
  }

  void _showSnack(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _switchLedger(Ledger ledger) async {
    final state = AppScope.read(context);
    await state.setActiveLedger(ledger.id);
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text('已切换到 ${ledger.name}')));
  }

  Future<void> _deleteLedger(Ledger ledger) async {
    final state = AppScope.read(context);
    await confirmAndDeleteLedger(context, state, ledger);
  }

  /// 切换预置的应用名称（见 [AppState.appNameOptions]）。名称本地持久化，
  /// 立刻影响应用内标题、关于页、CSV 文件名、Windows 窗口标题，Android 上
  /// 通过 activity-alias 切换桌面图标名（老桌面再固定一个同名快捷方式兜底）。
  Future<void> _editAppName(AppState state) async {
    final result = await showDialog<_AppNameResult>(
      context: context,
      builder: (_) => _AppNameDialog(initialName: state.appName),
    );
    if (result == null || !mounted) return;
    if (result.name == state.appName) return;
    final error = await state.updateAppName(
      result.name,
      pinShortcut: result.pinShortcut,
    );
    if (!mounted) return;
    if (error != null) {
      _showSnack(error);
      return;
    }
    if (result.pinShortcut && AppWindow.supportsShortcutPin) {
      _showSnack('名称已切换为「${state.appName}」；已请求在桌面创建同名快捷方式');
    } else {
      _showSnack('名称已切换为「${state.appName}」');
    }
  }

  Future<void> _editNickname(AppState state) async {
    final name = await showDialog<String>(
      context: context,
      builder: (_) => _NicknameDialog(initialName: state.displayName),
    );
    if (name == null || !mounted) return;
    final trimmed = name.trim();
    if (trimmed.isEmpty || trimmed == state.displayName) return;
    try {
      await state.updateDisplayName(trimmed);
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(const SnackBar(content: Text('昵称已更新')));
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text('保存失败：${friendlyError(e)}')));
    }
  }

  Future<void> _confirmSignOut() async {
    final state = AppScope.read(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('退出登录'),
        content: const Text('退出后将无法同步家庭账本，确定要退出吗？'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text(
              '退出登录',
              style: TextStyle(color: AppColors.expense),
            ),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    await state.signOut();
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(const SnackBar(content: Text('已退出登录')));
  }

  Future<void> _sync() async {
    if (_syncBusy) return;
    final state = AppScope.read(context);
    setState(() => _syncBusy = true);
    await state.syncNow();
    if (!mounted) return;
    setState(() => _syncBusy = false);

    final messenger = ScaffoldMessenger.of(context);
    if (state.syncError != null) {
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text('同步失败：${state.syncError}')));
    } else if (state.isCloudSignedIn) {
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(const SnackBar(content: Text('同步完成')));
    } else {
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(const SnackBar(content: Text('当前为本地模式，数据只存在本机')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);

    return ListView(
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 120),
      children: [
        const Text(
          '我的',
          style: TextStyle(
            fontSize: 19,
            fontWeight: FontWeight.w700,
            color: AppColors.ink,
          ),
        ),
        const SizedBox(height: 14),
        _ProfileCard(
          state: state,
          onLogin: _openAuth,
          onSignOut: _confirmSignOut,
          onEditName: () => _editNickname(state),
          onEditAvatar: () => _editAvatar(state),
        ),
        const SectionTitle(title: '账本'),
        _LedgerCard(state: state, onTapLedger: _switchLedger, onDelete: _deleteLedger),
        const SectionTitle(title: '资产'),
        _AssetCard(state: state, onTap: _openAssets),
        const SectionTitle(title: '数据与同步'),
        _CsvCard(onTap: _openCsvTransfer),
        const SizedBox(height: 10),
        FamilyNotificationSwitch(state: state),
        const SizedBox(height: 10),
        _SyncCard(state: state, busy: _syncBusy, onSync: _sync),
        const SizedBox(height: 10),
        DatabaseCapacityCard(state: state),
        const SizedBox(height: 10),
        _AppNameCard(state: state),
        const SectionTitle(title: '关于'),
        _AboutCard(appName: state.appName),
      ],
    );
  }
}

// --------------------------------------------------------------- profile

/// 「导入导出」入口：导出当前账本账单为 CSV，或从 CSV 导入。
class _CsvCard extends StatelessWidget {
  const _CsvCard({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GlassCard(
      key: const ValueKey('csv-entry-card'),
      radius: 22,
      padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
      onTap: onTap,
      child: Row(
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: AppColors.primary.withValues(alpha: 0.12),
            ),
            child: const Icon(
              Icons.swap_vert_rounded,
              size: 22,
              color: AppColors.primaryDeep,
            ),
          ),
          const SizedBox(width: 12),
          const Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '导入导出',
                  style: TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w600,
                    color: AppColors.ink,
                  ),
                ),
                SizedBox(height: 2),
                Text(
                  '导出账单为 CSV，或从 CSV 文件导入账单',
                  style: TextStyle(fontSize: 11.5, color: AppColors.ink3),
                ),
              ],
            ),
          ),
          const Icon(Icons.chevron_right, size: 20, color: AppColors.ink3),
        ],
      ),
    );
  }
}

/// 「资产管理」入口卡片：概览净资产、总资产、总负债，点击进入完整资产页。
class _AssetCard extends StatelessWidget {
  const _AssetCard({required this.state, required this.onTap});

  final AppState state;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final summary = state.assetSummary;
    final hasData = state.assets.isNotEmpty;
    return GlassCard(
      key: const ValueKey('asset-entry-card'),
      radius: 22,
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      onTap: onTap,
      child: Row(
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: AppColors.primary.withValues(alpha: 0.12),
            ),
            child: const Icon(
              Icons.savings_outlined,
              size: 22,
              color: AppColors.primaryDeep,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  '资产管理',
                  style: TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w600,
                    color: AppColors.ink,
                  ),
                ),
                const SizedBox(height: 2),
                if (!hasData)
                  const Text(
                    '记录现金、房产、股票、黄金、基金、负债等',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 11.5, color: AppColors.ink3),
                  )
                else
                  Text(
                    '${summary.assetCount} 项资产 · ${summary.liabilityCount} 项负债 · 仅本机',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 11.5, color: AppColors.ink3),
                  ),
              ],
            ),
          ),
          if (hasData) ...[
            const SizedBox(width: 8),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                const Text(
                  '净资产',
                  style: TextStyle(fontSize: 10.5, color: AppColors.ink3),
                ),
                const SizedBox(height: 1),
                Text(
                  formatAssetMoney(summary.netWorthCents),
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: summary.netWorthCents < 0
                        ? AppColors.expense
                        : AppColors.ink,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
          ],
          const SizedBox(width: 2),
          const Icon(Icons.chevron_right, size: 20, color: AppColors.ink3),
        ],
      ),
    );
  }
}

class _ProfileCard extends StatelessWidget {
  const _ProfileCard({
    required this.state,
    required this.onLogin,
    required this.onSignOut,
    required this.onEditName,
    required this.onEditAvatar,
  });

  final AppState state;
  final VoidCallback onLogin;
  final VoidCallback onSignOut;
  final VoidCallback onEditName;
  final VoidCallback onEditAvatar;

  @override
  Widget build(BuildContext context) {
    final signedIn = state.isCloudSignedIn;
    final secondary = signedIn ? (state.email ?? '已登录云端账号') : '本地账本';

    return GlassCard(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
      child: Column(
        children: [
          Row(
            children: [
              GestureDetector(
                key: const ValueKey('edit-avatar'),
                behavior: HitTestBehavior.opaque,
                onTap: onEditAvatar,
                child: Tooltip(
                  message: '点击更换头像',
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      _ProfileAvatar(
                        name: state.displayName,
                        avatarBase64: state.myAvatarBase64,
                      ),
                      Positioned(
                        right: -2,
                        bottom: -2,
                        child: Container(
                          width: 22,
                          height: 22,
                          decoration: BoxDecoration(
                            color: Colors.white,
                            shape: BoxShape.circle,
                            border: Border.all(color: const Color(0x1F463728)),
                            boxShadow: const [
                              BoxShadow(
                                color: Color(0x22120C08),
                                blurRadius: 4,
                                offset: Offset(0, 1),
                              ),
                            ],
                          ),
                          child: const Icon(
                            Icons.photo_camera_outlined,
                            size: 13,
                            color: AppColors.primaryDeep,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    InkWell(
                      key: const ValueKey('edit-nickname'),
                      borderRadius: BorderRadius.circular(8),
                      onTap: onEditName,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 1),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Flexible(
                              child: Text(
                                state.displayName,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 18,
                                  fontWeight: FontWeight.w700,
                                  color: AppColors.ink,
                                ),
                              ),
                            ),
                            const SizedBox(width: 4),
                            const Icon(
                              Icons.edit_outlined,
                              size: 15,
                              color: AppColors.ink3,
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        Icon(
                          signedIn
                              ? Icons.cloud_done_outlined
                              : Icons.phone_iphone,
                          size: 13,
                          color: AppColors.ink3,
                        ),
                        const SizedBox(width: 4),
                        Expanded(
                          child: Text(
                            secondary,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 12,
                              color: AppColors.ink2,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          SizedBox(
            width: double.infinity,
            child: signedIn
                ? GlassPill(
                    onTap: onSignOut,
                    child: const Text(
                      '退出登录',
                      style: TextStyle(color: AppColors.expense),
                    ),
                  )
                : GlassPill(
                    active: true,
                    onTap: onLogin,
                    child: const Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          Icons.cloud_outlined,
                          size: 15,
                          color: Colors.white,
                        ),
                        SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            '登录云端账号，开启家庭共享',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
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

class _ProfileAvatar extends StatelessWidget {
  const _ProfileAvatar({required this.name, this.avatarBase64});

  final String name;
  final String? avatarBase64;

  @override
  Widget build(BuildContext context) {
    final initial = _initialOf(name);
    return Container(
      width: 56,
      height: 56,
      alignment: Alignment.center,
      decoration: const BoxDecoration(
        shape: BoxShape.circle,
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [AppColors.primaryLight, AppColors.primaryDeep],
        ),
        boxShadow: [
          BoxShadow(
            color: Color(0x3316A6A3),
            blurRadius: 12,
            offset: Offset(0, 4),
          ),
        ],
      ),
      child: AvatarImage(
        base64: avatarBase64,
        size: 56,
        fallback: initial.isEmpty
            ? const Icon(Icons.person, size: 28, color: Colors.white)
            : Text(
                initial,
                style: const TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w700,
                  color: Colors.white,
                ),
              ),
      ),
    );
  }
}

// ---------------------------------------------------------------- ledgers

class _LedgerCard extends StatelessWidget {
  const _LedgerCard({
    required this.state,
    required this.onTapLedger,
    required this.onDelete,
  });

  final AppState state;
  final ValueChanged<Ledger> onTapLedger;
  final ValueChanged<Ledger> onDelete;

  @override
  Widget build(BuildContext context) {
    final ledgers = state.ledgers;
    return GlassCard(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      child: ledgers.isEmpty
          ? const Padding(
              padding: EdgeInsets.symmetric(vertical: 22),
              child: Center(
                child: Text(
                  '还没有账本',
                  style: TextStyle(fontSize: 12.5, color: AppColors.ink3),
                ),
              ),
            )
          : Column(
              children: [
                for (var i = 0; i < ledgers.length; i++) ...[
                  if (i > 0)
                    const Padding(
                      padding: EdgeInsets.symmetric(horizontal: 10),
                      child: Divider(height: 1),
                    ),
                  _LedgerTile(
                    ledger: ledgers[i],
                    active: ledgers[i].id == state.activeLedger?.id,
                    memberCount:
                        ledgers[i].id == state.activeLedger?.id &&
                            ledgers[i].isFamily
                        ? state.members.length
                        : null,
                    onTap: () => onTapLedger(ledgers[i]),
                    canDelete: state.canDeleteLedger(ledgers[i]),
                    onDelete: () => onDelete(ledgers[i]),
                  ),
                ],
              ],
            ),
    );
  }
}

class _LedgerTile extends StatelessWidget {
  const _LedgerTile({
    required this.ledger,
    required this.active,
    required this.memberCount,
    required this.onTap,
    this.canDelete = false,
    this.onDelete,
  });

  final Ledger ledger;
  final bool active;

  /// Only known for the currently active family ledger; null otherwise.
  final int? memberCount;
  final VoidCallback onTap;
  final bool canDelete;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    final isFamily = ledger.isFamily;
    final String note;
    if (isFamily) {
      note = memberCount != null && memberCount! > 0
          ? '${memberCount!} 人'
          : '家庭账本';
    } else {
      note = '个人账本';
    }

    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
          child: Row(
            children: [
              Container(
                width: 38,
                height: 38,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: isFamily ? AppColors.greenTint : AppColors.blueTint,
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  isFamily ? Icons.group_outlined : Icons.person_outline,
                  size: 19,
                  color: isFamily ? AppColors.greenInk : AppColors.blueInk,
                ),
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      ledger.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: active ? FontWeight.w700 : FontWeight.w600,
                        color: AppColors.ink,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        _KindTag(isFamily: isFamily),
                        const SizedBox(width: 6),
                        Text(
                          note,
                          style: const TextStyle(
                            fontSize: 11.5,
                            color: AppColors.ink3,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              if (active)
                const Icon(
                  Icons.check_circle,
                  size: 20,
                  color: AppColors.primary,
                )
              else if (!canDelete)
                const Icon(
                  Icons.chevron_right,
                  size: 20,
                  color: AppColors.ink3,
                ),
              if (canDelete && onDelete != null)
                IconButton(
                  tooltip: ledger.isFamily ? '删除或退出家庭账本' : '删除账本',
                  visualDensity: VisualDensity.compact,
                  iconSize: 19,
                  color: AppColors.ink3,
                  onPressed: onDelete,
                  icon: Icon(
                    ledger.isFamily
                        ? Icons.logout_rounded
                        : Icons.delete_outline_rounded,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _KindTag extends StatelessWidget {
  const _KindTag({required this.isFamily});

  final bool isFamily;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: isFamily ? AppColors.greenTint : AppColors.greyTint,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        isFamily ? '家庭' : '个人',
        style: TextStyle(
          fontSize: 10.5,
          fontWeight: FontWeight.w600,
          color: isFamily ? AppColors.greenInk : AppColors.greyInk,
        ),
      ),
    );
  }
}

// ------------------------------------------------------------------- sync

class _SyncCard extends StatelessWidget {
  const _SyncCard({
    required this.state,
    required this.busy,
    required this.onSync,
  });

  final AppState state;
  final bool busy;
  final VoidCallback onSync;

  @override
  Widget build(BuildContext context) {
    final cloudReady =
        (state.cloud?.isEnabled ?? false) && state.isCloudSignedIn;
    final modeText = cloudReady
        ? '已登录：${state.email ?? '云端账号'}'
        : '本地模式（数据只存在本机）';
    final loading = busy || state.syncing;

    return GlassCard(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: cloudReady
                      ? AppColors.primary
                      : AppColors.ink3.withValues(alpha: 0.6),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      '同步状态',
                      style: TextStyle(fontSize: 11.5, color: AppColors.ink3),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      modeText,
                      style: const TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                        color: AppColors.ink,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          const Divider(),
          const SizedBox(height: 10),
          Row(
            children: [
              const Icon(Icons.schedule, size: 15, color: AppColors.ink2),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  '上次同步：${_formatSyncTime(state.lastSyncedAt)}',
                  style: const TextStyle(fontSize: 12, color: AppColors.ink2),
                ),
              ),
              const SizedBox(width: 8),
              GlassPill(
                active: true,
                height: 34,
                padding: const EdgeInsets.symmetric(horizontal: 13),
                onTap: loading ? null : onSync,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (loading) ...[
                      const SizedBox(
                        width: 12,
                        height: 12,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      ),
                      const SizedBox(width: 6),
                    ],
                    Text(loading ? '同步中…' : '立即同步'),
                  ],
                ),
              ),
            ],
          ),
          if (state.syncError != null) ...[
            const SizedBox(height: 10),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: const Color(0x14E5483C),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(
                    Icons.error_outline,
                    size: 15,
                    color: AppColors.expense,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      '同步出错：${state.syncError}',
                      style: const TextStyle(
                        fontSize: 11.5,
                        color: AppColors.expense,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// `HH:mm` for today, `M月d日 HH:mm` otherwise; `尚未同步` when never synced.
String _formatSyncTime(DateTime? time) {
  if (time == null) return '尚未同步';
  final now = DateTime.now();
  final hh = time.hour.toString().padLeft(2, '0');
  final mm = time.minute.toString().padLeft(2, '0');
  final sameDay =
      time.year == now.year && time.month == now.month && time.day == now.day;
  if (sameDay) return '$hh:$mm';
  return '${time.month}月${time.day}日 $hh:$mm';
}

// ------------------------------------------------------------------ about

class _AboutCard extends StatelessWidget {
  const _AboutCard({required this.appName});

  final String appName;

  @override
  Widget build(BuildContext context) {
    return GlassCard(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.info_outline, size: 16, color: AppColors.ink2),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  '$appName · 版本',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: AppColors.ink,
                  ),
                ),
              ),
              const Spacer(),
              const Text(
                '0.2.0',
                style: TextStyle(fontSize: 12.5, color: AppColors.ink2),
              ),
            ],
          ),
          const SizedBox(height: 12),
          const Text(
            '所有金额以「分」存储，不会出现浮点误差。个人账本只存在本机；家庭账本需要登录后同步。',
            style: TextStyle(fontSize: 12, height: 1.55, color: AppColors.ink2),
          ),
          const SizedBox(height: 10),
          const Divider(),
          const SizedBox(height: 10),
          const Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                Icons.file_download_outlined,
                size: 15,
                color: AppColors.ink3,
              ),
              SizedBox(width: 6),
              Expanded(
                child: Text(
                  '数据导出 / 导入：在「数据与同步 → 导入导出」中完成，支持 CSV。',
                  style: TextStyle(fontSize: 12, color: AppColors.ink3),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

// ------------------------------------------------------------- app name

class _AppNameResult {
  const _AppNameResult(this.name, {this.pinShortcut = false});

  final String name;
  final bool pinShortcut;
}

/// 「应用名称」card: shows the current name and opens the edit dialog.
class _AppNameCard extends StatelessWidget {
  const _AppNameCard({required this.state});

  final AppState state;

  @override
  Widget build(BuildContext context) {
    final page = context.findAncestorStateOfType<_MinePageState>();
    return GlassCard(
      key: const ValueKey('app-name-card'),
      radius: 22,
      padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
      onTap: page == null ? null : () => page._editAppName(state),
      child: Row(
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: AppColors.primary.withValues(alpha: 0.12),
            ),
            child: const Icon(
              Icons.drive_file_rename_outline_rounded,
              size: 21,
              color: AppColors.primaryDeep,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  '应用名称',
                  style: TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w600,
                    color: AppColors.ink,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  '当前：${state.appName} · 点按切换',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 11.5, color: AppColors.ink3),
                ),
              ],
            ),
          ),
          const Icon(Icons.chevron_right, size: 20, color: AppColors.ink3),
        ],
      ),
    );
  }
}

/// 预置应用名称选择弹窗：按钮点选，直接切换。
class _AppNameDialog extends StatelessWidget {
  const _AppNameDialog({required this.initialName});

  final String initialName;

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: const Color(0xFFFBF6F0),
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
      title: const Text(
        '应用名称',
        style: TextStyle(
          fontSize: 18,
          fontWeight: FontWeight.w700,
          color: AppColors.ink,
        ),
      ),
      contentPadding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
      content: SizedBox(
        width: double.maxFinite,
        child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            '选择一个预设名称，应用内标题、关于页、导出文件名、电脑窗口标题和安卓桌面图标名都会跟着变。',
            style: TextStyle(fontSize: 12.5, color: AppColors.ink2, height: 1.5),
          ),
          const SizedBox(height: 10),
          for (final opt in AppState.appNameOptions) ...[
            _buildOptionButton(context, opt),
            const SizedBox(height: 8),
          ],
          if (AppWindow.supportsShortcutPin)
            const Padding(
              padding: EdgeInsets.only(top: 2, bottom: 6),
              child: Text(
                '安卓下切换后，桌面图标名会在几秒内刷新；个别桌面可能需要重启桌面才生效。',
                style: TextStyle(fontSize: 11, color: AppColors.ink3, height: 1.4),
              ),
            ),
        ],
      ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
      ],
    );
  }

  Widget _buildOptionButton(BuildContext context, String name) {
    final selected = name == initialName;
    return SizedBox(
      width: double.infinity,
      child: FilledButton.tonal(
        key: ValueKey('app-name-option-$name'),
        style: FilledButton.styleFrom(
          backgroundColor: selected ? const Color(0xFF0E8F8D) : const Color(0x160E8F8D),
          foregroundColor: selected ? Colors.white : AppColors.ink,
          padding: const EdgeInsets.symmetric(vertical: 12),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        ),
        onPressed: () => Navigator.of(context).pop(
          _AppNameResult(
            name,
            pinShortcut: AppWindow.supportsShortcutPin && !selected,
          ),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(
              name,
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w600,
                color: selected ? Colors.white : AppColors.ink,
              ),
            ),
            if (selected) ...[
              const SizedBox(width: 8),
              const Icon(Icons.check_circle_rounded, size: 18, color: Colors.white),
            ],
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------- helpers

String _initialOf(String name) {
  final trimmed = name.trim();
  if (trimmed.isEmpty) return '';
  return String.fromCharCode(trimmed.runes.first).toUpperCase();
}

/// 编辑昵称：本地模式与云端登录后都可修改。云端登录时同时更新
/// Supabase 用户元数据和家庭成员列表里的显示名。
class _NicknameDialog extends StatefulWidget {
  const _NicknameDialog({required this.initialName});

  final String initialName;

  @override
  State<_NicknameDialog> createState() => _NicknameDialogState();
}

class _NicknameDialogState extends State<_NicknameDialog> {
  late final TextEditingController _controller;
  String? _error;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initialName);
    _controller.selection = TextSelection(
      baseOffset: 0,
      extentOffset: _controller.text.length,
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final name = _controller.text.trim();
    if (name.isEmpty) {
      setState(() => _error = '请输入昵称');
      return;
    }
    if (name.length > 20) {
      setState(() => _error = '昵称最多 20 个字');
      return;
    }
    Navigator.of(context).pop(name);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: const Color(0xFFFBF6F0),
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
      title: const Text(
        '编辑昵称',
        style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: AppColors.ink),
      ),
      content: TextField(
        controller: _controller,
        autofocus: true,
        maxLength: 20,
        textInputAction: TextInputAction.done,
        onSubmitted: (_) => _submit(),
        onChanged: (_) {
          if (_error != null) setState(() => _error = null);
        },
        decoration: InputDecoration(
          hintText: '家人怎么称呼你',
          errorText: _error,
          prefixIcon: const Icon(Icons.badge_outlined, size: 18),
          counterText: '',
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        FilledButton(onPressed: _submit, child: const Text('保存')),
      ],
    );
  }
}
