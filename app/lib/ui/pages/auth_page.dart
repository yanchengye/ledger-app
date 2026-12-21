import 'package:flutter/material.dart';

import '../../state/app_state.dart';
import '../../theme/app_theme.dart';

/// 登录 / 注册云端账号。
///
/// 可以独立 push：自带 Scaffold + AppBackground + 返回箭头。
/// 云端未配置时只显示本地模式说明，不展示表单。
class AuthPage extends StatefulWidget {
  const AuthPage({super.key});

  @override
  State<AuthPage> createState() => _AuthPageState();
}

class _AuthPageState extends State<AuthPage> {
  GlobalKey<FormState> _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();

  /// false = 登录，true = 注册
  bool _register = false;
  bool _obscure = true;
  bool _busy = false;

  @override
  void dispose() {
    _nameController.dispose();
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  // ------------------------------------------------------------------ build
  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final cloudEnabled = state.cloud != null && state.cloud!.isEnabled;

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: AppBackground(
        child: SafeArea(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(18, 8, 18, 40),
            children: [
              _buildTopBar(),
              const SizedBox(height: 6),
              if (!cloudEnabled)
                _buildLocalMode()
              else if (state.isCloudSignedIn)
                _buildSignedIn(state)
              else
                _buildAuthForm(),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildTopBar() {
    return Row(
      children: [
        RoundIconButton(
          icon: Icons.arrow_back_ios_new_rounded,
          iconSize: 16,
          tooltip: '返回',
          onTap: () {
            if (Navigator.of(context).canPop()) {
              Navigator.of(context).pop();
            }
          },
        ),
        const SizedBox(width: 12),
        const Text(
          '云端账号',
          style: TextStyle(
            fontSize: 17,
            fontWeight: FontWeight.w700,
            color: AppColors.ink,
          ),
        ),
      ],
    );
  }

  // ----------------------------------------------------------- 本地模式说明
  Widget _buildLocalMode() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 22),
        const Text(
          '登录云端账号',
          style: TextStyle(
            fontSize: 25,
            fontWeight: FontWeight.w700,
            color: AppColors.ink,
          ),
        ),
        const SizedBox(height: 6),
        const Text(
          '开启家庭共享同步',
          style: TextStyle(fontSize: 13, color: AppColors.ink2),
        ),
        const SizedBox(height: 20),
        GlassCard(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                      color: AppColors.warmInk.withValues(alpha: 0.12),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(
                      Icons.cloud_off_rounded,
                      size: 18,
                      color: AppColors.warmInk,
                    ),
                  ),
                  const SizedBox(width: 10),
                  const Expanded(
                    child: Text(
                      '当前为本地模式',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: AppColors.ink,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              const Text(
                '当前为本地模式：未配置 Supabase，家庭共享不可用。请查看 README 配置 SUPABASE_URL 与 SUPABASE_ANON_KEY 后重新打包。',
                style: TextStyle(
                  fontSize: 12.5,
                  height: 1.65,
                  color: AppColors.ink2,
                ),
              ),
              const SizedBox(height: 12),
              const Divider(),
              const SizedBox(height: 10),
              const Text(
                '本地账本照常可用，数据只保存在这台设备上。',
                style: TextStyle(fontSize: 11.5, color: AppColors.ink3),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        _InfoNote(
          icon: Icons.lock_outline_rounded,
          text: '个人账本始终只有自己可见；配置云端并登录后，家庭账本才会在成员之间同步。',
        ),
      ],
    );
  }

  // --------------------------------------------------------------- 已登录
  Widget _buildSignedIn(AppState state) {
    final email = state.email ?? '（未获取到邮箱）';
    final name = state.displayName.trim().isEmpty ? '我' : state.displayName;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 16),
        GlassCard(
          radius: 26,
          padding: const EdgeInsets.fromLTRB(18, 18, 18, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 44,
                    height: 44,
                    alignment: Alignment.center,
                    decoration: const BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: LinearGradient(
                        colors: [Color(0xFF43C0B5), Color(0xFF0E9A97)],
                      ),
                    ),
                    child: Text(
                      _firstChar(name),
                      style: const TextStyle(
                        fontSize: 19,
                        fontWeight: FontWeight.w700,
                        color: Colors.white,
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w700,
                            color: AppColors.ink,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          email,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 12,
                            color: AppColors.ink2,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.primary.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: const Text(
                      '已登录',
                      style: TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w600,
                        color: AppColors.primaryDeep,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              const Divider(),
              const SizedBox(height: 12),
              const Row(
                children: [
                  Icon(
                    Icons.cloud_done_rounded,
                    size: 18,
                    color: AppColors.primaryDeep,
                  ),
                  SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      '云同步已开启 · 家庭账本会自动同步',
                      style: TextStyle(
                        fontSize: 12.5,
                        height: 1.4,
                        fontWeight: FontWeight.w500,
                        color: AppColors.ink,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              const Text(
                '你在家庭账本里记的记录会同步给其他成员；个人账本仍然只在这台设备上。',
                style: TextStyle(
                  fontSize: 11.5,
                  height: 1.6,
                  color: AppColors.ink2,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        SizedBox(
          height: 46,
          child: OutlinedButton.icon(
            onPressed: _busy ? null : _signOut,
            icon: _busy
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.logout_rounded, size: 18),
            label: Text(_busy ? '正在退出…' : '退出登录'),
            style: OutlinedButton.styleFrom(
              foregroundColor: AppColors.expense,
              backgroundColor: const Color(0x80FFFFFF),
              side: const BorderSide(color: AppColors.glassLine),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(24),
              ),
              textStyle: const TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ),
        const SizedBox(height: 10),
        const Text(
          '退出后已下载到本机的家庭账本仍会保留，但不会再收到新同步。',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 11, color: AppColors.ink3, height: 1.5),
        ),
      ],
    );
  }

  // ------------------------------------------------------------- 登录/注册
  Widget _buildAuthForm() {
    final isRegister = _register;
    final submitLabel = isRegister ? '注册并登录' : '登录';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 22),
        const Text(
          '登录云端账号',
          style: TextStyle(
            fontSize: 25,
            fontWeight: FontWeight.w700,
            color: AppColors.ink,
          ),
        ),
        const SizedBox(height: 6),
        const Text(
          '开启家庭共享同步',
          style: TextStyle(fontSize: 13, color: AppColors.ink2),
        ),
        const SizedBox(height: 20),
        _AuthModeSwitch(
          register: _register,
          onChanged: _busy
              ? null
              : (value) {
                  setState(() {
                    _register = value;
                    // 切换模式时换一个 Form key 清掉上一轮校验提示，输入内容仍由 controller 保留。
                    _formKey = GlobalKey<FormState>();
                  });
                },
        ),
        const SizedBox(height: 14),
        GlassCard(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 14),
          child: Form(
            key: _formKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (isRegister) ...[
                  _FieldLabel('昵称'),
                  TextFormField(
                    controller: _nameController,
                    enabled: !_busy,
                    textInputAction: TextInputAction.next,
                    textCapitalization: TextCapitalization.words,
                    maxLength: 20,
                    decoration: const InputDecoration(
                      hintText: '家人怎么称呼你',
                      prefixIcon: Icon(Icons.badge_outlined, size: 18),
                    ),
                    validator: (value) {
                      final name = (value ?? '').trim();
                      if (name.isEmpty) return '请输入昵称';
                      if (name.length > 20) return '昵称最多 20 个字';
                      return null;
                    },
                  ),
                ],
                _FieldLabel('邮箱'),
                TextFormField(
                  controller: _emailController,
                  enabled: !_busy,
                  keyboardType: TextInputType.emailAddress,
                  autocorrect: false,
                  autofillHints: const [AutofillHints.email],
                  textInputAction: TextInputAction.next,
                  decoration: const InputDecoration(
                    hintText: 'name@example.com',
                    prefixIcon: Icon(Icons.mail_outline_rounded, size: 18),
                  ),
                  validator: (value) {
                    final email = (value ?? '').trim();
                    if (email.isEmpty) return '请输入邮箱';
                    if (!email.contains('@') ||
                        email.startsWith('@') ||
                        email.endsWith('@')) {
                      return '请输入有效的邮箱地址';
                    }
                    return null;
                  },
                ),
                _FieldLabel('密码'),
                TextFormField(
                  controller: _passwordController,
                  enabled: !_busy,
                  obscureText: _obscure,
                  autocorrect: false,
                  enableSuggestions: false,
                  textInputAction: TextInputAction.done,
                  autofillHints: [
                    isRegister
                        ? AutofillHints.newPassword
                        : AutofillHints.password,
                  ],
                  decoration: InputDecoration(
                    hintText: isRegister ? '至少 6 位' : '请输入密码',
                    prefixIcon: const Icon(
                      Icons.lock_outline_rounded,
                      size: 18,
                    ),
                    suffixIcon: IconButton(
                      tooltip: _obscure ? '显示密码' : '隐藏密码',
                      icon: Icon(
                        _obscure
                            ? Icons.visibility_outlined
                            : Icons.visibility_off_outlined,
                        size: 19,
                      ),
                      onPressed: () => setState(() => _obscure = !_obscure),
                    ),
                  ),
                  validator: (value) {
                    final password = value ?? '';
                    if (password.isEmpty) return '请输入密码';
                    if (password.length < 6) return '密码至少 6 位';
                    return null;
                  },
                  onFieldSubmitted: (_) => _submit(),
                ),
                const SizedBox(height: 18),
                _PrimarySubmitButton(
                  busy: _busy,
                  label: submitLabel,
                  onTap: _submit,
                ),
                const SizedBox(height: 8),
                Text(
                  isRegister
                      ? '注册后如果提示需要邮箱确认，请先到邮箱点击确认链接，再回来登录。'
                      : '登录后，家庭账本会自动在成员之间同步。',
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 11,
                    color: AppColors.ink3,
                    height: 1.5,
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        const _InfoNote(
          icon: Icons.lock_outline_rounded,
          text: '个人账本始终只有自己可见；只有你记在家庭账本里的记录会同步给其他成员。',
        ),
      ],
    );
  }

  // ---------------------------------------------------------------- 提交
  Future<void> _submit() async {
    if (_busy) return;
    final form = _formKey.currentState;
    if (form == null || !form.validate()) return;
    FocusScope.of(context).unfocus();

    final state = AppScope.read(context);
    final email = _emailController.text.trim();
    final password = _passwordController.text;
    final name = _nameController.text.trim();
    final register = _register;

    setState(() => _busy = true);
    try {
      if (register) {
        final message = await state.signUp(email, password, name);
        if (!mounted) return;
        setState(() => _busy = false);
        if (message != null) {
          // 需要邮箱确认：仍在页面上，展示提示。
          await showDialog<void>(
            context: context,
            builder: (dialogContext) => AlertDialog(
              backgroundColor: const Color(0xFFFBF6F0),
              surfaceTintColor: Colors.transparent,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(24),
              ),
              title: const Text('请确认邮箱'),
              content: Text(message),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(dialogContext).pop(),
                  child: const Text('知道了'),
                ),
              ],
            ),
          );
          if (!mounted) return;
          setState(() {
            _register = false;
            _formKey = GlobalKey<FormState>();
          });
        } else {
          _showSnack('注册成功，已登录');
          Navigator.of(context).maybePop();
        }
      } else {
        await state.signIn(email, password);
        if (!mounted) return;
        setState(() => _busy = false);
        _showSnack('登录成功');
        Navigator.of(context).maybePop();
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      _showSnack(e.toString());
    }
  }

  Future<void> _signOut() async {
    if (_busy) return;
    final state = AppScope.read(context);
    setState(() => _busy = true);
    try {
      await state.signOut();
      if (!mounted) return;
      setState(() {
        _busy = false;
        _passwordController.clear();
      });
      _showSnack('已退出登录');
    } catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      _showSnack(e.toString());
    }
  }

  void _showSnack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }
}

String _firstChar(String value) {
  final trimmed = value.trim();
  if (trimmed.isEmpty) return '我';
  return String.fromCharCode(trimmed.runes.first);
}

// ============================================================== 私有 widgets

class _AuthModeSwitch extends StatelessWidget {
  const _AuthModeSwitch({required this.register, required this.onChanged});

  final bool register;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 46,
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: const Color(0x5CFFFFFF),
        borderRadius: BorderRadius.circular(23),
        border: Border.all(color: AppColors.glassLine),
      ),
      child: Row(
        children: [
          Expanded(child: _tab('登录', !register, () => onChanged?.call(false))),
          Expanded(child: _tab('注册', register, () => onChanged?.call(true))),
        ],
      ),
    );
  }

