import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:ledger_core/ledger_core.dart';

import '../../state/app_state.dart';
import '../../theme/app_theme.dart';
import '../widgets/ledger_actions.dart';
import '../widgets/user_avatar.dart';
import 'auth_page.dart';

/// 家庭共享 · 底部导航第 4 屏。
///
/// 只返回 ListView 内容：外层 Scaffold、AppBackground 与底部导航由主框架提供。
/// 本页不直接持有 AppState，所有读写都通过 [AppScope] 完成。
class FamilyPage extends StatefulWidget {
  const FamilyPage({super.key});

  @override
  State<FamilyPage> createState() => _FamilyPageState();
}

class _FamilyPageState extends State<FamilyPage> {
  /// 邀请码生成期间防重复点击。
  bool _busy = false;

  // ------------------------------------------------------------------ build
  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final familyLedgers = state.ledgers.where((l) => l.isFamily).toList();
    final onFamilyLedger = state.activeLedger?.isFamily ?? false;

    return ListView(
      padding: const EdgeInsets.fromLTRB(18, 6, 18, 120),
      children: [
        _buildHeader(),
        if (onFamilyLedger)
          ..._buildFamilyContent(state)
        else
          ..._buildNoFamilyContent(state, familyLedgers),
      ],
    );
  }

  Widget _buildHeader() {
    return Padding(
      padding: const EdgeInsets.only(top: 6, bottom: 10),
      child: Row(
        children: [
          const Expanded(
            child: Text(
              '家庭共享',
              style: TextStyle(
                fontSize: 19,
                fontWeight: FontWeight.w700,
                color: AppColors.ink,
              ),
            ),
          ),
          RoundIconButton(
            icon: Icons.tune_rounded,
            tooltip: '家庭共享设置',
            onTap: _openMenu,
          ),
        ],
      ),
    );
  }

  // ----------------------------------------------------------- 无家庭账本视图
  List<Widget> _buildNoFamilyContent(
    AppState state,
    List<Ledger> familyLedgers,
  ) {
    final cloudEnabled = state.cloud != null && state.cloud!.isEnabled;
    return [
      if (familyLedgers.isNotEmpty) ...[
        _buildFamilyPicker(familyLedgers),
        const SizedBox(height: 12),
      ],
      GlassCard(
        padding: const EdgeInsets.fromLTRB(18, 18, 18, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                color: AppColors.primary.withValues(alpha: 0.12),
                shape: BoxShape.circle,
              ),
              child: const Icon(
                Icons.diversity_3_rounded,
                size: 23,
                color: AppColors.primaryDeep,
              ),
            ),
            const SizedBox(height: 12),
            const Text(
              '家庭账本 · 和家人一起看见每一笔',
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.w700,
                height: 1.35,
                color: AppColors.ink,
              ),
            ),
            const SizedBox(height: 6),
            const Text(
              '把日常开销放进一本共享的账里，谁付了多少都清清楚楚。',
              style: TextStyle(
                fontSize: 12.5,
                color: AppColors.ink2,
                height: 1.6,
              ),
            ),
            const SizedBox(height: 12),
            const _FeatureRow(
              icon: Icons.confirmation_number_outlined,
              text: '凭 6 位邀请码加入家庭账本',
            ),
            const _FeatureRow(
              icon: Icons.people_alt_outlined,
              text: '每人记的账，全家都能看见',
            ),
            const _FeatureRow(icon: Icons.payments_outlined, text: '谁付的钱，一目了然'),
            const SizedBox(height: 16),
            _GradientButton(
              label: '创建家庭账本',
              icon: Icons.add_rounded,
              expand: true,
              onTap: _createFamily,
            ),
            const SizedBox(height: 8),
            SizedBox(
              width: double.infinity,
              child: GlassPill(
                height: 42,
                onTap: _joinFamily,
                child: const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.key_rounded, size: 16),
                    SizedBox(width: 6),
                    Text('输入邀请码加入'),
                  ],
                ),
              ),
            ),
            if (!state.isCloudSignedIn) ...[
              const SizedBox(height: 14),
              _SignedOutNotice(onLogin: _openAuth, cloudEnabled: cloudEnabled),
            ],
          ],
        ),
      ),
      _buildPrivacyNote(),
    ];
  }

  Widget _buildFamilyPicker(List<Ledger> ledgers) {
    return GlassCard(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                Icons.swap_horiz_rounded,
                size: 18,
                color: AppColors.primaryDeep,
              ),
              const SizedBox(width: 6),
              const Expanded(
                child: Text(
                  '选择已有家庭账本',
                  style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600),
                ),
              ),
              Text(
                '${ledgers.length} 个',
                style: const TextStyle(fontSize: 11.5, color: AppColors.ink3),
              ),
            ],
          ),
          const SizedBox(height: 4),
          for (final ledger in ledgers)
            InkWell(
              borderRadius: BorderRadius.circular(14),
              onTap: () => _pickLedger(ledger),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 2,
                  vertical: 10,
                ),
                child: Row(
                  children: [
                    Container(
                      width: 34,
                      height: 34,
                      decoration: BoxDecoration(
                        color: AppColors.primary.withValues(alpha: 0.1),
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(
                        Icons.home_work_outlined,
                        size: 17,
                        color: AppColors.primaryDeep,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            ledger.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '创建于 ${_formatDate(ledger.createdAt)}',
                            style: const TextStyle(
                              fontSize: 10.5,
                              color: AppColors.ink3,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const Icon(
                      Icons.chevron_right_rounded,
                      size: 20,
                      color: AppColors.ink3,
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }

  // ----------------------------------------------------------- 家庭账本视图
  List<Widget> _buildFamilyContent(AppState state) {
    final ledger = state.activeLedger!;
    // 用当月未经过滤的全部记录，避免首页搜索/分类筛选影响成员统计。
    final totals = expenseByPayer(state.allMonthEntries);
    return [
      _FamilyCoverCard(
        ledger: ledger,
        members: state.members,
        inviting: _busy,
        onInvite: _invite,
        avatarFor: state.avatarFor,
      ),
      if (state.syncError != null) ...[
        const SizedBox(height: 12),
        _SyncErrorCard(
          message: state.syncError!,
          syncing: state.syncing,
          onRetry: _syncNow,
        ),
      ],
      const SizedBox(height: 12),
      _MemberStatsCard(
        totals: totals,
        members: state.members,
        currentUserId: state.userId,
        month: state.month.month,
        syncing: state.syncing,
      ),
      const SizedBox(height: 12),
      _MembersCard(
        members: state.members,
        currentUserId: state.userId,
        canManage: state.permissions.canManageFamily(ledger),
        onAction: _onMemberAction,
        avatarFor: state.avatarFor,
      ),
      _buildPrivacyNote(),
    ];
  }

  Widget _buildPrivacyNote() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 12, 8, 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Padding(
            padding: EdgeInsets.only(top: 2),
            child: Icon(
              Icons.lock_outline_rounded,
              size: 14,
              color: AppColors.warmInk,
            ),
          ),
          const SizedBox(width: 8),
          const Expanded(
            child: Text(
              '个人账本始终只有自己可见；加入家庭后，你记在家庭账本里的记录所有成员都能看到。',
              style: TextStyle(
                fontSize: 11.5,
                height: 1.6,
                color: AppColors.warmInk,
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------- 顶部菜单
  void _openMenu() {
    final state = AppScope.read(context);
    final ledger = state.activeLedger;
    final canDeleteCurrent =
        ledger != null && ledger.isFamily && state.canDeleteLedger(ledger);
    final isFamilyOwner = ledger != null && state.permissions.canManageFamily(ledger);
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      barrierColor: const Color(0x66000000),
      builder: (sheetContext) {
        return SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
            child: GlassCard(
              radius: 26,
              color: const Color(0xF7FFFFFF),
              padding: const EdgeInsets.fromLTRB(10, 10, 10, 8),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 36,
                    height: 4,
                    decoration: BoxDecoration(
                      color: AppColors.ink3.withValues(alpha: 0.45),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                  const SizedBox(height: 6),
                  _MenuItem(
                    icon: Icons.account_circle_outlined,
                    title: '登录/切换账号',
                    subtitle: state.isCloudSignedIn
                        ? (state.email ?? state.displayName)
                        : '登录后即可同步家庭账本',
                    onTap: () {
                      Navigator.of(sheetContext).pop();
                      _openAuth();
                    },
                  ),
                  _MenuItem(
                    icon: Icons.sync_rounded,
                    title: '同步刷新',
                    subtitle: state.syncing
                        ? '正在同步…'
                        : (state.lastSyncedAt == null
                              ? '拉取家庭账本的最新数据'
                              : '上次同步 ${_formatTime(state.lastSyncedAt!)}'),
                    onTap: () {
                      Navigator.of(sheetContext).pop();
                      _syncNow();
                    },
                  ),
                  _MenuItem(
                    icon: Icons.group_add_outlined,
                    title: '加入家庭账本',
                    subtitle: '输入 6 位邀请码',
                    onTap: () {
                      Navigator.of(sheetContext).pop();
                      _joinFamily();
                    },
                  ),
                  if (canDeleteCurrent) ...[
                    const Divider(height: 8),
                    _MenuItem(
                      icon: isFamilyOwner
                          ? Icons.delete_outline_rounded
                          : Icons.logout_rounded,
                      title: isFamilyOwner ? '删除家庭账本' : '退出家庭账本',
                      subtitle: isFamilyOwner
                          ? '解散家庭并删除全部家庭账单（不可恢复）'
                          : '退出后无法再查看这个家庭账本',
                      destructive: true,
                      onTap: () async {
                        Navigator.of(sheetContext).pop();
                        final l = ledger;
                        final deleted = await confirmAndDeleteLedger(
                          context,
                          state,
                          l,
                        );
                        if (deleted && mounted) {
                          await state.setActiveLedger(
                            state.activeLedger?.id ?? '',
                          );
                        }
                      },
                    ),
                  ],
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Future<void> _openAuth() async {
    await Navigator.of(
      context,
    ).push(MaterialPageRoute<void>(builder: (_) => const AuthPage()));
  }

  // --------------------------------------------------------------- 同步刷新
  Future<void> _syncNow() async {
    final state = AppScope.read(context);
    if (state.cloud == null || !state.cloud!.isEnabled) {
      _snack('当前为本地模式，未配置云端，无法同步。');
      return;
    }
    if (!state.isCloudSignedIn) {
      _snack('请先登录云端账号');
      return;
    }
    if (state.syncing) {
      _snack('正在同步中…');
      return;
    }
    await state.syncNow();
    if (!mounted) return;
    final error = AppScope.read(context).syncError;
    _snack(error == null ? '已同步最新数据' : '同步失败：$error');
  }

  // --------------------------------------------------------------- 选择账本
  Future<void> _pickLedger(Ledger ledger) async {
    try {
      await AppScope.read(context).setActiveLedger(ledger.id);
      if (!mounted) return;
      _snack('已切换到「${ledger.name}」');
    } catch (e) {
      if (!mounted) return;
      _snack('切换失败：$e');
    }
  }

  // --------------------------------------------------------------- 创建家庭
  Future<void> _createFamily() async {
    final name = await showDialog<String>(
      context: context,
      builder: (_) => const _CreateFamilyDialog(),
    );
    final trimmed = name?.trim() ?? '';
    if (trimmed.isEmpty || !mounted) return;

    try {
      await AppScope.read(context).createFamily(trimmed);
      if (!mounted) return;
      _snack('家庭账本已创建');
    } catch (e) {
      if (!mounted) return;
      _snack('创建失败：$e');
    }
  }

  // --------------------------------------------------------------- 加入家庭
  Future<void> _joinFamily() async {
    final state = AppScope.read(context);
    if (state.cloud == null || !state.cloud!.isEnabled) {
      _snack('当前为本地模式，未配置云端，无法加入家庭账本。');
      return;
    }
    if (!state.isCloudSignedIn) {
      await _promptLogin();
      return;
    }

    final raw = await showDialog<String>(
      context: context,
      builder: (_) => const _JoinFamilyDialog(),
    );
    if (raw == null || !mounted) return;
    final code = normalizeInviteCode(raw);
    if (code.length != 6) return;

    try {
      await AppScope.read(context).joinFamilyWithCode(code);
      if (!mounted) return;
      _snack('已加入家庭账本');
    } catch (e) {
      if (!mounted) return;
      _snack('加入失败：$e');
    }
  }

  /// 未登录时的统一引导：提示并可直接打开登录页。
  Future<void> _promptLogin() async {
    final goLogin = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: const Color(0xFFFBF6F0),
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        title: const Text('需要先登录云端账号'),
        content: const Text('登录云端账号后，才能加入或邀请家人一起记账。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('去登录'),
          ),
        ],
      ),
    );
    if (goLogin == true && mounted) {
      await _openAuth();
    }
  }

  // --------------------------------------------------------------- 生成邀请
  Future<void> _invite() async {
    if (_busy) return;
    final state = AppScope.read(context);

    if (state.cloud == null || !state.cloud!.isEnabled) {
      _snack('当前为本地模式，未配置云端，无法邀请家人。');
      return;
    }
    if (!state.isCloudSignedIn) {
      await _promptLogin();
      return;
    }

    setState(() => _busy = true);
    try {
      final code = await state.createInvite();
      if (!mounted) return;
      setState(() => _busy = false);
      await showDialog<void>(
        context: context,
        builder: (_) => _InviteDialog(code: code),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      _snack('邀请失败：$e');
    }
  }

  // --------------------------------------------------------------- 成员操作
  Future<void> _onMemberAction(FamilyMember member, String action) async {
    if (!mounted) return;
    final state = AppScope.read(context);
    final ledger = state.activeLedger;
    if (ledger == null) return;

    if (action == 'remove') {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          backgroundColor: const Color(0xFFFBF6F0),
          surfaceTintColor: Colors.transparent,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(24),
          ),
          title: const Text('移除成员'),
          content: Text(
            '确定把「${member.displayName}」移出家庭账本吗？\n移除后，对方将无法再查看这个家庭的账目。',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('取消'),
            ),
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              style: TextButton.styleFrom(foregroundColor: AppColors.expense),
              child: const Text('移除'),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;
      try {
        await state.removeMember(member);
        if (!mounted) return;
        _snack('已移除 ${member.displayName}');
      } catch (e) {
        if (!mounted) return;
        _snack('$e');
      }
      return;
    }

    if (action == 'leave') {
      if (state.permissions.canManageFamily(ledger)) {
        _snack('账主可以在右上角菜单中删除（解散）家庭账本');
        return;
      }
      if (!state.canDeleteLedger(ledger)) {
        final isOwner =
            ledger.familyId != null &&
            state.permissions.isOwner(ledger.familyId!);
        _snack(isOwner ? '账主需先处理成员或解散家庭' : '你不是这个家庭的成员，无法退出');
        return;
      }
      await confirmAndDeleteLedger(context, state, ledger);
    }
  }

  // ------------------------------------------------------------------ snack
  void _snack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }
}

// ============================================================== 私有 widgets

class _FamilyCoverCard extends StatelessWidget {
  const _FamilyCoverCard({
    required this.ledger,
    required this.members,
    required this.onInvite,
    required this.inviting,
    this.avatarFor,
  });

  final Ledger ledger;
  final List<FamilyMember> members;
  final VoidCallback onInvite;
  final bool inviting;
  final String? Function(String userId)? avatarFor;

  @override
  Widget build(BuildContext context) {
    return GlassCard(
      radius: 26,
      padding: EdgeInsets.zero,
      color: const Color(0xC9FFFFFF),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(25),
        child: Stack(
          children: [
            Positioned(
              right: -40,
              top: -52,
              child: Container(
                width: 170,
                height: 170,
                decoration: const BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: RadialGradient(
                    colors: [Color(0x66FFD6AA), Color(0x00FFD6AA)],
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 18, 18, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Row(
                    children: [
                      _Dot(color: AppColors.primary, size: 6),
                      SizedBox(width: 6),
                      Text(
                        '家庭账本 · 仅成员可见',
                        style: TextStyle(
                          fontSize: 11.5,
                          color: Color(0xFF9A7D62),
                          letterSpacing: 0.5,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    ledger.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 25,
                      fontWeight: FontWeight.w700,
                      height: 1.25,
                      color: AppColors.ink,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    '创建于 ${_formatDate(ledger.createdAt)} · ${members.length} 位成员',
                    style: const TextStyle(
                      fontSize: 11.5,
                      color: Color(0xFF8F7C6B),
                    ),
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      Expanded(child: _AvatarStack(members: members, avatarFor: avatarFor)),
                      const SizedBox(width: 8),
                      _GradientButton(
                        label: inviting ? '邀请中…' : '邀请家人',
                        icon: inviting ? null : Icons.add_rounded,
                        loading: inviting,
                        height: 38,
                        onTap: inviting ? null : onInvite,
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _AvatarStack extends StatelessWidget {
  const _AvatarStack({required this.members, this.avatarFor});

  final List<FamilyMember> members;
  final String? Function(String userId)? avatarFor;

  @override
  Widget build(BuildContext context) {
    final shown = members.take(3).toList();
    final overflow = members.length - shown.length;
    return SizedBox(
      height: 34,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          if (shown.isEmpty)
            const _PersonAvatar(
              name: '',
              seed: 'empty',
              size: 34,
              borderWidth: 2,
            ),
          for (var i = 0; i < shown.length; i++)
            Positioned(
              left: i * 24.0,
              child: _PersonAvatar(
                name: shown[i].displayName,
                seed: shown[i].userId,
                size: 34,
                borderWidth: 2,
                avatarBase64: avatarFor?.call(shown[i].userId),
              ),
            ),
          if (overflow > 0)
            Positioned(
              left: shown.length * 24.0,
              child: Container(
                width: 34,
                height: 34,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: const Color(0xE6FFFFFF),
                  border: Border.all(color: Colors.white, width: 2),
                ),
                child: Text(
                  '+$overflow',
                  style: const TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w600,
                    color: AppColors.warmInk,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _PersonAvatar extends StatelessWidget {
  const _PersonAvatar({
    required this.name,
    required this.seed,
    this.size = 34,
    this.borderWidth = 0,
    this.avatarBase64,
  });

  final String name;
  final String seed;
  final double size;
  final double borderWidth;
  final String? avatarBase64;

  static const _palettes = <List<Color>>[
    [Color(0xFF58C8B8), Color(0xFF1CA3A0)],
    [Color(0xFFF4B38B), Color(0xFFE38C62)],
    [Color(0xFF9BA7E0), Color(0xFF6D7FC4)],
    [Color(0xFFE9A1B4), Color(0xFFD67891)],
    [Color(0xFFB4C97A), Color(0xFF89A652)],
  ];

  @override
  Widget build(BuildContext context) {
    final initial = _initialOf(name);
    var hash = 0;
    for (final unit in seed.codeUnits) {
      hash = (hash * 31 + unit) & 0x7fffffff;
    }
    final colors = _palettes[hash % _palettes.length];
    final fallback = Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: colors,
        ),
        border: borderWidth > 0
            ? Border.all(color: const Color(0xEAFFFFFF), width: borderWidth)
            : null,
      ),
      child: initial.isEmpty
          ? Icon(Icons.person_rounded, size: size * 0.5, color: Colors.white)
          : Text(
              initial,
              style: TextStyle(
                fontSize: size * 0.4,
                fontWeight: FontWeight.w600,
                color: Colors.white,
                height: 1,
              ),
            ),
    );
    final provider = avatarImageProvider(avatarBase64);
    if (provider == null) return fallback;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: borderWidth > 0
            ? Border.all(color: const Color(0xEAFFFFFF), width: borderWidth)
            : null,
      ),
      child: ClipOval(
        child: Image(
          image: provider,
          width: size,
          height: size,
          fit: BoxFit.cover,
          gaplessPlayback: true,
          errorBuilder: (_, __, ___) => fallback,
        ),
      ),
    );
  }
}

class _FeatureRow extends StatelessWidget {
  const _FeatureRow({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        children: [
          Container(
            width: 26,
            height: 26,
            decoration: BoxDecoration(
              color: AppColors.primary.withValues(alpha: 0.1),
              shape: BoxShape.circle,
            ),
            child: Icon(icon, size: 15, color: AppColors.primaryDeep),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              text,
              style: const TextStyle(fontSize: 12.5, color: AppColors.ink2),
            ),
          ),
        ],
      ),
    );
  }
}

class _SignedOutNotice extends StatelessWidget {
  const _SignedOutNotice({required this.onLogin, required this.cloudEnabled});

  final VoidCallback onLogin;
  final bool cloudEnabled;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
      decoration: BoxDecoration(
        color: const Color(0x66FFF6E9),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0x66E8C49A)),
      ),
      child: Row(
        children: [
          const Icon(
            Icons.cloud_off_rounded,
            size: 18,
            color: AppColors.warmInk,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  '需要先登录云端账号',
                  style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
                ),
                if (!cloudEnabled)
                  const Text(
                    '当前为本地模式，未配置云端。',
                    style: TextStyle(fontSize: 10.5, color: AppColors.ink3),
                  ),
              ],
            ),
          ),
          TextButton(onPressed: onLogin, child: const Text('去登录')),
        ],
      ),
    );
  }
}

class _GradientButton extends StatelessWidget {
  const _GradientButton({
    required this.label,
    required this.onTap,
    this.icon,
    this.expand = false,
    this.height = 42,
    this.loading = false,
  });

  final String label;
  final VoidCallback? onTap;
  final IconData? icon;
  final bool expand;
  final double height;
  final bool loading;

  @override
  Widget build(BuildContext context) {
    final tappable = onTap != null && !loading;
    return SizedBox(
      width: expand ? double.infinity : null,
      height: height,
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(height / 2),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          borderRadius: BorderRadius.circular(height / 2),
          onTap: tappable ? onTap : null,
          child: Ink(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(height / 2),
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: tappable
                    ? const [Color(0xFF43C0B5), Color(0xFF0E9A97)]
                    : const [Color(0xFFBFE2DE), Color(0xFFA7D4D0)],
              ),
              boxShadow: const [
                BoxShadow(
                  color: Color(0x3321A7A0),
                  blurRadius: 14,
                  offset: Offset(0, 6),
                ),
              ],
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  if (loading)
                    const SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  else if (icon != null)
                    Icon(icon, size: 16, color: Colors.white),
                  if (loading || icon != null) const SizedBox(width: 6),
                  Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _MenuItem extends StatelessWidget {
  const _MenuItem({
    required this.icon,
    required this.title,
    this.subtitle,
    required this.onTap,
    this.destructive = false,
  });

  final IconData icon;
  final String title;
  final String? subtitle;
  final VoidCallback onTap;
  final bool destructive;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
        child: Row(
          children: [
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: (destructive ? AppColors.expense : AppColors.primary)
                    .withValues(alpha: 0.1),
                shape: BoxShape.circle,
              ),
              child: Icon(
                icon,
                size: 19,
                color: destructive ? AppColors.expense : AppColors.primaryDeep,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                      color: destructive ? AppColors.expense : AppColors.ink,
                    ),
                  ),
                  if (subtitle != null) ...[
                    const SizedBox(height: 2),
                    Text(
                      subtitle!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 10.8,
                        color: AppColors.ink3,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const Icon(
              Icons.chevron_right_rounded,
              size: 20,
              color: AppColors.ink3,
            ),
          ],
        ),
      ),
    );
  }
}

class _MemberStatsCard extends StatelessWidget {
  const _MemberStatsCard({
    required this.totals,
    required this.members,
    required this.currentUserId,
    required this.month,
    required this.syncing,
  });

  final List<MemberTotal> totals;
  final List<FamilyMember> members;
  final String currentUserId;
  final int month;
  final bool syncing;

  @override
  Widget build(BuildContext context) {
    final total = totals.fold<int>(0, (sum, t) => sum + t.amountCents);
    return GlassCard(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Text(
                '本月成员支出',
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: AppColors.ink,
                ),
              ),
              const Spacer(),
              _Dot(
                color: syncing
                    ? const Color(0xFFE0A458)
                    : const Color(0xFF3FB890),
                size: 6,
              ),
              const SizedBox(width: 5),
              Text(
                syncing ? '同步中…' : '实时同步中',
                style: TextStyle(
                  fontSize: 10.5,
                  color: syncing
                      ? const Color(0xFFB17A36)
                      : const Color(0xFF4F9C86),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          if (totals.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 18),
              child: Text(
                '本月还没有支出记录，记一笔就能看到每个人的支出。',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 12,
                  color: AppColors.ink3,
                  height: 1.5,
                ),
              ),
            )
          else
            for (var i = 0; i < totals.length; i++)
              _statRow(i, totals[i], total),
          const Divider(height: 18),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: Text(
                  '家庭总支出 · $month 月',
                  style: const TextStyle(
                    fontSize: 11.5,
                    color: AppColors.warmInk,
                  ),
                ),
              ),
              Text(
                '¥${formatCents(total)}',
                style: const TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                  color: AppColors.ink,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _statRow(int index, MemberTotal t, int total) {
    final ratio = total <= 0
        ? 0.0
        : (t.amountCents / total).clamp(0.0, 1.0).toDouble();
    final start = index.isEven
        ? const Color(0xFF36B5AC)
        : const Color(0xFFF0A26F);
    final end = index.isEven
        ? const Color(0xFF72CBB2)
        : const Color(0xFFF3C9A0);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(
        children: [
          SizedBox(
            width: 78,
            child: Text(
              _labelFor(t),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: Color(0xFF3A3028),
              ),
            ),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Container(
              height: 6,
              alignment: Alignment.centerLeft,
              decoration: BoxDecoration(
                color: const Color(0x175A4632),
                borderRadius: BorderRadius.circular(4),
              ),
              child: FractionallySizedBox(
                widthFactor: ratio,
                heightFactor: 1,
                child: Container(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(4),
                    gradient: LinearGradient(colors: [start, end]),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
          SizedBox(
            width: 86,
            child: Text(
              '¥${formatCents(t.amountCents)}',
              textAlign: TextAlign.right,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: Color(0xFF332A23),
                fontFeatures: [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ],
      ),
    );
  }

  String _labelFor(MemberTotal t) {
    FamilyMember? member;
    for (final m in members) {
      if (m.userId == t.payerId) {
        member = m;
        break;
      }
    }
    final isMe = t.payerId == currentUserId;
    final owner = member?.isOwner ?? false;
    if (isMe) return owner ? '我 · 账主' : '我';
    final base = (member != null && member.displayName.trim().isNotEmpty)
        ? member.displayName
        : (t.payerName.trim().isNotEmpty ? t.payerName : '成员');
    return owner ? '$base · 账主' : base;
  }
}

class _MembersCard extends StatelessWidget {
  const _MembersCard({
    required this.members,
    required this.currentUserId,
    required this.canManage,
    required this.onAction,
    this.avatarFor,
  });

  final List<FamilyMember> members;
  final String currentUserId;
  final bool canManage;
  final void Function(FamilyMember member, String action) onAction;
  final String? Function(String userId)? avatarFor;

  @override
  Widget build(BuildContext context) {
    return GlassCard(
      padding: const EdgeInsets.fromLTRB(16, 14, 10, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.only(right: 6, bottom: 8),
            child: Row(
              children: [
                const Text(
                  '成员',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: AppColors.ink,
                  ),
                ),
                const Spacer(),
                Text(
                  '${members.length} 人',
                  style: const TextStyle(fontSize: 11, color: AppColors.ink3),
                ),
              ],
            ),
          ),
          if (members.isEmpty)
            const Padding(
              padding: EdgeInsets.fromLTRB(2, 4, 6, 10),
              child: Text(
                '还没有成员信息。\n如果刚刚加入家庭，请用右上角菜单「同步刷新」拉取成员。',
                style: TextStyle(
                  fontSize: 12,
                  height: 1.6,
                  color: AppColors.ink3,
                ),
              ),
            )
          else
            for (var i = 0; i < members.length; i++) ...[
              if (i > 0) const Divider(height: 1),
              _memberRow(members[i]),
            ],
        ],
      ),
    );
  }

  Widget _memberRow(FamilyMember member) {
    final isMe = member.userId == currentUserId;
    final showRemove = canManage && !isMe;
    final showLeave = isMe;
    final hasActions = showRemove || showLeave;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 9),
      child: Row(
        children: [
          _PersonAvatar(
            name: member.displayName,
            seed: member.userId,
            size: 36,
            avatarBase64: avatarFor?.call(member.userId),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        member.displayName.trim().isEmpty
                            ? '成员'
                            : member.displayName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                          color: AppColors.ink,
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    _RoleChip(isOwner: member.isOwner),
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  member.isOwner ? '账主：可以管理全部记录' : '成员：能记新账，也可以改删自己记的账',
                  style: const TextStyle(
                    fontSize: 10.5,
                    color: AppColors.ink3,
                    height: 1.35,
                  ),
                ),
              ],
            ),
          ),
          if (hasActions)
            PopupMenuButton<String>(
              tooltip: '成员操作',
              padding: EdgeInsets.zero,
              icon: const Icon(
                Icons.more_horiz_rounded,
                size: 20,
                color: AppColors.ink3,
              ),
              color: const Color(0xFFFCF8F2),
              surfaceTintColor: Colors.transparent,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
              onSelected: (value) => onAction(member, value),
              itemBuilder: (_) => [
                if (showRemove)
                  const PopupMenuItem<String>(
                    value: 'remove',
                    height: 40,
                    child: Row(
                      children: [
                        Icon(
                          Icons.person_remove_outlined,
                          size: 17,
                          color: AppColors.expense,
                        ),
                        SizedBox(width: 8),
                        Text(
                          '移除成员',
                          style: TextStyle(
                            fontSize: 13,
                            color: AppColors.expense,
                          ),
                        ),
                      ],
                    ),
                  ),
                if (showLeave)
                  const PopupMenuItem<String>(
                    value: 'leave',
                    height: 40,
                    child: Row(
                      children: [
                        Icon(
                          Icons.logout_rounded,
                          size: 17,
                          color: AppColors.ink2,
                        ),
                        SizedBox(width: 8),
                        Text(
                          '退出家庭',
                          style: TextStyle(fontSize: 13, color: AppColors.ink),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
        ],
      ),
    );
  }
}

class _RoleChip extends StatelessWidget {
  const _RoleChip({required this.isOwner});

  final bool isOwner;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: isOwner ? const Color(0x1A16A6A3) : const Color(0x1A786450),
        borderRadius: BorderRadius.circular(5),
      ),
      child: Text(
        isOwner ? '账主' : '成员',
        style: TextStyle(
          fontSize: 9.5,
          fontWeight: FontWeight.w500,
          color: isOwner ? AppColors.primaryDeep : const Color(0xFF8A7766),
        ),
      ),
    );
  }
}

class _SyncErrorCard extends StatelessWidget {
  const _SyncErrorCard({
    required this.message,
    required this.syncing,
    required this.onRetry,
  });

  final String message;
  final bool syncing;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return GlassCard(
      color: const Color(0xE6FFF3F0),
      padding: const EdgeInsets.fromLTRB(14, 12, 8, 12),
      child: Row(
        children: [
          const Icon(
            Icons.cloud_off_rounded,
            size: 20,
            color: AppColors.expense,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  '同步暂时失败',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: AppColors.ink,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  message,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 11,
                    color: AppColors.ink2,
                    height: 1.4,
                  ),
                ),
              ],
            ),
          ),
          TextButton(
            onPressed: syncing ? null : onRetry,
            child: Text(syncing ? '同步中…' : '重试'),
          ),
        ],
      ),
    );
  }
}

class _Dot extends StatelessWidget {
  const _Dot({required this.color, required this.size});

  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(color: color, shape: BoxShape.circle),
    );
  }
}

class _CreateFamilyDialog extends StatefulWidget {
  const _CreateFamilyDialog();

  @override
  State<_CreateFamilyDialog> createState() => _CreateFamilyDialogState();
}

class _CreateFamilyDialogState extends State<_CreateFamilyDialog> {
  final _formKey = GlobalKey<FormState>();
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    if (_formKey.currentState?.validate() ?? false) {
      Navigator.of(context).pop(_controller.text.trim());
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: const Color(0xFFFBF6F0),
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      title: const Text(
        '创建家庭账本',
        style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
      ),
      content: Form(
        key: _formKey,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              '给这本家庭账本起个名字，比如「我们的小家」。',
              style: TextStyle(fontSize: 12.5, color: AppColors.ink2),
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _controller,
              autofocus: true,
              maxLength: 20,
              textInputAction: TextInputAction.done,
              decoration: const InputDecoration(
                hintText: '例如：我们的小家',
                prefixIcon: Icon(Icons.home_outlined, size: 18),
              ),
              validator: (value) {
                if ((value ?? '').trim().isEmpty) return '请输入家庭账本名称';
                return null;
              },
              onFieldSubmitted: (_) => _submit(),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        FilledButton(onPressed: _submit, child: const Text('创建')),
      ],
    );
  }
}

class _JoinFamilyDialog extends StatefulWidget {
  const _JoinFamilyDialog();

  @override
  State<_JoinFamilyDialog> createState() => _JoinFamilyDialogState();
}

class _JoinFamilyDialogState extends State<_JoinFamilyDialog> {
  final _formKey = GlobalKey<FormState>();
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    if (_formKey.currentState?.validate() ?? false) {
      Navigator.of(context).pop(_controller.text);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: const Color(0xFFFBF6F0),
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      title: const Text(
        '加入家庭账本',
        style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
      ),
      content: Form(
        key: _formKey,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              '输入家人发给你的 6 位邀请码。',
              style: TextStyle(fontSize: 12.5, color: AppColors.ink2),
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _controller,
              autofocus: true,
              textCapitalization: TextCapitalization.characters,
              textInputAction: TextInputAction.done,
              inputFormatters: [
                FilteringTextInputFormatter.allow(RegExp(r'[A-Za-z0-9·\-\s]')),
                TextInputFormatter.withFunction(
                  (oldValue, newValue) =>
                      newValue.copyWith(text: newValue.text.toUpperCase()),
                ),
              ],
              decoration: const InputDecoration(
                hintText: '例如 K7M2QX',
                prefixIcon: Icon(Icons.key_rounded, size: 18),
              ),
              style: const TextStyle(
                fontSize: 17,
                letterSpacing: 2,
                fontWeight: FontWeight.w600,
              ),
              validator: (value) {
                final code = normalizeInviteCode(value ?? '');
                if (code.isEmpty) return '请输入邀请码';
                if (code.length != 6) return '邀请码应为 6 位';
                return null;
              },
              onFieldSubmitted: (_) => _submit(),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        FilledButton(onPressed: _submit, child: const Text('加入')),
      ],
    );
  }
}

class _InviteDialog extends StatelessWidget {
  const _InviteDialog({required this.code});

  /// state.createInvite() 返回的原始 6 位邀请码（不加间隔，不修改大小写）。
  final String code;

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 28),
      child: GlassCard(
        radius: 26,
        color: const Color(0xF7FFFFFF),
        padding: const EdgeInsets.fromLTRB(22, 22, 22, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                color: AppColors.primary.withValues(alpha: 0.12),
                shape: BoxShape.circle,
              ),
              child: const Icon(
                Icons.group_add_outlined,
                size: 22,
                color: AppColors.primaryDeep,
              ),
            ),
            const SizedBox(height: 10),
            const Text(
              '邀请家人',
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w700,
                color: AppColors.ink,
              ),
            ),
            const SizedBox(height: 6),
            const Text(
              '把下面的邀请码发给家人，对方在「家庭共享 → 输入邀请码」里输入。',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 12,
                color: AppColors.ink2,
                height: 1.5,
              ),
            ),
            const SizedBox(height: 14),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
              decoration: BoxDecoration(
                color: AppColors.primary.withValues(alpha: 0.07),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: AppColors.primary.withValues(alpha: 0.25),
                ),
              ),
              child: SelectableText(
                _formatInviteCode(code),
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 30,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 4,
                  color: AppColors.primaryDeep,
                ),
              ),
            ),
            const SizedBox(height: 10),
            const Text(
              '24 小时内有效，让家人在「家庭共享 → 输入邀请码」里输入',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 11.5,
                color: AppColors.ink2,
                height: 1.5,
              ),
            ),
            const SizedBox(height: 14),
            _GradientButton(
              label: '复制邀请码',
              icon: Icons.copy_rounded,
              expand: true,
              onTap: () async {
                await Clipboard.setData(ClipboardData(text: code));
                if (!context.mounted) return;
                ScaffoldMessenger.of(context)
                  ..hideCurrentSnackBar()
                  ..showSnackBar(const SnackBar(content: Text('已复制邀请码')));
              },
            ),
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('关闭'),
            ),
          ],
        ),
      ),
    );
  }
}

// ============================================================== 顶层小工具

/// 只用于展示：每两位插入间隔符，实际复制与提交仍用原始 6 位邀请码。
String _formatInviteCode(String raw) {
  final code = raw.trim().toUpperCase().replaceAll(RegExp(r'[^A-Z0-9]'), '');
  final parts = <String>[];
  for (var i = 0; i < code.length; i += 2) {
    final end = i + 2 <= code.length ? i + 2 : code.length;
    parts.add(code.substring(i, end));
  }
  return parts.join('·');
}

String _formatDate(int milliseconds) {
  final date = DateTime.fromMillisecondsSinceEpoch(milliseconds);
  String two(int value) => value.toString().padLeft(2, '0');
  return '${date.year}-${two(date.month)}-${two(date.day)}';
}

String _formatTime(DateTime time) {
  String two(int value) => value.toString().padLeft(2, '0');
  return '${two(time.month)}-${two(time.day)} ${two(time.hour)}:${two(time.minute)}';
}

String _initialOf(String name) {
  final trimmed = name.trim();
  if (trimmed.isEmpty) return '';
  return String.fromCharCode(trimmed.runes.first).toUpperCase();
}
