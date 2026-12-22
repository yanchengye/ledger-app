import 'package:flutter/material.dart';
import 'package:ledger_core/ledger_core.dart';

import '../../state/app_state.dart';
import '../../theme/app_theme.dart';
import '../widgets/budget_dialog.dart';
import '../widgets/category_icon.dart';
import '../widgets/ledger_actions.dart';
import '../widgets/user_avatar.dart';
import 'add_entry_page.dart';
import 'calendar_page.dart';
import 'entries_page.dart';

/// 首页：账本切换、月份切换、收支总览、预算占位卡和按天分组的近期账单。
/// 背景与底部导航由外层脚手架提供，这里只返回可滚动内容。
class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  final TextEditingController _searchController = TextEditingController();
  bool _searchOpen = false;

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  // ------------------------------------------------------------------ build
  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final groups = _groupByDay(state.homeEntries);
    final hasEntries =
        state.ledgers.isNotEmpty && state.homeEntries.isNotEmpty;

    return RefreshIndicator(
      color: AppColors.primary,
      backgroundColor: Colors.white,
      onRefresh: () => _refresh(state),
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(
          parent: ClampingScrollPhysics(),
        ),
        padding: const EdgeInsets.only(top: 6, bottom: 120),
        children: [
          _buildHeader(state),
          if (_searchOpen || state.categoryFilter != null)
            _buildSearchArea(state),
          _buildMonthRow(state),
          if (state.syncing || state.syncError != null) _buildSyncLine(state),
          _buildOverview(state),
          _buildBudgets(state),
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 2, 18, 0),
            child: SectionTitle(
              title: state.isYearView ? '本年账单' : '近期账单',
              action: '查看更多',
              onAction: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => EntriesPage(
                    initialScope: state.isYearView
                        ? EntryScope.year
                        : EntryScope.month,
                  ),
                ),
              ),
            ),
          ),
          if (!hasEntries)
            _buildEmpty(state)
          else
            ...groups.map((g) => _buildDayGroup(g, state)),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------- header
  Widget _buildHeader(AppState state) {
    final ledger = state.activeLedger;
    final subtitle = state.isFamilyLedger
        ? '家庭账本 · ${state.members.length} 人'
        : '个人账本';
    final title = ledger?.name ?? (state.ledgers.isEmpty ? '还没有账本' : '选择账本');

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 18),
      child: Row(
        children: [
          _Avatar(base64: state.myAvatarBase64),
          const SizedBox(width: 11),
          Expanded(
            child: InkWell(
              borderRadius: BorderRadius.circular(14),
              onTap: () => _showLedgerSheet(state),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w500,
                        color: AppColors.ink2,
                      ),
                    ),
                    const SizedBox(height: 1),
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 20,
                              fontWeight: FontWeight.w700,
                              color: AppColors.ink,
                              letterSpacing: -0.3,
                            ),
                          ),
                        ),
                        const SizedBox(width: 2),
                        const Icon(
                          Icons.keyboard_arrow_down_rounded,
                          size: 20,
                          color: AppColors.ink2,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
          RoundIconButton(
            icon: _searchOpen ? Icons.close : Icons.search,
            size: 42,
            iconSize: 20,
            tooltip: _searchOpen ? '关闭搜索' : '搜索',
            onTap: () => _toggleSearch(state),
          ),
          const SizedBox(width: 8),
          RoundIconButton(
            icon: Icons.person_add_alt_1,
            size: 42,
            iconSize: 19,
            tooltip: '家庭账本',
            onTap: () => _showFamilySheet(state),
          ),
        ],
      ),
    );
  }

  void _toggleSearch(AppState state) {
    final opening = !_searchOpen;
    setState(() => _searchOpen = opening);
    if (opening) {
      _searchController.text = state.search;
      _searchController.selection = TextSelection.collapsed(
        offset: _searchController.text.length,
      );
    } else {
      _searchController.clear();
      if (state.search.isNotEmpty) {
        state.setSearch('');
      }
    }
  }

  // ------------------------------------------------------------ search area
  Widget _buildSearchArea(AppState state) {
    final categories = <String>[];
    for (final e in state.homeAllEntries) {
      if (!categories.contains(e.category)) categories.add(e.category);
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 12, 18, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (_searchOpen)
            TextField(
              controller: _searchController,
              autofocus: true,
              textInputAction: TextInputAction.search,
              onChanged: (value) => state.setSearch(value),
              style: const TextStyle(fontSize: 14, color: AppColors.ink),
              decoration: InputDecoration(
                hintText: '搜索备注、分类或付款人',
                prefixIcon: const Icon(
                  Icons.search_rounded,
                  size: 19,
                  color: AppColors.ink3,
                ),
                prefixIconConstraints: const BoxConstraints(minWidth: 38),
                suffixIcon: state.search.isEmpty
                    ? null
                    : IconButton(
                        tooltip: '清空搜索',
                        icon: const Icon(
                          Icons.clear_rounded,
                          size: 18,
                          color: AppColors.ink3,
                        ),
                        onPressed: () {
                          _searchController.clear();
                          state.setSearch('');
                        },
                      ),
              ),
            ),
          if (categories.isNotEmpty || state.categoryFilter != null) ...[
            const SizedBox(height: 10),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (final key in categories) ...[
                    GlassPill(
                      active: state.categoryFilter == key,
                      onTap: () => state.setCategoryFilter(
                        state.categoryFilter == key ? null : key,
                      ),
                      child: Text(categoryLabel(key)),
                    ),
                    const SizedBox(width: 7),
                  ],
                  if (state.categoryFilter != null)
                    GlassPill(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      onTap: () => state.setCategoryFilter(null),
                      child: const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.clear_rounded,
                            size: 13,
                            color: AppColors.ink2,
                          ),
                          SizedBox(width: 3),
                          Text('清除筛选'),
                        ],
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

  // ------------------------------------------------------------- month row
  Widget _buildMonthRow(AppState state) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 14, 18, 0),
      child: Row(
        children: [
          _MonthChevron(
            icon: Icons.chevron_left_rounded,
            tooltip: state.isYearView ? '上一年' : '上个月',
            onTap: state.isYearView ? state.previousYear : state.previousMonth,
          ),
          const SizedBox(width: 2),
          Expanded(
            child: Row(
              children: [
                Flexible(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(
                      state.isYearView
                          ? '${state.month.year}年'
                          : state.month.label,
                      style: const TextStyle(
                        fontSize: 21,
                        fontWeight: FontWeight.w700,
                        color: AppColors.ink,
                        letterSpacing: -0.4,
                        fontFeatures: [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          _MonthChevron(
            icon: Icons.chevron_right_rounded,
            tooltip: state.isYearView ? '下一年' : '下个月',
            onTap: state.isYearView ? state.nextYear : state.nextMonth,
          ),
          const SizedBox(width: 10),
          GlassPill(
            key: const ValueKey('home-view-mode'),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
            onTap: () => _showViewModeSheet(state),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  state.isYearView ? '按年显示' : '按月显示',
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w500,
                    color: Color(0xFF392F26),
                  ),
                ),
                const SizedBox(width: 2),
                const Icon(
                  Icons.keyboard_arrow_down_rounded,
                  size: 15,
                  color: AppColors.ink2,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// 点击「按月显示 / 按年显示」后选择首页的统计区间。
  Future<void> _showViewModeSheet(AppState state) async {
    final selected = await _showSheet<HomeViewMode>((sheetContext) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const _SheetGrabber(),
          const Padding(
            padding: EdgeInsets.fromLTRB(20, 10, 20, 6),
            child: Text(
              '显示方式',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: AppColors.ink,
              ),
            ),
          ),
          for (final option in const [
            (
              mode: HomeViewMode.month,
              title: '按月显示',
              subtitle: '只统计所选月份的收支和账单',
            ),
            (
              mode: HomeViewMode.year,
              title: '按年显示',
              subtitle: '汇总所选年份全年的收支和账单',
            ),
          ])
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: _SheetAction(
                icon: option.mode == HomeViewMode.month
                    ? Icons.calendar_view_month_rounded
                    : Icons.calendar_month_rounded,
                label: option.title,
                subtitle: option.subtitle,
                trailing: option.mode == state.homeViewMode
                    ? const Icon(
                        Icons.check_circle_rounded,
                        size: 20,
                        color: AppColors.primary,
                      )
                    : null,
                onTap: () => Navigator.of(sheetContext).pop(option.mode),
              ),
            ),
          const SizedBox(height: 8),
        ],
      );
    });
    if (selected == null || !mounted) return;
    if (selected != state.homeViewMode) {
      _resetSearchUI();
      await state.setHomeViewMode(selected);
      if (!mounted) return;
      _showSnack(
        selected == HomeViewMode.year ? '已切换为按年显示' : '已切换为按月显示',
      );
    }
  }

  Widget _buildSyncLine(AppState state) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(22, 8, 18, 0),
      child: Row(
        children: [
          if (state.syncing) ...[
            const SizedBox(
              width: 11,
              height: 11,
              child: CircularProgressIndicator(
                strokeWidth: 1.5,
                color: AppColors.primary,
              ),
            ),
            const SizedBox(width: 6),
            const Text(
              '同步中…',
              style: TextStyle(fontSize: 11.5, color: AppColors.ink2),
            ),
          ] else ...[
            const Icon(
              Icons.cloud_off_rounded,
              size: 13,
              color: AppColors.warmInk,
            ),
            const SizedBox(width: 5),
            const Flexible(
              child: Text(
                '同步失败，稍后重试',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 11.5, color: AppColors.warmInk),
              ),
            ),
            TextButton(
              style: TextButton.styleFrom(
                minimumSize: Size.zero,
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                visualDensity: VisualDensity.compact,
              ),
              onPressed: state.syncNow,
              child: const Text(
                '重试',
                style: TextStyle(fontSize: 11.5, color: AppColors.primaryDeep),
              ),
            ),
          ],
        ],
      ),
    );
  }

  // --------------------------------------------------------------- overview
  Widget _buildOverview(AppState state) {
    final summary = state.homeSummary;
    final sparkValues = state.isYearView
        ? _monthlyExpense(state.homeAllEntries, state.month.year)
        : _dailyExpense(state.homeAllEntries, state.month);

    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 14, 18, 0),
      child: GlassCard(
        radius: 26,
        padding: const EdgeInsets.fromLTRB(18, 16, 16, 15),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Text(
                  '收支总览',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                    color: AppColors.ink2,
                  ),
                ),
                const Spacer(),
                InkWell(
                  key: const ValueKey('open-calendar'),
                  borderRadius: BorderRadius.circular(8),
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => const CalendarPage(),
                    ),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 4,
                      vertical: 3,
                    ),
                    child: Text(
                      state.isYearView ? '${state.month.year} 年 · 日历 ›' : '收支日历 ›',
                      style: const TextStyle(
                        fontSize: 12,
                        color: AppColors.ink3,
                      ),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Text(
              state.isYearView ? '本年支出' : '本月支出',
              style: const TextStyle(fontSize: 11.5, color: AppColors.ink3),
            ),
            const SizedBox(height: 1),
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Expanded(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(
                      '¥${formatCents(summary.expenseCents)}',
                      style: const TextStyle(
                        fontSize: 34,
                        fontWeight: FontWeight.w700,
                        color: AppColors.ink,
                        letterSpacing: -0.02,
                        height: 1.15,
                        fontFeatures: [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                SizedBox(
                  width: 122,
                  height: 52,
                  child: CustomPaint(
                    painter: _SparklinePainter(values: sparkValues),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: _SummaryFoot(
                    dotColor: AppColors.primary,
                    label: '收入',
                    amount: '¥${formatCents(summary.incomeCents)}',
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _SummaryFoot(
                    dotColor: AppColors.ink3,
                    label: '结余',
                    amount: _signedMoney(summary.balanceCents),
                    amountColor: summary.balanceCents < 0
                        ? AppColors.expense
                        : AppColors.primaryDeep,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  List<double> _dailyExpense(List<LedgerEntry> entries, MonthRange month) {
    final days = DateTime(month.year, month.month + 1, 0).day;
    final values = List<double>.filled(days, 0);
    for (final e in entries) {
      if (e.type != EntryType.expense) continue;
      final dt = DateTime.fromMillisecondsSinceEpoch(e.occurredAt);
      if (dt.year != month.year || dt.month != month.month) continue;
      values[dt.day - 1] += e.amountCents.toDouble();
    }
    return values;
  }

  /// 按年显示时总览趋势线改为 12 个月的支出汇总。
  List<double> _monthlyExpense(List<LedgerEntry> entries, int year) {
    final values = List<double>.filled(12, 0);
    for (final e in entries) {
      if (e.type != EntryType.expense) continue;
      final dt = DateTime.fromMillisecondsSinceEpoch(e.occurredAt);
      if (dt.year != year) continue;
      values[dt.month - 1] += e.amountCents.toDouble();
    }
    return values;
  }

  /// 用 formatSignedCents 的格式，把正负号放到 ¥ 前面：+¥7,713.60 / −¥12.00。
  String _signedMoney(int cents) {
    final body = formatSignedCents(cents);
    if (body.startsWith('-')) return '−¥${body.substring(1)}';
    if (body.startsWith('+')) return '+¥${body.substring(1)}';
    return '¥$body';
  }

  // ---------------------------------------------------------------- budgets
  Widget _buildBudgets(AppState state) {
    final shared = state.areBudgetsShared;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(22, 12, 22, 6),
          child: Row(
            children: [
              Icon(
                shared ? Icons.groups_rounded : Icons.flag_outlined,
                size: 14,
                color: shared ? AppColors.primaryDeep : AppColors.ink3,
              ),
              const SizedBox(width: 5),
              Text(
                shared ? '家庭共同目标 · 全家人共享同步' : '我的目标 · 仅本机',
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w500,
                  color: shared ? AppColors.primaryDeep : AppColors.ink3,
                ),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 0, 18, 0),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: _BudgetCard(
                  title: state.isYearView
                      ? '月度预算 · ${state.month.month}月'
                      : '月度预算',
                  targetCents: state.monthBudgetCents,
                  spentCents: state.summary.expenseCents,
                  periodLabel: '本月',
                  onTap: () => _editBudget(state, isYearly: false),
                ),
              ),
              const SizedBox(width: 11),
              Expanded(
                child: _BudgetCard(
                  title: '年度预算',
                  targetCents: state.yearBudgetCents,
                  spentCents: state.yearExpenseCents,
                  periodLabel: '${state.month.year} 年',
                  onTap: () => _editBudget(state, isYearly: true),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Future<void> _editBudget(AppState state, {required bool isYearly}) async {
    final month = state.month;
    final shared = state.areBudgetsShared;
    final result = await showBudgetDialog(
      context,
      title: isYearly
          ? '${month.year} 年年度预算'
          : '${month.year} 年 ${month.month} 月预算',
      subtitle: isYearly
          ? '设置本年度在「${state.activeLedger?.name ?? '当前账本'}」的支出目标，按全年累计支出计算。'
              '${shared ? '这是家庭共享目标，保存后所有家庭成员会同步看到。' : ''}'
          : '设置本月在「${state.activeLedger?.name ?? '当前账本'}」的支出目标，按本月支出计算。'
              '${shared ? '这是家庭共享目标，保存后所有家庭成员会同步看到。' : ''}',
      initialCents: isYearly ? state.yearBudgetCents : state.monthBudgetCents,
    );
    if (result == null || !mounted) return;
    try {
      if (isYearly) {
        await state.setYearBudget(result.clear ? null : result.cents);
      } else {
        await state.setMonthBudget(result.clear ? null : result.cents);
      }
      if (!mounted) return;
      _showSnack(
        result.clear
            ? (shared ? '已清除预算设置，并同步给家庭成员' : '已清除预算设置')
            : (shared ? '预算已保存，并同步给家庭成员' : '预算已保存'),
      );
    } catch (e) {
      if (!mounted) return;
      _showSnack('保存失败：$e');
    }
  }

  // ------------------------------------------------------------ empty state
  Widget _buildEmpty(AppState state) {
    final filtered = state.homeAllEntries.isNotEmpty;
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 8, 18, 0),
      child: GlassCard(
        radius: 24,
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 28),
        child: Column(
          children: [
            Icon(
              filtered ? Icons.search_off_rounded : Icons.receipt_long_outlined,
              size: 32,
              color: AppColors.ink3,
            ),
            const SizedBox(height: 10),
            Text(
              filtered
                  ? '没有符合筛选条件的账单'
                  : (state.isYearView
                        ? '${state.month.year} 年还没有记账，点下方 ＋ 记第一笔'
                        : '还没有记账，点下方 ＋ 记第一笔'),
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 13.5, color: AppColors.ink2),
            ),
            if (!filtered && state.ledgers.isEmpty) ...[
              const SizedBox(height: 6),
              const Text(
                '也可以点上方标题创建账本',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 12, color: AppColors.ink3),
              ),
            ],
          ],
        ),
      ),
    );
  }

  // ------------------------------------------------------------ day groups
  List<_DayGroup> _groupByDay(List<LedgerEntry> entries) {
    final map = <int, List<LedgerEntry>>{};
    for (final e in entries) {
      final dt = DateTime.fromMillisecondsSinceEpoch(e.occurredAt);
      final key = DateTime(dt.year, dt.month, dt.day).millisecondsSinceEpoch;
      map.putIfAbsent(key, () => []).add(e);
    }
    final keys = map.keys.toList()..sort((a, b) => b.compareTo(a));
    final groups = <_DayGroup>[];
    for (final key in keys) {
      final List<LedgerEntry> dayEntries = map[key]!;
      dayEntries.sort(
        (LedgerEntry a, LedgerEntry b) => b.occurredAt.compareTo(a.occurredAt),
      );
      groups.add(
        _DayGroup(
          day: DateTime.fromMillisecondsSinceEpoch(key),
          entries: dayEntries,
        ),
      );
    }
    return groups;
  }

  Widget _buildDayGroup(_DayGroup group, AppState state) {
    final isFamily = state.isFamilyLedger;
    var dayExpense = 0;
    for (final e in group.entries) {
      if (e.type == EntryType.expense) dayExpense += e.amountCents;
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 0, 18, 10),
      child: GlassCard(
        radius: 22,
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 4),
        child: Column(
          children: [
            Row(
              children: [
                Text(
                  _formatDate(group.day),
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: AppColors.ink,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
                const SizedBox(width: 3),
                const Icon(
                  Icons.keyboard_arrow_down_rounded,
                  size: 17,
                  color: AppColors.ink3,
                ),
                const Spacer(),
                Text(
                  '支 ¥${formatCents(dayExpense)}',
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: AppColors.expense,
                    letterSpacing: -0.02,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 2),
            for (var i = 0; i < group.entries.length; i++) ...[
              if (i > 0) const Divider(height: 1, indent: 52),
              _EntryTile(
                entry: group.entries[i],
                isFamily: isFamily,
                isMe: group.entries[i].payerId == state.userId,
                onTap: () => _showEntryActions(state, group.entries[i]),
              ),
            ],
          ],
        ),
      ),
    );
  }

  String _formatDate(DateTime day) {
    final m = day.month.toString().padLeft(2, '0');
    final d = day.day.toString().padLeft(2, '0');
    return '${day.year}-$m-$d';
  }

  // ----------------------------------------------------------- pull refresh
  Future<void> _refresh(AppState state) async {
    final filter = state.categoryFilter;
    final query = state.search;
    await state.syncNow();
    if (!mounted) return;
    // 本地模式没有云端同步，用 setMonth 重新载入当月数据。
    await state.setMonth(state.month);
    if (filter != null) await state.setCategoryFilter(filter);
    if (query.isNotEmpty) await state.setSearch(query);
  }

  // ---------------------------------------------------------------- sheets
  Future<T?> _showSheet<T>(WidgetBuilder builder) {
    return showModalBottomSheet<T>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      barrierColor: const Color(0x331D1D1F),
      builder: (sheetContext) {
        return Padding(
          padding: EdgeInsets.only(
            bottom: MediaQuery.viewInsetsOf(sheetContext).bottom,
          ),
          child: Material(
            color: const Color(0xFFFBF6EF),
            borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
            clipBehavior: Clip.antiAlias,
            child: SafeArea(top: false, child: Builder(builder: builder)),
          ),
        );
      },
    );
  }

  Future<void> _showLedgerSheet(AppState state) async {
    await _showSheet<void>((sheetContext) {
      return ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(sheetContext).height * 0.72,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const _SheetGrabber(),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 10, 12, 4),
              child: Row(
                children: [
                  const Expanded(
                    child: Text(
                      '切换账本',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: AppColors.ink,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: '关闭',
                    icon: const Icon(
                      Icons.close_rounded,
                      size: 20,
                      color: AppColors.ink2,
                    ),
                    onPressed: () => Navigator.of(sheetContext).pop(),
                  ),
                ],
              ),
            ),
            Flexible(
              child: state.ledgers.isEmpty
                  ? const Padding(
                      padding: EdgeInsets.all(24),
                      child: Text(
                        '还没有账本',
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 13, color: AppColors.ink2),
                      ),
                    )
                  : ListView(
                      shrinkWrap: true,
                      padding: const EdgeInsets.fromLTRB(12, 0, 12, 4),
                      children: [
                        for (final ledger in state.ledgers)
                          _LedgerTile(
                            ledger: ledger,
                            selected: ledger.id == state.activeLedger?.id,
                            canDelete: state.canDeleteLedger(ledger),
                            onDelete: state.canDeleteLedger(ledger)
                                ? () async {
                                    Navigator.of(sheetContext).pop();
                                    final deleted = await confirmAndDeleteLedger(
                                      context,
                                      state,
                                      ledger,
                                    );
                                    if (deleted && mounted) {
                                      _resetSearchUI();
                                      _refresh(state);
                                    }
                                  }
                                : null,
                            onTap: () {
                              Navigator.of(sheetContext).pop();
                              // 切换账本时 AppState 会清空搜索条件，这里同步收起搜索行。
                              _resetSearchUI();
                              state.setActiveLedger(ledger.id);
                            },
                          ),
                      ],
                    ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 6, 18, 14),
              child: Row(
                children: [
                  Expanded(
                    child: _CreateLedgerButton(
                      label: '＋ 个人账本',
                      onTap: () {
                        Navigator.of(sheetContext).pop();
                        _createPersonalLedger(state);
                      },
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _CreateLedgerButton(
                      label: '＋ 家庭账本',
                      onTap: () {
                        Navigator.of(sheetContext).pop();
                        _showCreateFamilyDialog(state);
                      },
                    ),
                  ),
                ],
              ),
              ),
          ],
        ),
      );
    });
  }

  Future<void> _showFamilySheet(AppState state) async {
    await _showSheet<void>((sheetContext) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const _SheetGrabber(),
          const Padding(
            padding: EdgeInsets.fromLTRB(20, 10, 20, 6),
            child: Text(
              '家庭账本',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: AppColors.ink,
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: _SheetAction(
              icon: Icons.group_add_outlined,
              label: '加入家庭账本',
              onTap: () {
                Navigator.of(sheetContext).pop();
                _showJoinFamilyDialog(state);
              },
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: _SheetAction(
              icon: Icons.home_outlined,
              label: '创建家庭账本',
              onTap: () {
                Navigator.of(sheetContext).pop();
                _showCreateFamilyDialog(state);
              },
            ),
          ),
          const SizedBox(height: 8),
        ],
      );
    });
  }

  Future<void> _showCreateFamilyDialog(AppState state) async {
    final name = await showDialog<String>(
      context: context,
      builder: (_) => const _TextPromptDialog(
        title: '新建家庭账本',
        message: '创建一个家庭账本，之后可以邀请家人一起记账。',
        hintText: '例如：我们的小家',
        confirmLabel: '创建',
      ),
    );
    final trimmed = name?.trim() ?? '';
    if (trimmed.isEmpty) return;
    try {
      await state.createFamily(trimmed);
      if (!mounted) return;
      _resetSearchUI();
      _showSnack('已创建家庭账本「$trimmed」');
    } catch (e) {
      if (!mounted) return;
      _showSnack(_friendlyError(e));
    }
  }

  Future<void> _createPersonalLedger(AppState state) async {
    final name = await showDialog<String>(
      context: context,
      builder: (_) => const _TextPromptDialog(
        title: '新建个人账本',
        message: '个人账本只保存在这台设备上，只有自己可见。',
        hintText: '例如：旅行基金',
        confirmLabel: '创建',
      ),
    );
    final trimmed = name?.trim() ?? '';
    if (trimmed.isEmpty) return;
    try {
      await state.createPersonal(trimmed);
      if (!mounted) return;
      _resetSearchUI();
      _showSnack('已创建个人账本「$trimmed」');
    } catch (e) {
      if (!mounted) return;
      _showSnack(_friendlyError(e));
    }
  }

  /// 切换 / 加入账本后 AppState 会清空搜索与分类筛选，这里把本地搜索框也复位。
  void _resetSearchUI() {
    _searchController.clear();
    if (_searchOpen && mounted) {
      setState(() => _searchOpen = false);
    }
  }

  Future<void> _showJoinFamilyDialog(AppState state) async {
    final code = await showDialog<String>(
      context: context,
      builder: (_) => const _TextPromptDialog(
        title: '加入家庭账本',
        message: '输入家人分享的 6 位邀请码。加入后，账本会出现在你的账本列表里。',
        hintText: '6 位邀请码',
        confirmLabel: '加入',
        maxLength: 6,
        textCapitalization: TextCapitalization.characters,
      ),
    );
    if (code == null || code.trim().isEmpty) return;
    try {
      await state.joinFamilyWithCode(code.trim());
      if (!mounted) return;
      _resetSearchUI();
      _showSnack('已加入家庭账本');
    } catch (e) {
      if (!mounted) return;
      _showSnack(_friendlyError(e));
    }
  }

  String _friendlyError(Object error) {
    var text = error.toString();
    if (text.startsWith('Bad state: ')) {
      text = text.substring('Bad state: '.length);
    } else if (text.startsWith('Exception: ')) {
      text = text.substring('Exception: '.length);
    }
    return text;
  }

  // -------------------------------------------------------- entry actions
  Future<void> _showEntryActions(AppState state, LedgerEntry entry) async {
    final canEdit = state.canEditEntry(entry);
    final isIncome = entry.type == EntryType.income;
    final amountText =
        '${isIncome ? '+' : '−'}¥${formatCents(entry.amountCents)}';
    final when = DateTime.fromMillisecondsSinceEpoch(entry.occurredAt);
    final note = entry.note.trim();

    await _showSheet<void>((sheetContext) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(18, 0, 18, 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const _SheetGrabber(),
            const SizedBox(height: 10),
            Row(
              children: [
                CategoryIcon(category: entry.category, size: 42, iconSize: 20),
                const SizedBox(width: 11),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        categoryLabel(entry.category),
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                          color: AppColors.ink,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${_formatDate(when)} · ${note.isEmpty ? '无备注' : note}',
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
                const SizedBox(width: 8),
                Text(
                  amountText,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: isIncome ? AppColors.income : AppColors.expense,
                    letterSpacing: -0.02,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            const Divider(height: 1),
            if (canEdit) ...[
              _SheetAction(
                icon: Icons.edit_outlined,
                label: '编辑',
                onTap: () {
                  Navigator.of(sheetContext).pop();
                  Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => AddEntryPage(entry: entry),
                    ),
                  );
                },
              ),
              _SheetAction(
                icon: Icons.delete_outline_rounded,
                label: '删除',
                color: AppColors.expense,
                onTap: () {
                  Navigator.of(sheetContext).pop();
                  _deleteEntry(state, entry);
                },
              ),
            ] else
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 16),
                child: Text(
                  '仅记账人或账主可以编辑、删除这条记录',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 12, color: AppColors.ink3),
                ),
              ),
          ],
        ),
      );
    });
  }

  Future<void> _deleteEntry(AppState state, LedgerEntry entry) async {
    try {
      await state.deleteEntry(entry);
    } catch (_) {
      if (!mounted) return;
      _showSnack('删除失败，请稍后再试');
      return;
    }
    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(
      SnackBar(
        content: const Text('已删除这笔记录'),
        duration: const Duration(seconds: 5),
        action: SnackBarAction(
          label: '撤销',
          textColor: AppColors.primaryLight,
          onPressed: () => state.restoreEntry(entry),
        ),
      ),
    );
  }

  void _showSnack(String message) {
    final messenger = ScaffoldMessenger.maybeOf(context);
    if (messenger == null) return;
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }
}

