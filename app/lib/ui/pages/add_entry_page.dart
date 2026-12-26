import 'package:flutter/material.dart';
import 'package:flutter/cupertino.dart' show CupertinoTimerPicker, CupertinoTimerPickerMode;
import 'package:ledger_core/ledger_core.dart';

import '../../state/app_state.dart';
import '../../theme/app_theme.dart';
import '../widgets/category_icon.dart';

/// 记一笔 / 编辑记录。
///
/// 页面不使用 [AppBar]：顶部栏、分段控件、金额、分类、备注和元数据都放在
/// 一个可滚动的上半区里；自定义数字键盘固定在底部，小屏也不会溢出。
class AddEntryPage extends StatefulWidget {
  const AddEntryPage({super.key, this.entry, this.initialLedgerId});

  /// 非空 = 编辑模式。
  final LedgerEntry? entry;

  /// 新增时预选的账本 id。
  final String? initialLedgerId;

  @override
  State<AddEntryPage> createState() => _AddEntryPageState();
}

class _AddEntryPageState extends State<AddEntryPage> {
  late bool _editing;
  late EntryType _type;
  late String _categoryKey;
  late String _amountBuffer;
  late DateTime _occurredAt;
  late final TextEditingController _noteController;

  /// 新增时为 null，表示默认付款人「自己」。编辑时取自 entry。
  String? _payerId;
  String? _payerName;

  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final entry = widget.entry;
    _editing = entry != null;
    _type = entry?.type ?? EntryType.expense;
    final cats = categoriesFor(_type);
    final entryCategory = entry?.category;
    _categoryKey =
        (entryCategory != null && cats.any((c) => c.key == entryCategory))
        ? entryCategory
        : cats.first.key;
    _amountBuffer = entry == null
        ? ''
        : formatCents(entry.amountCents, grouping: false);
    _occurredAt = entry == null
        ? DateTime.now()
        : DateTime.fromMillisecondsSinceEpoch(entry.occurredAt);
    _noteController = TextEditingController(text: entry?.note ?? '');
    _payerId = entry?.payerId;
    _payerName = entry?.payerName;

