import 'dart:async';

import 'package:flutter/material.dart';
import 'package:ledger_core/ledger_core.dart';

import '../../state/app_state.dart';
import '../../theme/app_theme.dart';
import '../widgets/category_icon.dart';
import 'add_entry_page.dart';

/// 收支日历：按月展示每天的收入与支出，并在下方列出选中日期的账单明细。
///
/// 页面使用自己的月份游标，不会修改首页 / 统计页当前选中的月份。
class CalendarPage extends StatefulWidget {
  const CalendarPage({super.key});

  @override
  State<CalendarPage> createState() => _CalendarPageState();
}

class _CalendarPageState extends State<CalendarPage> {
  late MonthRange _month;

  /// 当前选中的日期（本地时间零点）。加载完成前为 null。
  DateTime? _selectedDay;

  List<LedgerEntry> _monthEntries = const [];
  bool _loading = false;

  /// 当前数据所属的账本 id；用来感知账本切换。
  String? _ledgerId;

  /// 只接受最近一次请求的结果，避免快速切换月份 / 账本时旧结果覆盖新结果。
  int _loadToken = 0;

  @override
  void initState() {
    super.initState();
    _month = AppScope.read(context).month;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final ledgerId = AppScope.of(context).activeLedger?.id;
    if (ledgerId == _ledgerId) return;

    // 首次进入或切换了账本：清空上一个账本的数据与选中日期。
    _ledgerId = ledgerId;
    _selectedDay = null;
    _monthEntries = const [];
    if (ledgerId == null) {
      _loadToken++;
      _loading = false;
      return;
    }
    // 这里不调用 setState：didChangeDependencies 之后紧接着就会 build。
    _loading = true;
    unawaited(_fetchMonth(ledgerId, _month, markLoading: false));
  }

  // ------------------------------------------------------------------ data

  Future<void> _fetchMonth(
    String ledgerId,
    MonthRange month, {
    bool markLoading = true,
  }) async {
    final token = ++_loadToken;
    final store = AppScope.read(context).store;
    if (markLoading) {
      setState(() => _loading = true);
    }

    List<LedgerEntry> entries;
    try {
      entries = await store.entriesForLedger(
        ledgerId,
        fromMs: month.fromMs,
        toMs: month.toMs,
      );
    } catch (_) {
      if (!mounted || token != _loadToken) return;
      setState(() {
        _loading = false;
        _selectedDay ??= _defaultSelectedDay(_month, _monthEntries);
      });
      _showSnack('账单加载失败，请稍后重试');
      return;
    }
    if (!mounted || token != _loadToken) return;
    // 请求返回时账本或月份可能已经变了，丢弃过期结果。
    if (ledgerId != _ledgerId) return;
    if (month.year != _month.year || month.month != _month.month) return;

    setState(() {
      _monthEntries = entries;
      _loading = false;
      final selected = _selectedDay;
      if (selected == null ||
          selected.year != _month.year ||
          selected.month != _month.month) {
        _selectedDay = _defaultSelectedDay(_month, entries);
      }
    });
  }

  void _changeMonth(MonthRange target) {
    if (target.year == _month.year && target.month == _month.month) return;
    final ledgerId = _ledgerId;
    setState(() {
      _month = target;
      _selectedDay = null;
      _monthEntries = const [];
      _loading = ledgerId != null;
    });
    if (ledgerId != null) {
      unawaited(_fetchMonth(ledgerId, target, markLoading: false));
    }
  }

  void _goToToday() {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final target = MonthRange(now.year, now.month);
    if (target.year == _month.year && target.month == _month.month) {
      setState(() => _selectedDay = today);
      return;
    }
    final ledgerId = _ledgerId;
    setState(() {
      _month = target;
      _selectedDay = today;
      _monthEntries = const [];
      _loading = ledgerId != null;
    });
    if (ledgerId != null) {
      unawaited(_fetchMonth(ledgerId, target, markLoading: false));
    }
  }

  void _selectDay(DateTime day) {
    setState(() => _selectedDay = day);
  }