// ---------------------------------------------------------------------------
// Private widgets
// ---------------------------------------------------------------------------

class _Avatar extends StatelessWidget {
  const _Avatar({this.base64});

  /// Base64 avatar of the signed-in user; null falls back to the gradient initial.
  final String? base64;

  @override
  Widget build(BuildContext context) {
    final provider = avatarImageProvider(base64);
    if (provider != null) {
      return Container(
        width: 42,
        height: 42,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(color: const Color(0xCCFFFFFF), width: 2),
          boxShadow: const [
            BoxShadow(
              color: Color(0x2216A6A3),
              blurRadius: 12,
              offset: Offset(0, 5),
            ),
          ],
        ),
        child: ClipOval(
          child: Image(
            image: provider,
            width: 38,
            height: 38,
            fit: BoxFit.cover,
            gaplessPlayback: true,
            errorBuilder: (_, __, ___) => const _AvatarFallback(),
          ),
        ),
      );
    }
    return const _AvatarFallback();
  }
}

class _AvatarFallback extends StatelessWidget {
  const _AvatarFallback();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 42,
      height: 42,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [AppColors.primaryLight, AppColors.primary],
        ),
        border: Border.all(color: const Color(0xCCFFFFFF), width: 2),
        boxShadow: const [
          BoxShadow(
            color: Color(0x2216A6A3),
            blurRadius: 12,
            offset: Offset(0, 5),
          ),
        ],
      ),
      child: const Icon(Icons.person, size: 23, color: Colors.white),
    );
  }
}