    if (entry == null && widget.initialLedgerId != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _applyInitialLedger(widget.initialLedgerId!);
      });
    }
  }

  @override
  void dispose() {
    _noteController.dispose();
    super.dispose();
  }

  /// 当前这笔账归属的账本。编辑时以 entry.ledgerId 为准。
  Ledger? _ledgerFor(AppState state) {
    final entry = widget.entry;
    if (entry != null) {
      for (final ledger in state.ledgers) {
        if (ledger.id == entry.ledgerId) return ledger;
      }
      return state.activeLedger;
    }
    return state.activeLedger;
  }

  Future<void> _applyInitialLedger(String id) async {
    if (!mounted) return;
    final state = AppScope.read(context);
    if (state.activeLedger?.id == id) return;
    await state.setActiveLedger(id);
    if (!mounted) return;
    setState(() {
      _payerId = null;
      _payerName = null;
    });
  }

  // ------------------------------------------------------------------ actions

  void _setType(EntryType type) {
    if (_type == type) return;
    final cats = categoriesFor(type);
    setState(() {
      _type = type;
      if (!cats.any((c) => c.key == _categoryKey)) {
        _categoryKey = cats.first.key;
      }
    });
  }

  void _onDigit(String digit) {
    if (_saving) return;
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _amountBuffer = appendAmountKey(_amountBuffer, digit);
    });
  }

  void _onBackspace() {
    if (_saving) return;
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _amountBuffer = backspaceAmount(_amountBuffer);
    });
  }

  Future<void> _pickDate() async {
    final first = DateTime(2000, 1, 1);
    final last = DateTime(2100, 12, 31);
    var initial = _occurredAt;
    if (initial.isBefore(first)) initial = first;
    if (initial.isAfter(last)) initial = last;
    final picked = await showDatePicker(
      context: context,
      locale: const Locale('zh', 'CN'),
      initialDate: initial,
      firstDate: first,
      lastDate: last,
      helpText: '选择日期',
      cancelText: '取消',
      confirmText: '确定',
    );
    if (!mounted || picked == null) return;
    setState(() {
      _occurredAt = DateTime(
        picked.year,
        picked.month,
        picked.day,
        _occurredAt.hour,
        _occurredAt.minute,
        _occurredAt.second,
        _occurredAt.millisecond,
      );
    });
  }

  /// 选择时分秒：用 CupertinoTimerPicker 滚轮（时:分:秒）选择当天时刻。
  Future<void> _pickTime() async {
    final chosen = await showModalBottomSheet<DateTime>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) {
        var temp = DateTime(
          _occurredAt.year,
          _occurredAt.month,
          _occurredAt.day,
          _occurredAt.hour,
          _occurredAt.minute,
          _occurredAt.second,
        );
        return Container(
          decoration: const BoxDecoration(
            color: Color(0xFFFBF6F1),
            borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
          ),
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 14),
          child: SafeArea(
            top: false,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 38,
                  height: 4,
                  decoration: BoxDecoration(
                    color: const Color(0x33786A5C),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    const Expanded(
                      child: Padding(
                        padding: EdgeInsets.only(left: 6),
                        child: Text(
                          '选择时刻',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                            color: AppColors.ink,
                          ),
                        ),
                      ),
                    ),
                    TextButton(
                      onPressed: () => Navigator.of(sheetContext).pop(),
                      child: const Text(
                        '取消',
                        style: TextStyle(
                          fontSize: 12.5,
                          color: AppColors.primaryDeep,
                        ),
                      ),
                    ),
                    FilledButton(
                      onPressed: () {
                        Navigator.of(sheetContext).pop(temp);
                      },
                      child: const Text('确定'),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                SizedBox(
                  height: 220,
                  child: CupertinoTimerPicker(
                    mode: CupertinoTimerPickerMode.hms,
                    initialTimerDuration: Duration(
                      hours: _occurredAt.hour,
                      minutes: _occurredAt.minute,
                      seconds: _occurredAt.second,
                    ),
                    onTimerDurationChanged: (d) {
                      temp = DateTime(
                        _occurredAt.year,
                        _occurredAt.month,
                        _occurredAt.day,
                        d.inHours,
                        d.inMinutes % 60,
                        d.inSeconds % 60,
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
    if (chosen == null || !mounted) return;
    setState(() {
      _occurredAt = chosen;
    });
  }

  Future<void> _pickLedger(AppState state) async {
    if (_editing) return;
    final currentId = state.activeLedger?.id;
    final chosen = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) => _buildSheet(
        sheetContext: sheetContext,
        title: '选择账本',
        subtitle: '这笔账记到哪个账本',
        children: state.ledgers.isEmpty
            ? const [
                Padding(
                  padding: EdgeInsets.symmetric(vertical: 28),
                  child: Center(
                    child: Text(
                      '还没有可用账本',
                      style: TextStyle(fontSize: 12.5, color: AppColors.ink3),
                    ),
                  ),
                ),
              ]
            : [
                for (final ledger in state.ledgers)
                  _sheetTile(
                    sheetContext: sheetContext,
                    value: ledger.id,
                    icon: ledger.isFamily
                        ? Icons.home_outlined
                        : Icons.account_balance_wallet_outlined,
                    title: ledger.name,
                    subtitle: ledger.isFamily ? '家庭账本' : '个人账本',
                    selected: ledger.id == currentId,
                  ),
              ],
      ),
    );
    if (chosen == null || chosen == currentId) return;
    await state.setActiveLedger(chosen);
    if (!mounted) return;
    setState(() {
      _payerId = null;
      _payerName = null;
    });
  }

  /// 家庭账本的成员选项：state.members，兜底加上自己，编辑时也保留原付款人。
  List<FamilyMember> _memberOptions(AppState state, Ledger ledger) {
    final familyId = ledger.familyId;
    final out = <FamilyMember>[];
    for (final member in state.members) {
      if (familyId != null && member.familyId != familyId) continue;
      out.add(member);
    }
    if (!out.any((m) => m.userId == state.userId)) {
      out.insert(
        0,
        FamilyMember(
          familyId: familyId ?? '',
          userId: state.userId,
          displayName: state.displayName,
          role: 'owner',
          joinedAt: 0,
        ),
      );
    }
    final payerId = _payerId;
    if (payerId != null &&
        payerId.isNotEmpty &&
        !out.any((m) => m.userId == payerId)) {
      out.add(
        FamilyMember(
          familyId: familyId ?? '',
          userId: payerId,
          displayName: (_payerName != null && _payerName!.isNotEmpty)
              ? _payerName!
              : '成员',
          role: 'member',
          joinedAt: 0,
        ),
      );
    }
    return out;
  }

  Future<void> _pickPayer(AppState state) async {
    final ledger = _ledgerFor(state);
    if (ledger == null || !ledger.isFamily) return;
    final members = _memberOptions(state, ledger);
    final currentId = _payerId ?? state.userId;
    final chosen = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) => _buildSheet(
        sheetContext: sheetContext,
        title: '选择付款人',
        subtitle: '这笔钱是谁付的',
        children: [
          for (final member in members)
            _sheetTile(
              sheetContext: sheetContext,
              value: member.userId,
              icon: Icons.person_outline_rounded,
              title: member.displayName.isEmpty ? '成员' : member.displayName,
              subtitle: member.userId == state.userId
                  ? '我'
                  : (member.isOwner ? '账主' : null),
              selected: member.userId == currentId,
            ),
        ],
      ),
    );
    if (chosen == null || chosen == currentId) return;
    FamilyMember? picked;
    for (final member in members) {
      if (member.userId == chosen) {
        picked = member;
        break;
      }
    }
    if (picked == null) return;
    final chosenMember = picked;
    if (!mounted) return;
    setState(() {
      _payerId = chosenMember.userId;
      _payerName = chosenMember.displayName;
    });
  }

  void _showMessage(String text) {
    final messenger = ScaffoldMessenger.maybeOf(context);
    if (messenger == null) return;
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _save() async {
    if (_saving) return;
    final error = validateAmountText(_amountBuffer);
    final cents = parseCents(_amountBuffer);
    if (error != null || cents == null) {
      _showMessage(error ?? '请输入金额');
      return;
    }
    final state = AppScope.read(context);
    final entry = widget.entry;
    final ledger = _ledgerFor(state);
    if (entry == null && ledger == null) {
      _showMessage('没有可用账本');
      return;
    }
    final note = _noteController.text;
    setState(() => _saving = true);
    try {
      if (entry != null) {
        await state.updateEntry(
          entry.copyWith(
            type: _type,
            amountCents: cents,
            category: _categoryKey,
            note: note,
            occurredAt: _occurredAt.millisecondsSinceEpoch,
            payerId: _payerId,
            payerName: _payerName,
          ),
        );
      } else {
        await state.addEntry(
          type: _type,
          amountCents: cents,
          category: _categoryKey,
          note: note,
          occurredAt: _occurredAt.millisecondsSinceEpoch,
          payerId: _payerId,
          payerName: _payerName,
          ledgerId: state.activeLedger?.id,
        );
      }
      if (!mounted) return;
      final messenger = ScaffoldMessenger.of(context);
      Navigator.of(context).pop(true);
      messenger.showSnackBar(
        SnackBar(content: Text(entry == null ? '已记一笔' : '已保存修改')),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      _showMessage('保存失败：${'$e'.replaceFirst('Bad state: ', '')}');
    }
  }

  // ------------------------------------------------------------------ build

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final ledger = _ledgerFor(state);
    final isFamily = ledger?.isFamily ?? false;
    final typeLabel = _type == EntryType.expense ? '支出' : '收入';
    final ledgerKind = isFamily ? '家庭账本' : '个人账本';

    return Scaffold(
      backgroundColor: const Color(0xFFF3E9DF),
      body: AppBackground(
        child: SafeArea(
          child: LayoutBuilder(
            builder: (context, constraints) {
              // 屏幕很矮（如小屏弹起系统键盘）时先收起自定义键盘，
              // 让上半区可以滚动，避免 Column 溢出。
              final showKeypad = constraints.maxHeight >= 400;
              return Column(
                children: [
                  Expanded(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(18, 10, 18, 8),
                      keyboardDismissBehavior:
                          ScrollViewKeyboardDismissBehavior.onDrag,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _buildTopBar(ledger?.name ?? '账本'),
                          const SizedBox(height: 12),
                          _buildTypeSwitch(),
                          const SizedBox(height: 10),
                          _buildAmount(ledgerKind, typeLabel),
                          const SizedBox(height: 12),
                          _buildCategoryGrid(),
                          const SizedBox(height: 10),
                          _buildNoteCard(),
                          const SizedBox(height: 8),
                          _buildMetaCard(state, isFamily),
                        ],
                      ),
                    ),
                  ),
                  if (showKeypad)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(18, 4, 18, 10),
                      child: _buildKeypad(),
                    ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _buildTopBar(String ledgerName) {
    return Row(
      children: [
        RoundIconButton(
          icon: Icons.arrow_back,
          tooltip: '返回',
          onTap: () => Navigator.of(context).maybePop(),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            _editing ? '编辑记录' : '记一笔',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 19,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.2,
              color: AppColors.ink,
            ),
          ),
        ),
        const SizedBox(width: 8),
        GlassPill(
          key: const ValueKey('ledger-pill'),
          height: 30,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          onTap: _editing ? null : () => _pickLedger(AppScope.read(context)),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 7,
                height: 7,
                decoration: BoxDecoration(
                  color: AppColors.primary,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              const SizedBox(width: 6),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 112),
                child: Text(
                  ledgerName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              if (!_editing) ...[
                const SizedBox(width: 2),
                const Icon(
                  Icons.expand_more_rounded,
                  size: 15,
                  color: Color(0xFF5E4D3E),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildTypeSwitch() {
    Widget tab(EntryType type, String label) {
      final selected = _type == type;
      return Expanded(
        child: Semantics(
          button: true,
          selected: selected,
          label: label,
          child: GestureDetector(
            key: ValueKey('type-$label'),
            behavior: HitTestBehavior.opaque,
            onTap: () => _setType(type),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 160),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: selected
                    ? Colors.white.withValues(alpha: 0.92)
                    : Colors.transparent,
                borderRadius: BorderRadius.circular(15),
                boxShadow: selected
                    ? const [
                        BoxShadow(
                          color: Color(0x593C2C1C),
                          blurRadius: 8,
                          offset: Offset(0, 3),
                          spreadRadius: -4,
                        ),
                      ]
                    : null,
              ),
              child: Text(
                label,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                  color: selected
                      ? const Color(0xFF2A2622)
                      : const Color(0xFF8C7E70),
                ),
              ),
            ),
          ),
        ),
      );
    }

    return Center(
      child: Container(
        width: 168,
        height: 36,
        padding: const EdgeInsets.all(3),
        decoration: BoxDecoration(
          color: const Color(0x6BFFFFFF),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: const Color(0xA8FFFFFF)),
        ),
        child: Row(
          children: [tab(EntryType.expense, '支出'), tab(EntryType.income, '收入')],
        ),
      ),
    );
  }

  Widget _buildAmount(String ledgerKind, String typeLabel) {
    final hasValue = _amountBuffer.isNotEmpty;
    return Column(
      children: [
        SizedBox(
          height: 64,
          child: Center(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(top: 9, right: 4),
                    child: Text(
                      '¥',
                      style: TextStyle(
                        fontSize: 26,
                        fontWeight: FontWeight.w600,
                        color: AppColors.ink.withValues(alpha: 0.75),
                      ),
                    ),
                  ),
                  Text(
                    hasValue ? _amountBuffer : '0.00',
                    style: TextStyle(
                      fontSize: 48,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -1.44,
                      height: 1.1,
                      color: hasValue
                          ? const Color(0xFF201B16)
                          : const Color(0xFF201B16).withValues(alpha: 0.28),
                    ),
                  ),
                  const SizedBox(width: 3),
                  Container(
                    width: 2,
                    height: 38,
                    decoration: BoxDecoration(
                      color: AppColors.primary,
                      borderRadius: BorderRadius.circular(1),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: 2),
        Text(
          '$ledgerKind · $typeLabel',
          style: const TextStyle(
            fontSize: 11,
            letterSpacing: 0.22,
            color: Color(0xFF988574),
          ),
        ),
      ],
    );
  }

  Widget _buildCategoryGrid() {
    final cats = categoriesFor(_type);
    return LayoutBuilder(
      builder: (context, constraints) {
        const gap = 6.0;
        final cellWidth = (constraints.maxWidth - gap * 3) / 4;
        return Wrap(
          spacing: gap,
          runSpacing: gap,
          children: [
            for (final cat in cats)
              _buildCategoryCell(cat, cat.key == _categoryKey, cellWidth),
          ],
        );
      },
    );
  }

  Widget _buildCategoryCell(Category cat, bool selected, double width) {
    final visual = CategoryVisual.of(cat.key);
    return SizedBox(
      width: width,
      child: Semantics(
        button: true,
        selected: selected,
        label: cat.label,
        child: GestureDetector(
          key: ValueKey('category-${cat.key}'),
          behavior: HitTestBehavior.opaque,
          onTap: () {
            if (_categoryKey == cat.key) return;
            setState(() => _categoryKey = cat.key);
          },
          child: Container(
            padding: const EdgeInsets.only(top: 5, bottom: 4),
            decoration: BoxDecoration(
              color: selected
                  ? Colors.white.withValues(alpha: 0.66)
                  : Colors.transparent,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: selected
                    ? Colors.white.withValues(alpha: 0.95)
                    : Colors.transparent,
              ),
              boxShadow: selected
                  ? const [
                      BoxShadow(
                        color: Color(0x593C2C1C),
                        blurRadius: 12,
                        offset: Offset(0, 4),
                        spreadRadius: -8,
                      ),
                    ]
                  : null,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 41,
                  height: 41,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: selected
                        ? null
                        : Colors.white.withValues(alpha: 0.42),
                    gradient: selected
                        ? const LinearGradient(
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                            colors: [Color(0xFF54C9BD), Color(0xFF12A09C)],
                          )
                        : null,
                    border: Border.all(
                      color: selected
                          ? Colors.transparent
                          : const Color(0x99FFFFFF),
                    ),
                    boxShadow: selected
                        ? const [
                            BoxShadow(
                              color: Color(0xA60F9691),
                              blurRadius: 14,
                              offset: Offset(0, 7),
                              spreadRadius: -7,
                            ),
                          ]
                        : null,
                  ),
                  child: Icon(
                    visual.icon,
                    size: 20,
                    color: selected ? Colors.white : visual.ink,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  cat.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                    color: selected
                        ? const Color(0xFF0F8D8A)
                        : const Color(0xFF7A6D60),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildNoteCard() {
    return GlassCard(
      radius: 16,
      blur: 14,
      padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 10),
      child: Row(
        children: [
          const Icon(Icons.edit_outlined, size: 16, color: Color(0xFF8A7A6B)),
          const SizedBox(width: 8),
          Expanded(
            child: TextField(
              key: const ValueKey('note-field'),
              controller: _noteController,
              maxLength: 200,
              maxLines: 1,
              textInputAction: TextInputAction.done,
              style: const TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w500,
                color: Color(0xFF3A3028),
              ),
              decoration: const InputDecoration(
                hintText: '给这笔账加个备注（选填）',
                hintStyle: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w400,
                  color: Color(0xFFA89A8B),
                ),
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                disabledBorder: InputBorder.none,
                errorBorder: InputBorder.none,
                focusedErrorBorder: InputBorder.none,
                filled: false,
                isDense: true,
                contentPadding: EdgeInsets.zero,
                counterText: '',
              ),
            ),
          ),
          const SizedBox(width: 8),
          ValueListenableBuilder<TextEditingValue>(
            valueListenable: _noteController,
            builder: (context, value, _) => Text(
              '${value.text.length} / 200',
              style: const TextStyle(fontSize: 10, color: Color(0xFFA99B8D)),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMetaCard(AppState state, bool isFamily) {
    final payerName = (_payerName != null && _payerName!.isNotEmpty)
        ? _payerName!
        : (state.displayName.isEmpty ? '我' : state.displayName);
    return GlassCard(
      radius: 16,
      blur: 14,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
      child: Material(
        color: Colors.transparent,
        child: Column(
          children: [
            _buildMetaRow(
              key: const ValueKey('date-row'),
              label: '日期',
              value: _dateLabel(_occurredAt),
              icon: Icons.chevron_right_rounded,
              onTap: _pickDate,
            ),
            const Divider(height: 1, color: Color(0x0F463728)),
            _buildMetaRow(
              key: const ValueKey('time-row'),
              label: '时刻',
              value: _timeLabel(_occurredAt),
              icon: Icons.chevron_right_rounded,
              onTap: _pickTime,
            ),
            const Divider(height: 1, color: Color(0x0F463728)),
            _buildMetaRow(
              key: const ValueKey('payer-row'),
              label: '付款人',
              value: isFamily ? payerName : '我',
              leading: Container(
                width: 17,
                height: 17,
                decoration: const BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [Color(0xFF8FCF7D), Color(0xFF58AD56)],
                  ),
                ),
              ),
              icon: isFamily ? Icons.chevron_right_rounded : null,
              onTap: isFamily ? () => _pickPayer(state) : null,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMetaRow({
    Key? key,
    required String label,
    required String value,
    Widget? leading,
    IconData? icon,
    required VoidCallback? onTap,
  }) {
    return InkWell(
      key: key,
      borderRadius: BorderRadius.circular(12),
      onTap: onTap,
      child: SizedBox(
        height: 37,
        child: Row(
          children: [
            Text(
              label,
              style: const TextStyle(fontSize: 11.5, color: Color(0xFF8C7D6E)),
            ),
            const Spacer(),
            if (leading != null) ...[leading, const SizedBox(width: 5)],
            Flexible(
              child: Text(
                value,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w500,
                  color: Color(0xFF3A3028),
                ),
              ),
            ),
            if (icon != null) ...[
              const SizedBox(width: 3),
              Icon(icon, size: 15, color: const Color(0xFF8C7D6E)),
            ],
          ],
        ),
      ),
    );
  }

  String _dateLabel(DateTime date) {
    final now = DateTime.now();
    if (date.year == now.year &&
        date.month == now.month &&
        date.day == now.day) {
      return '今天 · ${date.month}月${date.day}日';
    }
    return '${date.year}年${date.month}月${date.day}日';
  }

  String _timeLabel(DateTime date) {
    final h = date.hour.toString().padLeft(2, '0');
    final m = date.minute.toString().padLeft(2, '0');
    final s = date.second.toString().padLeft(2, '0');
    return '$h:$m:$s';
  }

  // ---------------------------------------------------------------- keypad

  Widget _buildKeypad() {
    const gap = SizedBox(width: 7);
    const rowGap = SizedBox(height: 7);

    return LayoutBuilder(
      builder: (context, constraints) {
        final cellWidth = (constraints.maxWidth - 21) / 4;
        final leftWidth = cellWidth * 3 + 14;

        Widget digit(String value) => SizedBox(
          width: cellWidth,
          child: _padKey(
            key: ValueKey('amount-key-$value'),
            onTap: _saving ? null : () => _onDigit(value),
            child: Text(
              value,
              style: const TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.w600,
                color: Color(0xFF2D2722),
              ),
            ),
          ),
        );

        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                digit('1'),
                gap,
                digit('2'),
                gap,
                digit('3'),
                gap,
                SizedBox(
                  width: cellWidth,
                  child: _padKey(
                    key: const ValueKey('amount-backspace'),
                    onTap: _saving ? null : _onBackspace,
                    child: const Icon(
                      Icons.backspace_outlined,
                      size: 19,
                      color: Color(0xFF6E6153),
                    ),
                  ),
                ),
              ],
            ),
            rowGap,
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: leftWidth,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Row(
                        children: [
                          digit('4'),
                          gap,
                          digit('5'),
                          gap,
                          digit('6'),
                        ],
                      ),
                      rowGap,
                      Row(
                        children: [
                          digit('7'),
                          gap,
                          digit('8'),
                          gap,
                          digit('9'),
                        ],
                      ),
                      rowGap,
                      Row(
                        children: [
                          SizedBox(
                            width: cellWidth * 2 + 7,
                            child: _padKey(
                              key: const ValueKey('amount-key-0'),
                              onTap: _saving ? null : () => _onDigit('0'),
                              child: const Align(
                                alignment: Alignment.centerLeft,
                                child: Padding(
                                  padding: EdgeInsets.only(left: 27),
                                  child: Text(
                                    '0',
                                    style: TextStyle(
                                      fontSize: 20,
                                      fontWeight: FontWeight.w600,
                                      color: Color(0xFF2D2722),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                          gap,
                          digit('.'),
                        ],
                      ),
                    ],
                  ),
                ),
                gap,
                SizedBox(width: cellWidth, child: _buildSaveKey()),
              ],
            ),
          ],
        );
      },
    );
  }

  Widget _padKey({
    Key? key,
    required VoidCallback? onTap,
    required Widget child,
  }) {
    return Container(
      key: key,
      height: 46,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: const Color(0x80FFFFFF),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xB3FFFFFF)),
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          child: Center(child: child),
        ),
      ),
    );
  }

  Widget _buildSaveKey() {
    return Container(
      height: 152,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF3FC0B6), Color(0xFF0D9895)],
        ),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0x59FFFFFF)),
        boxShadow: const [
          BoxShadow(
            color: Color(0xB30C8C88),
            blurRadius: 22,
            offset: Offset(0, 12),
            spreadRadius: -12,
          ),
        ],
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          key: const ValueKey('amount-save'),
          onTap: _saving ? null : _save,
          child: Opacity(
            opacity: _saving ? 0.65 : 1,
            child: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (_saving)
                    const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  else
                    const Text(
                      '保存',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        letterSpacing: 1.8,
                      ),
                    ),
                  const SizedBox(height: 2),
                  Text(
                    _editing ? '保存修改' : '记一笔',
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.8),
                      fontSize: 9,
                      fontWeight: FontWeight.w500,
                      letterSpacing: 0.36,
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

  // ----------------------------------------------------------- bottom sheet

  Widget _buildSheet({
    required BuildContext sheetContext,
    required String title,
    String? subtitle,
    required List<Widget> children,
  }) {
    return Container(
      decoration: const BoxDecoration(
        color: Color(0xFFFBF6F1),
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 14),
      child: SafeArea(
        top: false,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(sheetContext).height * 0.72,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 38,
                height: 4,
                decoration: BoxDecoration(
                  color: const Color(0x33786A5C),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              const SizedBox(height: 14),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            title,
                            style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                              color: AppColors.ink,
                            ),
                          ),
                          if (subtitle != null)
                            Padding(
                              padding: const EdgeInsets.only(top: 2),
                              child: Text(
                                subtitle,
                                style: const TextStyle(
                                  fontSize: 11,
                                  color: AppColors.ink3,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                    TextButton(
                      onPressed: () => Navigator.of(sheetContext).pop(),
                      child: const Text(
                        '取消',
                        style: TextStyle(
                          fontSize: 12.5,
                          color: AppColors.primaryDeep,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              Flexible(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: children,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _sheetTile({
    required BuildContext sheetContext,
    required String value,
    required IconData icon,
    required String title,
    String? subtitle,
    required bool selected,
  }) {
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Material(
        color: selected ? const Color(0xCCFFFFFF) : Colors.transparent,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: () => Navigator.of(sheetContext).pop(value),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
            child: Row(
              children: [
                Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: selected
                        ? const Color(0x1F16A6A3)
                        : const Color(0x66FFFFFF),
                  ),
                  child: Icon(
                    icon,
                    size: 18,
                    color: selected
                        ? AppColors.primaryDeep
                        : const Color(0xFF7A6D60),
                  ),
                ),
                const SizedBox(width: 11),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: selected
                              ? FontWeight.w600
                              : FontWeight.w500,
                          color: AppColors.ink,
                        ),
                      ),
                      if (subtitle != null)
                        Text(
                          subtitle,
                          style: const TextStyle(
                            fontSize: 10.5,
                            color: AppColors.ink3,
                          ),
                        ),
                    ],
                  ),
                ),
                if (selected)
                  const Icon(
                    Icons.check_circle_rounded,
                    size: 19,
                    color: AppColors.primary,
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
