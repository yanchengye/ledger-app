import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:ledger_core/ledger_core.dart';

import '../../theme/app_theme.dart';

/// Result of the budget dialog: either a new target in cents or a request to
/// clear the target.
class BudgetEditResult {
  const BudgetEditResult.set(this.cents) : clear = false;
  const BudgetEditResult.clear() : cents = null, clear = true;

  final int? cents;
  final bool clear;
}

/// Lets the user enter a monthly / yearly spending target. Amounts use the
/// same exact cents rules as the rest of the app ([parseCents]).
Future<BudgetEditResult?> showBudgetDialog(
  BuildContext context, {
  required String title,
  required String subtitle,
  required int? initialCents,
}) {
  return showDialog<BudgetEditResult>(
    context: context,
    builder: (_) => _BudgetDialog(
      title: title,
      subtitle: subtitle,
      initialCents: initialCents,
    ),
  );
}

class _BudgetDialog extends StatefulWidget {
  const _BudgetDialog({
    required this.title,
    required this.subtitle,
    required this.initialCents,
  });

  final String title;
  final String subtitle;
  final int? initialCents;

  @override
  State<_BudgetDialog> createState() => _BudgetDialogState();
}

class _BudgetDialogState extends State<_BudgetDialog> {
  late final TextEditingController _controller;
  String? _error;

  @override
  void initState() {
    super.initState();
    final initial = widget.initialCents;
    _controller = TextEditingController(
      text: initial == null ? '' : formatCents(initial, grouping: false),
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final cents = parseCents(_controller.text);
    if (cents == null) {
      setState(() {
        _error = _controller.text.trim().isEmpty
            ? '请输入预算金额'
            : '请输入 0.01–9,999,999.99 之间的金额';
      });
      return;
    }
    Navigator.of(context).pop(BudgetEditResult.set(cents));
  }

  void _clear() {
    Navigator.of(context).pop(const BudgetEditResult.clear());
  }

  @override
  Widget build(BuildContext context) {
    final hasTarget = widget.initialCents != null;
    return AlertDialog(
      backgroundColor: const Color(0xFFFBF6F0),
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
      title: Text(
        widget.title,
        style: const TextStyle(
          fontSize: 18,
          fontWeight: FontWeight.w700,
          color: AppColors.ink,
        ),
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            widget.subtitle,
            style: const TextStyle(
              fontSize: 12.5,
              color: AppColors.ink2,
              height: 1.5,
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _controller,
            autofocus: true,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: [
              FilteringTextInputFormatter.allow(RegExp(r'[0-9.,，]')),
            ],
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _submit(),
            onChanged: (_) {
              if (_error != null) setState(() => _error = null);
            },
            decoration: InputDecoration(
              prefixText: '¥ ',
              hintText: '例如 3000',
              errorText: _error,
              helperText: '目标金额（元），超出预算时会提醒你',
              helperStyle: const TextStyle(fontSize: 11, color: AppColors.ink3),
            ),
          ),
        ],
      ),
      actions: [
        if (hasTarget)
          TextButton(
            onPressed: _clear,
            style: TextButton.styleFrom(foregroundColor: AppColors.expense),
            child: const Text('清除预算'),
          ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        FilledButton(onPressed: _submit, child: const Text('保存')),
      ],
    );
  }
}