  Widget _tab(String label, bool active, VoidCallback onTap) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: active ? null : onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: active ? AppColors.primary : Colors.transparent,
          borderRadius: BorderRadius.circular(19),
          boxShadow: active
              ? const [
                  BoxShadow(
                    color: Color(0x3321A7A0),
                    blurRadius: 10,
                    offset: Offset(0, 4),
                  ),
                ]
              : null,
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 13.5,
            fontWeight: FontWeight.w600,
            color: active ? Colors.white : AppColors.ink2,
          ),
        ),
      ),
    );
  }
}

class _FieldLabel extends StatelessWidget {
  const _FieldLabel(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 4, 4, 6),
      child: Text(
        text,
        style: const TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w600,
          color: AppColors.ink2,
        ),
      ),
    );
  }
}

class _PrimarySubmitButton extends StatelessWidget {
  const _PrimarySubmitButton({
    required this.busy,
    required this.label,
    required this.onTap,
  });

  final bool busy;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 47,
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(24),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: busy ? null : onTap,
          child: Ink(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(24),
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: busy
                    ? const [Color(0xFFBFE2DE), Color(0xFFA7D4D0)]
                    : const [Color(0xFF43C0B5), Color(0xFF0E9A97)],
              ),
              boxShadow: const [
                BoxShadow(
                  color: Color(0x3321A7A0),
                  blurRadius: 14,
                  offset: Offset(0, 6),
                ),
              ],
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (busy) ...[
                  const SizedBox(
                    width: 15,
                    height: 15,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.white,
                    ),
                  ),
                  const SizedBox(width: 8),
                ],
                Text(
                  busy ? '请稍候…' : label,
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: Colors.white,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _InfoNote extends StatelessWidget {
  const _InfoNote({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Icon(icon, size: 14, color: AppColors.warmInk),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: const TextStyle(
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
}
