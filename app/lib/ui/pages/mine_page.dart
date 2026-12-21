import 'package:flutter/material.dart';
import 'package:ledger_core/ledger_core.dart';

import '../../state/app_state.dart';
import '../../theme/app_theme.dart';
import 'auth_page.dart';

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

  Future<void> _switchLedger(Ledger ledger) async {
    final state = AppScope.read(context);
    await state.setActiveLedger(ledger.id);
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text('已切换到 ${ledger.name}')));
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
        ),
        const SectionTitle(title: '账本'),
        _LedgerCard(state: state, onTapLedger: _switchLedger),
        const SectionTitle(title: '数据与同步'),
        _SyncCard(state: state, busy: _syncBusy, onSync: _sync),
        const SectionTitle(title: '关于'),
        const _AboutCard(),
      ],
    );
  }
}

// --------------------------------------------------------------- profile

class _ProfileCard extends StatelessWidget {
  const _ProfileCard({
    required this.state,
    required this.onLogin,
    required this.onSignOut,
  });

  final AppState state;
  final VoidCallback onLogin;
  final VoidCallback onSignOut;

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
              _ProfileAvatar(name: state.displayName),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      state.displayName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                        color: AppColors.ink,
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
  const _ProfileAvatar({required this.name});

  final String name;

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
      child: initial.isEmpty
          ? const Icon(Icons.person, size: 28, color: Colors.white)
          : Text(
              initial,
              style: const TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.w700,
                color: Colors.white,
              ),
            ),
    );
  }
}

// ---------------------------------------------------------------- ledgers

class _LedgerCard extends StatelessWidget {
  const _LedgerCard({required this.state, required this.onTapLedger});

  final AppState state;
  final ValueChanged<Ledger> onTapLedger;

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
  });

  final Ledger ledger;
  final bool active;

  /// Only known for the currently active family ledger; null otherwise.
  final int? memberCount;
  final VoidCallback onTap;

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
              else
                const Icon(
                  Icons.chevron_right,
                  size: 20,
                  color: AppColors.ink3,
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
  const _AboutCard();

  @override
  Widget build(BuildContext context) {
    return const GlassCard(
      padding: EdgeInsets.fromLTRB(16, 14, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.info_outline, size: 16, color: AppColors.ink2),
              SizedBox(width: 6),
              Text(
                '爱记账 · 版本',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: AppColors.ink,
                ),
              ),
              Spacer(),
              Text(
                '0.1.0',
                style: TextStyle(fontSize: 12.5, color: AppColors.ink2),
              ),
            ],
          ),
          SizedBox(height: 12),
          Text(
            '所有金额以「分」存储，不会出现浮点误差。个人账本只存在本机；家庭账本需要登录后同步。',
            style: TextStyle(fontSize: 12, height: 1.55, color: AppColors.ink2),
          ),
          SizedBox(height: 10),
          Divider(),
          SizedBox(height: 10),
          Row(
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
                  '数据导出：暂未实现，下一版本支持 CSV。',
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

// ---------------------------------------------------------------- helpers

String _initialOf(String name) {
  final trimmed = name.trim();
  if (trimmed.isEmpty) return '';
  return String.fromCharCode(trimmed.runes.first).toUpperCase();
}