  /// 未手动选日期时的默认选中日：今天是本月就选今天；否则选本月最早有
  /// 账单的那一天；再没有就选 1 号。
  DateTime _defaultSelectedDay(MonthRange month, List<LedgerEntry> entries) {
    final now = DateTime.now();
    if (now.year == month.year && now.month == month.month) {
      return DateTime(now.year, now.month, now.day);
    }
    int? firstDay;
    for (final e in entries) {
      final d = DateTime.fromMillisecondsSinceEpoch(e.occurredAt);
      if (d.year != month.year || d.month != month.month) continue;
      if (firstDay == null || d.day < firstDay) firstDay = d.day;
    }
    return DateTime(month.year, month.month, firstDay ?? 1);
  }

  Future<void> _openEntry(LedgerEntry entry) async {
    final state = AppScope.read(context);
    if (!state.canEditEntry(entry)) {
      _showSnack('仅记账人或账主可以编辑');
      return;
    }
    await Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => AddEntryPage(entry: entry)),
    );
    if (!mounted) return;
    final ledgerId = _ledgerId;
    if (ledgerId == null) return;
    // 编辑页可能改金额、分类、日期，回来后重新读取当前显示月份。
    await _fetchMonth(ledgerId, _month);
  }

  void _showSnack(String message) {
    final messenger = ScaffoldMessenger.maybeOf(context);
    if (messenger == null) return;
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  // ----------------------------------------------------------------- build

  /// 按本地日期把本月账单分组；每天内的账单按时间从晚到早排列。
  Map<int, List<LedgerEntry>> _entriesByDay() {
    final map = <int, List<LedgerEntry>>{};
    for (final e in _monthEntries) {
      final d = DateTime.fromMillisecondsSinceEpoch(e.occurredAt);
      if (d.year != _month.year || d.month != _month.month) continue;
      map.putIfAbsent(d.day, () => <LedgerEntry>[]).add(e);
    }
    for (final list in map.values) {
      list.sort((a, b) {
        final byTime = b.occurredAt.compareTo(a.occurredAt);
        return byTime != 0 ? byTime : b.createdAt.compareTo(a.createdAt);
      });
    }
    return map;
  }

  /// 周日开头的月历格子：前后不足一周的位置用 null 补齐。
  List<List<DateTime?>> _buildWeeks() {
    final first = DateTime(_month.year, _month.month, 1);
    final leading = first.weekday % 7; // 周日=0，周一=1，…，周六=6
    final daysInMonth = DateTime(_month.year, _month.month + 1, 0).day;
    final cellCount = ((leading + daysInMonth + 6) ~/ 7) * 7;
    final weeks = <List<DateTime?>>[];
    var week = <DateTime?>[];
    for (var i = 0; i < cellCount; i++) {
      final day = i - leading + 1;
      week.add(
        day >= 1 && day <= daysInMonth
            ? DateTime(_month.year, _month.month, day)
            : null,
      );
      if (week.length == 7) {
        weeks.add(week);
        week = <DateTime?>[];
      }
    }
    return weeks;
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final ledger = state.activeLedger;
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);

    final byDay = ledger == null ? const <int, List<LedgerEntry>>{} : _entriesByDay();
    final daySummaries = <int, PeriodSummary>{
      for (final item in byDay.entries) item.key: summarize(item.value),
    };
    final selectedDay =
        ledger == null ? null : (_selectedDay ?? _defaultSelectedDay(_month, _monthEntries));
    final selectedEntries = selectedDay == null
        ? const <LedgerEntry>[]
        : (byDay[selectedDay.day] ?? const <LedgerEntry>[]);
    final showingCurrentMonth = _month.year == today.year && _month.month == today.month;

    return Scaffold(
      backgroundColor: const Color(0xFFF3E9DF),
      body: AppBackground(
        child: SafeArea(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(18, 10, 18, 40),
            children: [
              _buildTopBar(context, ledger),
              const SizedBox(height: 12),
              if (ledger == null)
                _buildNoLedger()
              else ...[
                _buildMonthBar(),
                if (!showingCurrentMonth) ...[
                  const SizedBox(height: 8),
                  Center(
                    child: GlassPill(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                      onTap: _goToToday,
                      child: const Text(
                        '回到本月',
                        style: TextStyle(fontSize: 11.5, color: AppColors.warmInk),
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: 12),
                _MonthSummaryCard(summary: summarize(_monthEntries)),
                const SizedBox(height: 12),
                _buildCalendarCard(daySummaries, today),
                if (!_loading && _monthEntries.isEmpty) ...[
                  const SizedBox(height: 10),
                  const _EmptyMonthHint(),
                ],
                const SizedBox(height: 14),
                if (_loading)
                  const _DetailLoadingCard()
                else
                  _DayDetailCard(
                    day: selectedDay!,
                    entries: selectedEntries,
                    isFamily: ledger.isFamily,
                    userId: state.userId,
                    onEntryTap: _openEntry,
                  ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildTopBar(BuildContext context, Ledger? ledger) {
    return Row(
      children: [
        RoundIconButton(
          icon: Icons.arrow_back,
          tooltip: '返回',
          onTap: () => Navigator.of(context).maybePop(),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                '收支日历',
                style: TextStyle(
                  fontSize: 19,
                  fontWeight: FontWeight.w700,
                  color: AppColors.ink,
                ),
              ),
              const SizedBox(height: 1),
              Text(
                ledger == null ? '还没有可用账本' : '账本：${ledger.name}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 11, color: AppColors.ink3),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildNoLedger() {
    return GlassCard(
      margin: const EdgeInsets.only(top: 24),
      padding: const EdgeInsets.fromLTRB(20, 30, 20, 28),
      child: const Column(
        children: [
          Icon(Icons.menu_book_outlined, size: 36, color: AppColors.ink3),
          SizedBox(height: 10),
          Text(
            '还没有可查看的账本',
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w600,
              color: AppColors.ink,
            ),
          ),
          SizedBox(height: 6),
          Text(
            '请先选择或创建一个账本，再来查看收支日历。',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 12.5, height: 1.55, color: AppColors.ink2),
          ),
        ],
      ),
    );
  }

  Widget _buildMonthBar() {
    return GlassCard(
      radius: 24,
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
      child: Row(
        children: [
          RoundIconButton(
            icon: Icons.chevron_left_rounded,
            tooltip: '上个月',
            size: 36,
            iconSize: 23,
            onTap: () => _changeMonth(_month.previous()),
          ),
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  _month.label,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: AppColors.ink,
                    letterSpacing: -0.2,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
                const SizedBox(height: 1),
                Text(
                  _loading ? '正在加载…' : '仅统计当前账本',
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 10.5, color: AppColors.ink3),
                ),
              ],
            ),
          ),
          RoundIconButton(
            icon: Icons.chevron_right_rounded,
            tooltip: '下个月',
            size: 36,
            iconSize: 23,
            onTap: () => _changeMonth(_month.next()),
          ),
        ],
      ),
    );
  }

  Widget _buildCalendarCard(
    Map<int, PeriodSummary> daySummaries,
    DateTime today,
  ) {
    final weeks = _buildWeeks();
    final selected = _selectedDay;
    return GlassCard(
      radius: 24,
      padding: const EdgeInsets.fromLTRB(8, 12, 8, 12),
      child: Column(
        children: [
          Row(
            children: [
              for (var i = 0; i < 7; i++)
                Expanded(
                  child: Center(
                    child: Text(
                      _weekdayHeaders[i],
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: i == 0 || i == 6
                            ? AppColors.warmInk
                            : AppColors.ink2,
                      ),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 4),
          for (final week in weeks)
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final date in week)
                  Expanded(
                    child: date == null
                        ? const SizedBox(height: 62)
                        : _DayCell(
                            date: date,
                            summary: daySummaries[date.day] ?? PeriodSummary.zero,
                            selected: selected != null && _sameDay(selected, date),
                            today: _sameDay(today, date),
                            onTap: () => _selectDay(date),
                          ),
                  ),
              ],
            ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Private widgets & formatting helpers
// ---------------------------------------------------------------------------

const List<String> _weekdayHeaders = ['日', '一', '二', '三', '四', '五', '六'];

/// DateTime.weekday: 1=Mon … 7=Sun.
String _weekdayLabel(int weekday) {
  const names = ['周一', '周二', '周三', '周四', '周五', '周六', '周日'];
  return names[(weekday - 1).clamp(0, 6)];
}

bool _sameDay(DateTime a, DateTime b) =>
    a.year == b.year && a.month == b.month && a.day == b.day;

String _two(int v) => v.toString().padLeft(2, '0');

/// 带 ¥ 的结余文案：+¥1,234.50 / −¥12.00 / ¥0.00。
String _signedYuan(int cents) {
  final body = formatCents(cents.abs());
  if (cents < 0) return '−¥$body';
  if (cents > 0) return '+¥$body';
  return '¥$body';
}

/// 日历格子里用的紧凑金额（不含 ¥ 和正负号），例如：
/// 58 → "58"，12.5 元 → "12.5"，1234.56 元 → "1.2k"，12500 元 → "12.5k"。
/// 只是格子里的概览，完整到分的金额在下方明细里展示。
String _compactYuan(int cents) {
  final value = cents < 0 ? -cents : cents;
  if (value >= 100000) {
    // ≥ ¥1,000 用 k。≥ ¥100,000 时 k 取整，避免文字过长。
    if (value >= 10000000) {
      return '${(value + 50000) ~/ 100000}k';
    }
    final tenths = (value + 5000) ~/ 10000;
    final whole = tenths ~/ 10;
    final frac = tenths % 10;
    return frac == 0 ? '${whole}k' : '$whole.${frac}k';
  }
  if (value >= 10000) {
    // ¥100 ~ ¥999.99 保留一位小数。
    final tenths = (value + 5) ~/ 10;
    final whole = tenths ~/ 10;
    final frac = tenths % 10;
    if (whole >= 1000) return '1k';
    return frac == 0 ? '$whole' : '$whole.$frac';
  }
  // ¥100 以下保留到分，去掉多余的 0。
  final whole = value ~/ 100;
  final rem = value % 100;
  if (rem == 0) return '$whole';
  if (rem % 10 == 0) return '$whole.${rem ~/ 10}';
  return '$whole.${rem.toString().padLeft(2, '0')}';
}

class _SummaryAmount extends StatelessWidget {
  const _SummaryAmount({
    required this.label,
    required this.value,
    required this.color,
  });

  final String label;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            maxLines: 1,
            style: const TextStyle(fontSize: 11.5, color: AppColors.ink2),
          ),
          const SizedBox(height: 3),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              value,
              maxLines: 1,
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                color: color,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _MonthSummaryCard extends StatelessWidget {
  const _MonthSummaryCard({required this.summary});

  final PeriodSummary summary;

  @override
  Widget build(BuildContext context) {
    final balance = summary.balanceCents;
    return GlassCard(
      radius: 22,
      padding: const EdgeInsets.fromLTRB(6, 12, 6, 12),
      child: Row(
        children: [
          Expanded(
            child: _SummaryAmount(
              label: '本月支出',
              value: '¥${formatCents(summary.expenseCents)}',
              color: AppColors.expense,
            ),
          ),
          const _SummaryDivider(),
          Expanded(
            child: _SummaryAmount(
              label: '本月收入',
              value: '¥${formatCents(summary.incomeCents)}',
              color: AppColors.income,
            ),
          ),
          const _SummaryDivider(),
          Expanded(
            child: _SummaryAmount(
              label: '结余',
              value: _signedYuan(balance),
              color: balance < 0 ? AppColors.expense : AppColors.ink,
            ),
          ),
        ],
      ),
    );
  }
}

class _SummaryDivider extends StatelessWidget {
  const _SummaryDivider();

  @override
  Widget build(BuildContext context) {
    return Container(width: 1, height: 30, color: const Color(0x14463728));
  }
}

class _DayCell extends StatelessWidget {
  const _DayCell({
    required this.date,
    required this.summary,
    required this.selected,
    required this.today,
    required this.onTap,
  });

  final DateTime date;
  final PeriodSummary summary;
  final bool selected;
  final bool today;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final expenseCents = summary.expenseCents;
    final incomeCents = summary.incomeCents;
    String? amountText;
    Color amountColor = AppColors.expense;
    if (expenseCents > 0) {
      amountText = '−¥${_compactYuan(expenseCents)}';
      amountColor = AppColors.expense;
    } else if (incomeCents > 0) {
      amountText = '+¥${_compactYuan(incomeCents)}';
      amountColor = AppColors.income;
    }
    final highlighted = selected || today;
    final dayColor = highlighted ? AppColors.primaryDeep : AppColors.ink;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 1.5, vertical: 2),
      child: Semantics(
        button: true,
        selected: selected,
        label: '${date.month}月${date.day}日${today ? '，今天' : ''}',
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: selected
                ? AppColors.primary.withValues(alpha: 0.16)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(12),
            border: selected
                ? Border.all(color: AppColors.primary, width: 1.4)
                : null,
          ),
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              key: ValueKey(
                'calendar-day-${date.year}-${date.month}-${date.day}',
              ),
              borderRadius: BorderRadius.circular(12),
              onTap: onTap,
              child: SizedBox(
                height: 58,
                child: Stack(
                  children: [
                    Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            '${date.day}',
                            style: TextStyle(
                              fontSize: 14,
                              height: 1.1,
                              fontWeight:
                                  highlighted ? FontWeight.w700 : FontWeight.w600,
                              color: dayColor,
                              fontFeatures: const [FontFeature.tabularFigures()],
                            ),
                          ),
                          const SizedBox(height: 2),
                          SizedBox(
                            height: 13,
                            child: amountText == null
                                ? null
                                : Padding(
                                    padding: const EdgeInsets.symmetric(horizontal: 1),
                                    child: FittedBox(
                                      fit: BoxFit.scaleDown,
                                      child: Text(
                                        amountText,
                                        maxLines: 1,
                                        softWrap: false,
                                        style: TextStyle(
                                          fontSize: 10,
                                          height: 1.1,
                                          fontWeight: FontWeight.w600,
                                          color: amountColor,
                                          fontFeatures: const [
                                            FontFeature.tabularFigures(),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                          ),
                        ],
                      ),
                    ),
                    if (today)
                      Positioned(
                        top: 5,
                        right: 6,
                        child: Container(
                          width: 5,
                          height: 5,
                          decoration: BoxDecoration(
                            color: selected
                                ? AppColors.primaryDeep
                                : AppColors.primary,
                            shape: BoxShape.circle,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _EmptyMonthHint extends StatelessWidget {
  const _EmptyMonthHint();

  @override
  Widget build(BuildContext context) {
    return const GlassCard(
      radius: 20,
      padding: EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      child: Row(
        children: [
          Icon(Icons.event_note_outlined, size: 18, color: AppColors.ink3),
          SizedBox(width: 8),
          Expanded(
            child: Text(
              '这个月还没有账单',
              style: TextStyle(fontSize: 12.5, color: AppColors.ink2),
            ),
          ),
        ],
      ),
    );
  }
}

class _DetailLoadingCard extends StatelessWidget {
  const _DetailLoadingCard();

  @override
  Widget build(BuildContext context) {
    return const GlassCard(
      radius: 24,
      padding: EdgeInsets.symmetric(horizontal: 16, vertical: 26),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(Icons.hourglass_empty_rounded, size: 16, color: AppColors.ink3),
          SizedBox(width: 8),
          Text(
            '正在加载账单…',
            style: TextStyle(fontSize: 12.5, color: AppColors.ink3),
          ),
        ],
      ),
    );
  }
}

class _DayTotal extends StatelessWidget {
  const _DayTotal({
    required this.label,
    required this.amount,
    required this.color,
  });

  final String label;
  final String amount;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 150),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        alignment: Alignment.centerRight,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              label,
              style: const TextStyle(fontSize: 11, color: AppColors.ink3),
            ),
            const SizedBox(width: 4),
            Text(
              amount,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: color,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DayDetailCard extends StatelessWidget {
  const _DayDetailCard({
    required this.day,
    required this.entries,
    required this.isFamily,
    required this.userId,
    required this.onEntryTap,
  });

  final DateTime day;
  final List<LedgerEntry> entries;
  final bool isFamily;
  final String userId;
  final ValueChanged<LedgerEntry> onEntryTap;

  @override
  Widget build(BuildContext context) {
    final summary = summarize(entries);
    return GlassCard(
      radius: 24,
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${day.month}月${day.day}日 ${_weekdayLabel(day.weekday)}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 15.5,
                        fontWeight: FontWeight.w700,
                        color: AppColors.ink,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      '当日明细 · ${entries.length} 笔',
                      style: const TextStyle(fontSize: 11, color: AppColors.ink3),
                    ),
                  ],
                ),
              ),
              if (entries.isNotEmpty) ...[
                const SizedBox(width: 8),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    if (summary.expenseCents > 0)
                      _DayTotal(
                        label: '支出',
                        amount: '−¥${formatCents(summary.expenseCents)}',
                        color: AppColors.expense,
                      ),
                    if (summary.incomeCents > 0)
                      _DayTotal(
                        label: '收入',
                        amount: '+¥${formatCents(summary.incomeCents)}',
                        color: AppColors.income,
                      ),
                  ],
                ),
              ],
            ],
          ),
          if (entries.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 22),
              child: Column(
                children: [
                  Icon(Icons.receipt_long_outlined, size: 28, color: AppColors.ink3),
                  SizedBox(height: 8),
                  Text(
                    '这一天没有账单',
                    style: TextStyle(fontSize: 12.5, color: AppColors.ink3),
                  ),
                ],
              ),
            )
          else ...[
            const SizedBox(height: 8),
            const Divider(height: 1),
            for (var i = 0; i < entries.length; i++) ...[
              if (i > 0) const Divider(height: 1),
              _EntryRow(
                entry: entries[i],
                isFamily: isFamily,
                isMe: entries[i].payerId == userId,
                onTap: () => onEntryTap(entries[i]),
              ),
            ],
            const SizedBox(height: 2),
            const Text(
              '点击账单可编辑 · 仅记账人或账主可操作',
              style: TextStyle(fontSize: 10.5, color: AppColors.ink3),
            ),
            const SizedBox(height: 2),
          ],
        ],
      ),
    );
  }
}

class _PayerTag extends StatelessWidget {
  const _PayerTag({required this.name, required this.isMe});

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
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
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

class _EntryRow extends StatelessWidget {
  const _EntryRow({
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
    final amountText = '${isIncome ? '+' : '−'}¥${formatCents(entry.amountCents)}';
    final when = DateTime.fromMillisecondsSinceEpoch(entry.occurredAt);
    final time = '${_two(when.hour)}:${_two(when.minute)}';
    final note = entry.note.trim();
    final payerName = entry.payerName.trim().isEmpty ? '成员' : entry.payerName.trim();

    return InkWell(
      key: ValueKey('calendar-entry-${entry.id}'),
      borderRadius: BorderRadius.circular(14),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Row(
          children: [
            CategoryIcon(category: entry.category, size: 38, iconSize: 18),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          categoryLabel(entry.category),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            color: AppColors.ink,
                          ),
                        ),
                      ),
                      if (isFamily) ...[
                        const SizedBox(width: 6),
                        Flexible(child: _PayerTag(name: payerName, isMe: isMe)),
                      ],
                    ],
                  ),
                  const SizedBox(height: 2),
                  Row(
                    children: [
                      Text(
                        time,
                        style: const TextStyle(
                          fontSize: 11,
                          color: AppColors.ink3,
                          fontFeatures: [FontFeature.tabularFigures()],
                        ),
                      ),
                      if (note.isNotEmpty) ...[
                        const Text(
                          ' · ',
                          style: TextStyle(fontSize: 11, color: AppColors.ink3),
                        ),
                        Expanded(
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
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 112),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerRight,
                child: Text(
                  amountText,
                  maxLines: 1,
                  style: TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w700,
                    color: isIncome ? AppColors.income : AppColors.expense,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}