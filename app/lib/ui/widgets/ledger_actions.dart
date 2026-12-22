import 'package:flutter/material.dart';
import 'package:ledger_core/ledger_core.dart';

import '../../state/app_state.dart';
import '../../theme/app_theme.dart';

/// Human readable error text from a thrown [StateError] / [Exception].
String friendlyError(Object error) {
  var text = error.toString();
  if (text.startsWith('Bad state: ')) {
    text = text.substring('Bad state: '.length);
  } else if (text.startsWith('Exception: ')) {
    text = text.substring('Exception: '.length);
  }
  return text;
}

/// Entry point shared by the home ledger sheet, the "我的" ledger list and the
/// family page: explains what deleting the ledger means, asks for confirmation
/// and then calls [AppState.deleteLedger].
Future<bool> confirmAndDeleteLedger(
  BuildContext context,
  AppState state,
  Ledger ledger,
) async {
  if (!state.canDeleteLedger(ledger)) {
    _snack(context, '你没有权限删除这个账本');
    return false;
  }
  final isFamily = ledger.isFamily;
  final isOwner = state.permissions.canManageFamily(ledger);
  final String actionLabel;
  final String title;
  final String message;
  if (!isFamily) {
    actionLabel = '删除';
    title = '删除账本';
    message = '确定删除「${ledger.name}」吗？\n\n'
        '这个账本里的所有账单和预算设置都会从这台设备上永久删除，且无法恢复。';
  } else if (isOwner) {
    actionLabel = '解散并删除';
    title = '删除家庭账本';
    message = '确定删除家庭账本「${ledger.name}」吗？\n\n'
        '所有成员都将无法再查看这个家庭账本；家庭里的全部账单、成员和邀请码都会永久删除，且无法恢复。';
  } else {
    actionLabel = '退出家庭';
    title = '退出家庭账本';
    message = '确定退出家庭账本「${ledger.name}」吗？\n\n'
        '退出后你将无法再查看这个家庭的账目，本机缓存的家庭数据和预算设置也会被清除。';
  }

  final confirmed = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      backgroundColor: const Color(0xFFFBF6F0),
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
      title: Text(
        title,
        style: const TextStyle(
          fontSize: 18,
          fontWeight: FontWeight.w700,
          color: AppColors.ink,
        ),
      ),
      content: Text(
        message,
        style: const TextStyle(
          fontSize: 13,
          color: AppColors.ink2,
          height: 1.55,
        ),
      ),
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
          child: Text(actionLabel),
        ),
      ],
    ),
  );
  if (confirmed != true) return false;
  if (!context.mounted) return false;
  try {
    await state.deleteLedger(ledger);
    if (!context.mounted) return true;
    _snack(
      context,
      !isFamily
          ? '已删除账本「${ledger.name}」'
          : (isOwner ? '已删除家庭账本' : '已退出家庭账本'),
    );
    return true;
  } catch (e) {
    if (!context.mounted) return false;
    _snack(context, '删除失败：${friendlyError(e)}');
    return false;
  }
}

void _snack(BuildContext context, String message) {
  final messenger = ScaffoldMessenger.maybeOf(context);
  if (messenger == null) return;
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));
}