class _MonthChevron extends StatelessWidget {
  const _MonthChevron({
    required this.icon,
    required this.tooltip,
    required this.onTap,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: const Color(0x66FFFFFF),
        shape: const CircleBorder(side: BorderSide(color: AppColors.glassLine)),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: SizedBox(
            width: 34,
            height: 34,
            child: Icon(icon, size: 20, color: const Color(0xFF31291F)),
          ),
        ),
      ),
    );
  }
}

class _SummaryFoot extends StatelessWidget {
  const _SummaryFoot({
    required this.dotColor,
    required this.label,
    required this.amount,
    this.amountColor = AppColors.ink,
  });

  final Color dotColor;
  final String label;
  final String amount;
  final Color amountColor;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Container(
          width: 7,
          height: 7,
          decoration: BoxDecoration(color: dotColor, shape: BoxShape.circle),
        ),
        const SizedBox(width: 5),
        Text(
          label,
          style: const TextStyle(fontSize: 12, color: AppColors.ink2),
        ),
        const SizedBox(width: 4),
        Flexible(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              amount,
              maxLines: 1,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: amountColor,
                letterSpacing: -0.02,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _BudgetCard extends StatelessWidget {
  const _BudgetCard({
    required this.title,
    required this.targetCents,
    required this.spentCents,
    required this.periodLabel,
    required this.onTap,
  });

  final String title;
  final int? targetCents;
  final int spentCents;
  final String periodLabel;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final target = targetCents;
    final hasTarget = target != null && target > 0;
    var progress = 0.0;
    var over = false;
    var remaining = 0;
    String hint;
    if (!hasTarget) {
      hint = '点击卡片设置预算';
    } else {
      progress = spentCents / target;
      over = spentCents > target;
      remaining = target - spentCents;
      hint = over
          ? '已超出 ¥${formatCents(-remaining)}'
          : '剩余 ¥${formatCents(remaining)}';
    }
    final barColor = over ? AppColors.expense : AppColors.primary;
    return GlassCard(
      radius: 22,
      padding: const EdgeInsets.fromLTRB(15, 14, 15, 14),
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                    color: AppColors.ink2,
                  ),
                ),
              ),
              Icon(
                Icons.edit_rounded,
                size: 13,
                color: hasTarget ? AppColors.ink3 : AppColors.ink3,
              ),
            ],
          ),
          const SizedBox(height: 6),
          if (!hasTarget)
            const Text(
              '未设置',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w700,
                color: AppColors.ink,
              ),
            )
          else
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                '¥${formatCents(spentCents)}',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                  color: over ? AppColors.expense : AppColors.ink,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
          if (hasTarget) ...[
            const SizedBox(height: 1),
            Text(
              '/ ¥${formatCents(target)}  ·  ${(progress * 100).round()}%',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 10.5,
                color: AppColors.ink3,
                fontFeatures: [FontFeature.tabularFigures()],
              ),
            ),
          ],
          const SizedBox(height: 3),
          Text(
            hint,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 11,
              color: over ? AppColors.expense : AppColors.ink3,
            ),
          ),
          const SizedBox(height: 12),
          ClipRRect(
            borderRadius: BorderRadius.circular(2),
            child: SizedBox(
            height: 4,
              child: Stack(
                children: [
                  Container(color: const Color(0x14463728)),
                  FractionallySizedBox(
                    widthFactor: (progress.clamp(0.0, 1.0)).toDouble(),
                    child: Container(color: barColor),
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

class _DayGroup {
  _DayGroup({required this.day, required this.entries});

  final DateTime day;
  final List<LedgerEntry> entries;
}

class _EntryTile extends StatelessWidget {
  const _EntryTile({
    required this.entry,
    required this.isFamily,
    required this.isMe,
    required this.onTap,
  });

  final LedgerEntry entry;
  final bool isFamily;
  final bool isMe;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final isIncome = entry.type == EntryType.income;
    final amountText =
        '${isIncome ? '+' : '−'}¥${formatCents(entry.amountCents)}';
    final when = DateTime.fromMillisecondsSinceEpoch(entry.occurredAt);
    final time =
        '${when.hour.toString().padLeft(2, '0')}:${when.minute.toString().padLeft(2, '0')}';
    final note = entry.note.trim();

    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        onLongPress: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 10),
          child: Row(
            children: [
              CategoryIcon(category: entry.category, size: 40, iconSize: 19),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      categoryLabel(entry.category),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w600,
                        color: AppColors.ink,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Row(
                      children: [
                        Text(
                          time,
                          style: const TextStyle(
                            fontSize: 11.5,
                            color: AppColors.ink3,
                            fontFeatures: [FontFeature.tabularFigures()],
                          ),
                        ),
                        if (note.isNotEmpty) ...[
                          const Text(
                            ' · ',
                            style: TextStyle(
                              fontSize: 11.5,
                              color: AppColors.ink3,
                            ),
                          ),
                          Flexible(
                            child: Text(
                              note,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 11.5,
                                color: AppColors.ink3,
                              ),
                            ),
                          ),
                        ],
                        if (isFamily) ...[
                          const SizedBox(width: 6),
                          _PayerPill(
                            name: entry.payerName.isEmpty
                                ? '成员'
                                : entry.payerName,
                            isMe: isMe,
                          ),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Text(
                amountText,
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: isIncome ? AppColors.income : AppColors.expense,
                  letterSpacing: -0.02,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PayerPill extends StatelessWidget {
  const _PayerPill({required this.name, required this.isMe});

  final String name;
  final bool isMe;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
      decoration: BoxDecoration(
        color: isMe
            ? AppColors.primary.withValues(alpha: 0.10)
            : const Color(0xFFFFE7D2),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        name,
        style: TextStyle(
          fontSize: 10.5,
          height: 1.2,
          fontWeight: FontWeight.w500,
          color: isMe ? AppColors.primaryDeep : AppColors.warmInk,
        ),
      ),
    );
  }
}

class _SheetGrabber extends StatelessWidget {
  const _SheetGrabber();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Container(
        margin: const EdgeInsets.only(top: 10, bottom: 2),
        width: 40,
        height: 4,
        decoration: BoxDecoration(
          color: const Color(0x2E463728),
          borderRadius: BorderRadius.circular(2),
        ),
      ),
    );
  }
}

class _SheetAction extends StatelessWidget {
  const _SheetAction({
    required this.icon,
    required this.label,
    required this.onTap,
    this.color = AppColors.ink,
    this.subtitle,
    this.trailing,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final Color color;
  final String? subtitle;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
        child: Row(
          children: [
            Icon(icon, size: 20, color: color),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    label,
                    style: TextStyle(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w500,
                      color: color,
                    ),
                  ),
                  if (subtitle != null) ...[
                    const SizedBox(height: 2),
                    Text(
                      subtitle!,
                      style: const TextStyle(
                        fontSize: 11.5,
                        color: AppColors.ink3,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            if (trailing != null) trailing!,
          ],
        ),
      ),
    );
  }
}

class _LedgerTile extends StatelessWidget {
  const _LedgerTile({
    required this.ledger,
    required this.selected,
    required this.onTap,
    this.canDelete = false,
    this.onDelete,
  });

  final Ledger ledger;
  final bool selected;
  final VoidCallback onTap;
  final bool canDelete;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    final color = ledger.isFamily ? AppColors.primaryDeep : AppColors.warmInk;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Material(
        color: selected
            ? AppColors.primary.withValues(alpha: 0.10)
            : Colors.transparent,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
            child: Row(
              children: [
                Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: 0.14),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    ledger.isFamily
                        ? Icons.group_outlined
                        : Icons.account_balance_wallet_outlined,
                    size: 18,
                    color: color,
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
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: AppColors.ink,
                        ),
                      ),
                      const SizedBox(height: 1),
                      Text(
                        ledger.isFamily ? '家庭账本' : '个人账本',
                        style: const TextStyle(
                          fontSize: 11.5,
                          color: AppColors.ink3,
                        ),
                      ),
                    ],
                  ),
                ),
                if (selected)
                  const Icon(
                    Icons.check_circle_rounded,
                    size: 20,
                    color: AppColors.primary,
                  ),
                if (canDelete && onDelete != null) ...[
                  const SizedBox(width: 4),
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
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _CreateLedgerButton extends StatelessWidget {
  const _CreateLedgerButton({required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.primary.withValues(alpha: 0.12),
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 13),
          child: Center(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: AppColors.primaryDeep,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 取名 / 邀请码共用的简单输入对话框。
class _TextPromptDialog extends StatefulWidget {
  const _TextPromptDialog({
    required this.title,
    required this.hintText,
    required this.confirmLabel,
    this.message,
    this.maxLength,
    this.textCapitalization = TextCapitalization.none,
  });

  final String title;
  final String? message;
  final String hintText;
  final String confirmLabel;
  final int? maxLength;
  final TextCapitalization textCapitalization;

  @override
  State<_TextPromptDialog> createState() => _TextPromptDialogState();
}

class _TextPromptDialogState extends State<_TextPromptDialog> {
  final TextEditingController _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final value = _controller.text.trim();
    if (value.isEmpty) return;
    Navigator.of(context).pop(value);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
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
          if (widget.message != null) ...[
            Text(
              widget.message!,
              style: const TextStyle(
                fontSize: 12.5,
                color: AppColors.ink2,
                height: 1.5,
              ),
            ),
            const SizedBox(height: 12),
          ],
          TextField(
            controller: _controller,
            autofocus: true,
            maxLength: widget.maxLength,
            textCapitalization: widget.textCapitalization,
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _submit(),
            decoration: InputDecoration(
              hintText: widget.hintText,
              counterText: widget.maxLength == null ? null : '',
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        FilledButton(onPressed: _submit, child: Text(widget.confirmLabel)),
      ],
    );
  }
}

/// 首页收支总览里的简易趋势线：按天汇总支出的折线 + 渐变填充。
class _SparklinePainter extends CustomPainter {
  const _SparklinePainter({required this.values});

  final List<double> values;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0 || size.height <= 0) return;

    var maxValue = 0.0;
    for (final v in values) {
      if (v > maxValue) maxValue = v;
    }

    final linePaint = Paint()
      ..color = AppColors.primary
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.2
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    // 没有支出数据时画一条淡色平线，保持卡片视觉完整。
    if (maxValue <= 0) {
      final y = size.height - 6;
      final flat = Path()
        ..moveTo(0, y)
        ..lineTo(size.width, y);
      canvas.drawPath(
        flat,
        linePaint..color = AppColors.primary.withValues(alpha: 0.35),
      );
      return;
    }

    const top = 4.0;
    final bottom = size.height - 4;
    final usable = bottom - top;
    final step = values.length > 1 ? size.width / (values.length - 1) : 0.0;
    final points = <Offset>[];
    for (var i = 0; i < values.length; i++) {
      final x = values.length > 1 ? step * i : size.width / 2;
      final y = bottom - usable * (values[i] / maxValue);
      points.add(Offset(x, y));
    }

    final line = Path()..moveTo(points.first.dx, points.first.dy);
    for (var i = 1; i < points.length; i++) {
      final prev = points[i - 1];
      final cur = points[i];
      final midX = (prev.dx + cur.dx) / 2;
      line.cubicTo(midX, prev.dy, midX, cur.dy, cur.dx, cur.dy);
    }

    final fill = Path.from(line)
      ..lineTo(size.width, size.height)
      ..lineTo(0, size.height)
      ..close();
    final fillPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          AppColors.primary.withValues(alpha: 0.20),
          AppColors.primary.withValues(alpha: 0.0),
        ],
      ).createShader(Rect.fromLTWH(0, 0, size.width, size.height));
    canvas.drawPath(fill, fillPaint);
    canvas.drawPath(line, linePaint);
  }

  @override
  bool shouldRepaint(covariant _SparklinePainter oldDelegate) {
    if (oldDelegate.values.length != values.length) return true;
    for (var i = 0; i < values.length; i++) {
      if (oldDelegate.values[i] != values[i]) return true;
    }
    return false;
  }
}
