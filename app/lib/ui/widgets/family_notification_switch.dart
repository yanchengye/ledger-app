import 'package:flutter/material.dart';

import '../../state/app_state.dart';
import '../../theme/app_theme.dart';

/// 「家庭成员通知」 switch card, self-contained so any page can drop it in.
///
/// Typical use inside the Mine page ListView:
///
/// ```dart
/// FamilyNotificationSwitch(state: state)
/// ```
///
/// The switch reflects [AppState.familyNotificationsEnabled] and persists the
/// choice through [AppState.setFamilyNotificationsEnabled]; permission denial
/// or plugin failures are shown as a SnackBar instead of being thrown.
class FamilyNotificationSwitch extends StatefulWidget {
  const FamilyNotificationSwitch({super.key, required this.state});

  final AppState state;

  @override
  State<FamilyNotificationSwitch> createState() =>
      _FamilyNotificationSwitchState();
}

class _FamilyNotificationSwitchState extends State<FamilyNotificationSwitch> {
  bool _busy = false;

  Future<void> _toggle(bool value) async {
    if (_busy) return;
    final messenger = ScaffoldMessenger.maybeOf(context);
    setState(() => _busy = true);
    String message;
    var ok = true;
    try {
      await widget.state.setFamilyNotificationsEnabled(value);
      message = value
          ? '已开启家庭成员通知'
          : '已关闭家庭成员通知';
    } catch (e) {
      ok = false;
      message = e is StateError ? e.message : '设置失败，请稍后重试';
    }
    if (!mounted) return;
    setState(() => _busy = false);
    if (messenger != null) {
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(
          content: Text(message),
          backgroundColor: ok ? null : AppColors.expense,
        ));
    }
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: widget.state,
      builder: (context, _) {
        final enabled = widget.state.familyNotificationsEnabled;
        return GlassCard(
          key: const ValueKey('family-notification-switch'),
          radius: 22,
          padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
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
                  Icons.notifications_active_outlined,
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
                      '家庭成员通知',
                      style: TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w600,
                        color: AppColors.ink,
                      ),
                    ),
                    SizedBox(height: 3),
                    Text(
                      '家人记账、修改或删除时提醒我',
                      style: TextStyle(
                        fontSize: 11.5,
                        color: AppColors.ink2,
                        height: 1.3,
                      ),
                    ),
                  ],
                ),
              ),
              if (_busy)
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 14),
                  child: SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                )
              else
                Switch(
                  value: enabled,
                  onChanged: _toggle,
                  activeThumbColor: Colors.white,
                  activeTrackColor: AppColors.primary,
                ),
            ],
          ),
        );
      },
    );
  }
}