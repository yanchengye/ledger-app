import 'dart:async';

import 'package:flutter/material.dart';
import 'package:ledger_core/ledger_core.dart';

import '../../state/app_state.dart';
import '../../theme/app_theme.dart';
import '../widgets/category_icon.dart';
import '../widgets/ledger_actions.dart' show friendlyError;
import 'add_entry_page.dart';

/// 账单明细页可选的时间范围。
enum EntryScope { month, year, all }

/// 账单明细页：按天分组展示当前账本在所选区间内的全部账单，
/// 支持按收支类型、分类和关键词筛选，以及查看、编辑、删除单条记录。
class EntriesPage extends StatefulWidget {
  const EntriesPage({super.key, this.initialScope = EntryScope.month});

  /// 打开页面时默认选中的时间范围。
  final EntryScope initialScope;

  @override
  State<EntriesPage> createState() => _EntriesPageState();
}

class _EntriesPageState extends State<EntriesPage> {
  final TextEditingController _searchController = TextEditingController();
  AppState? _appState;

  late EntryScope _scope;
  EntryType? _typeFilter;
  String? _category;
  bool _searchOpen = false;
  String _searchQuery = '';

  List<LedgerEntry> _entries = const [];
  String? _loadedLedgerId;
  Object? _error;
  bool _loading = false;
  bool _dirty = false;
  Future<void> _activeLoad = Future<void>.value();

  @override
  void initState() {
    super.initState();
    _scope = widget.initialScope;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Subscribes to the AppScope InheritedNotifier. Every AppState
    // notification ends up here, so ledger switches, edits and deletes made
    // elsewhere also refresh the list.
    _appState = AppScope.of(context);
    // Switching ledgers clears the old ledger's rows right away so the
    // previous ledger never flashes under the new ledger's title. The filters
    // are reset inside _load once the new ledger's rows arrive.
    final ledgerId = _appState?.activeLedger?.id;
    if (_loadedLedgerId != null && ledgerId != _loadedLedgerId) {
      _entries = const [];
    }
    unawaited(_reload());
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  // ------------------------------------------------------------------ data

  /// Requests a reload. If a load is already running, the running loop picks
  /// up the newest state once more instead of starting a parallel query.
  Future<void> _reload() {
    if (_loading) {
      _dirty = true;
      return _activeLoad;
    }
    final future = _load();
    _activeLoad = future;
    return future;
  }

  Future<void> _load() async {
    _loading = true;
    _error = null;
    if (mounted) setState(() {});
    try {
      while (mounted) {
        _dirty = false;
        final state = _appState;
        if (state == null) break;
        final ledger = state.activeLedger;
        final ledgerId = ledger?.id;
        final bounds = _timeBounds(state);
        final fetched = ledger == null
            ? const <LedgerEntry>[]
            : await state.store.entriesForLedger(
                ledger.id,
                fromMs: bounds.$1,
                toMs: bounds.$2,
              );
        if (!mounted) return;
        // The app state changed while the query was in flight: fetch again.
        if (_dirty) continue;
        final ledgerChanged = _loadedLedgerId != ledgerId;
        setState(() {
          _entries = fetched;
          _loadedLedgerId = ledgerId;
          _error = null;
          if (ledgerChanged) _resetFilterState();
        });
        if (!_dirty) break;
      }
    } catch (e) {
      if (mounted) {
        setState(() => _error = e);
      }
    } finally {
      _loading = false;
      if (mounted) setState(() {});
    }
  }

  (int?, int?) _timeBounds(AppState state) {
    switch (_scope) {
      case EntryScope.month:
        return (state.month.fromMs, state.month.toMs);
      case EntryScope.year:
        final year = state.month.year;
        return (
          DateTime(year).millisecondsSinceEpoch,
          DateTime(year + 1).millisecondsSinceEpoch,
        );
      case EntryScope.all:
        return (null, null);
    }
  }

  /// Clears the local filters. Must be called from inside setState.
  void _resetFilterState() {
    _typeFilter = null;
    _category = null;
    _searchQuery = '';
    _searchOpen = false;
    _searchController.clear();
  }

  // --------------------------------------------------------------- actions

  void _selectScope(EntryScope scope) {
    if (_scope == scope) return;
    setState(() {
      _scope = scope;
      _entries = const [];
    });
    unawaited(_reload());
  }

  void _selectType(EntryType? type) {
    if (_typeFilter == type) return;
    setState(() => _typeFilter = type);
  }

  void _selectCategory(String? category) {
    if (_category == category) return;
    setState(() => _category = category);
  }

  void _toggleSearch() {
    setState(() {
      _searchOpen = !_searchOpen;
      if (!_searchOpen) {
        _searchQuery = '';
        _searchController.clear();
      }
    });
  }

  void _resetFilters() {
    setState(_resetFilterState);
  }

  void _showSnack(String message) {
    final messenger = ScaffoldMessenger.maybeOf(context);
    if (messenger == null) return;
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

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

  Future<void> _showEntryActions(LedgerEntry entry) async {
    final state = AppScope.read(context);
    final canEdit = state.canEditEntry(entry);
    final isFamily = state.isFamilyLedger;
    final action = await _showSheet<_EntryAction>((sheetContext) {
      return _EntrySheet(
        entry: entry,
        canEdit: canEdit,
        isFamily: isFamily,
        onEdit: () => Navigator.of(sheetContext).pop(_EntryAction.edit),
        onDelete: () => Navigator.of(sheetContext).pop(_EntryAction.delete),
      );
    });
    if (!mounted || action == null) return;

    if (action == _EntryAction.edit) {
      await Navigator.of(context).push<void>(
        MaterialPageRoute<void>(builder: (_) => AddEntryPage(entry: entry)),
      );
      if (!mounted) return;
      await _reload();
    } else if (action == _EntryAction.delete) {
      await _deleteEntry(entry);
    }
  }

  Future<void> _deleteEntry(LedgerEntry entry) async {
    final state = AppScope.read(context);
    try {
      await state.deleteEntry(entry);
    } catch (e) {
      if (!mounted) return;
      _showSnack('删除失败：${friendlyError(e)}');
      return;
    }
    if (!mounted) return;
    await _reload();
    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: const Text('已删除这笔记录'),
          duration: const Duration(seconds: 5),
          action: SnackBarAction(
            label: '撤销',
            textColor: AppColors.primaryLight,
            onPressed: () async {
              try {
                await state.restoreEntry(entry);
                if (mounted) await _reload();
              } catch (e) {
                if (mounted) _showSnack('撤销失败：${friendlyError(e)}');
              }
            },
          ),
        ),
      );
  }

  // ----------------------------------------------------------------- build

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final ledger = state.activeLedger;

    final categories = <String>[];
    for (final e in _entries) {
      if (!categories.contains(e.category)) categories.add(e.category);
    }

    final filtered = _filteredEntries(_entries);
    var expenseCents = 0;
    var incomeCents = 0;
    for (final e in filtered) {
      if (e.type == EntryType.expense) {
        expenseCents += e.amountCents;
      } else {
        incomeCents += e.amountCents;
      }
    }
    final groups = _groupByDay(filtered);

    return Scaffold(
      backgroundColor: const Color(0xFFF3E9DF),
      body: AppBackground(
        child: SafeArea(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(18, 10, 18, 40),
            children: [
              _buildHeader(context, ledger),
              if (_searchOpen) ...[
                const SizedBox(height: 12),
                _buildSearchField(),
              ],
              const SizedBox(height: 12),
              _buildFilterCard(state, categories),
              const SizedBox(height: 10),
              _buildSummary(
                expenseCents: expenseCents,
                incomeCents: incomeCents,
                count: filtered.length,
              ),
              ..._buildBody(
                state: state,
                groups: groups,
                filteredCount: filtered.length,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildHeader(BuildContext context, Ledger? ledger) {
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
                '账单明细',
                style: TextStyle(
                  fontSize: 19,
                  fontWeight: FontWeight.w700,
                  color: AppColors.ink,
                ),
              ),
              const SizedBox(height: 1),
              Text(
                ledger?.name ?? '未选择账本',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 11, color: AppColors.ink3),
              ),
            ],
          ),
        ),
        const SizedBox(width: 8),
        RoundIconButton(
          key: const ValueKey('entries-search-button'),
          icon: _searchOpen ? Icons.close : Icons.search,
          size: 42,
          iconSize: 20,
          tooltip: _searchOpen ? '关闭搜索' : '搜索',
          onTap: _toggleSearch,
        ),
      ],
    );
  }

  Widget _buildSearchField() {
    return TextField(
      key: const ValueKey('entries-search-field'),
      controller: _searchController,
      autofocus: true,
      textInputAction: TextInputAction.search,
      onChanged: (value) => setState(() => _searchQuery = value),
      style: const TextStyle(fontSize: 14, color: AppColors.ink),
      decoration: InputDecoration(
        hintText: '搜索备注、分类或付款人',
        prefixIcon: const Icon(
          Icons.search_rounded,
          size: 19,
          color: AppColors.ink3,
        ),
        prefixIconConstraints: const BoxConstraints(minWidth: 38),
        suffixIcon: _searchQuery.isEmpty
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
                  setState(() => _searchQuery = '');
                },
              ),
      ),
    );
  }

  Widget _buildFilterCard(AppState state, List<String> categories) {
    final rangeCaption = switch (_scope) {
      EntryScope.month => state.month.label,
      EntryScope.year => '${state.month.year}年',
      EntryScope.all => '全部时间',
    };

    return GlassCard(
      radius: 22,
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Text('时间范围', style: _filterLabelStyle),
              const Spacer(),
              if (_loading) ...[
                const SizedBox(
                  width: 12,
                  height: 12,
                  child: CircularProgressIndicator(
                    strokeWidth: 1.6,
                    color: AppColors.primary,
                  ),
                ),
                const SizedBox(width: 6),
              ],
              Flexible(
                child: Text(
                  rangeCaption,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 11.5, color: AppColors.ink3),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final scope in EntryScope.values)
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    GlassPill(
                      key: ValueKey('entries-scope-${scope.name}'),
                      active: _scope == scope,
                      onTap: () => _selectScope(scope),
                      child: Text(_scopeLabel(scope)),
                    ),
                  ],
                ),
            ],
          ),
          const SizedBox(height: 12),
          const Text('收支类型', style: _filterLabelStyle),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final type in const [null, EntryType.expense, EntryType.income])
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    GlassPill(
                      key: ValueKey('entries-type-${type?.name ?? 'all'}'),
                      active: _typeFilter == type,
                      onTap: () => _selectType(type),
                      child: Text(type == EntryType.expense
                          ? '支出'
                          : type == EntryType.income
                              ? '收入'
                              : '全部'),
                    ),
                  ],
                ),
            ],
          ),
          if (categories.isNotEmpty) ...[
            const SizedBox(height: 12),
            const Text('分类', style: _filterLabelStyle),
            const SizedBox(height: 8),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  GlassPill(
                    key: const ValueKey('entries-category-all'),
                    active: _category == null,
                    onTap: () => _selectCategory(null),
                    child: const Text('全部'),
                  ),
                  for (final category in categories) ...[
                    const SizedBox(width: 8),
                    GlassPill(
                      key: ValueKey('entries-category-$category'),
                      active: _category == category,
                      onTap: () => _selectCategory(category),
                      child: Text(categoryLabel(category)),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildSummary({
    required int expenseCents,
    required int incomeCents,
    required int count,
  }) {
    const base = TextStyle(
      fontSize: 12.5,
      color: AppColors.ink2,
      fontFeatures: [FontFeature.tabularFigures()],
    );
    return GlassCard(
      radius: 20,
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Padding(
            padding: EdgeInsets.only(top: 1),
            child: Icon(
              Icons.receipt_long_outlined,
              size: 16,
              color: AppColors.ink3,
            ),
          ),
          const SizedBox(width: 7),
          Expanded(
            child: Wrap(
              spacing: 10,
              runSpacing: 3,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text('共 $count 笔', style: base),
                Text(
                  '支出 ¥${formatCents(expenseCents)}',
                  style: base.copyWith(
                    color: AppColors.expense,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Text(
                  '收入 ¥${formatCents(incomeCents)}',
                  style: base.copyWith(
                    color: AppColors.income,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  List<Widget> _buildBody({
    required AppState state,
    required List<_DayGroup> groups,
    required int filteredCount,
  }) {
    if (_loading && _entries.isEmpty) {
      return const [
        Padding(
          padding: EdgeInsets.symmetric(vertical: 36),
          child: Center(
            child: SizedBox(
              width: 22,
              height: 22,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: AppColors.primary,
              ),
            ),
          ),
        ),
      ];
    }

    if (_error != null && _entries.isEmpty) {
      return [
        GlassCard(
          margin: const EdgeInsets.only(top: 12),
          radius: 24,
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 26),
          child: Column(
            children: [
              const Icon(
                Icons.cloud_off_rounded,
                size: 32,
                color: AppColors.ink3,
              ),
              const SizedBox(height: 10),
              const Text(
                '账单加载失败，请稍后重试',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 13.5, color: AppColors.ink2),
              ),
              const SizedBox(height: 4),
              Text(
                friendlyError(_error!),
                textAlign: TextAlign.center,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 11.5, color: AppColors.ink3),
              ),
              const SizedBox(height: 10),
              TextButton(
                onPressed: () => unawaited(_reload()),
                child: const Text('重试'),
              ),
            ],
          ),
        ),
      ];
    }

    if (_entries.isEmpty) {
      return [
        _EmptyCard(
          icon: Icons.receipt_long_outlined,
          title: '这个时段还没有账单',
          hint: _scope == EntryScope.all
              ? '去记一笔，或者切换账本看看其他账单。'
              : '换个时间范围看看，或者去记一笔新账单。',
        ),
      ];
    }

    if (filteredCount == 0) {
      return [
        _EmptyCard(
          icon: Icons.search_off_rounded,
          title: '没有符合条件的账单',
          hint: '试试清除搜索或切换筛选条件。',
          actionLabel: '重置筛选',
          onAction: _resetFilters,
        ),
      ];
    }

    return [
      for (final group in groups) _buildDayGroup(group, state),
    ];
  }

  Widget _buildDayGroup(_DayGroup group, AppState state) {
    final isFamily = state.isFamilyLedger;
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: GlassCard(
        radius: 22,
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              '${_formatDate(group.day)} ${_weekdayLabel(group.day)}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: AppColors.ink,
                fontFeatures: [FontFeature.tabularFigures()],
              ),
            ),
            const SizedBox(height: 4),
            Wrap(
              spacing: 12,
              runSpacing: 2,
              children: [
                Text(
                  '支出 ¥${formatCents(group.expenseCents)}',
                  style: const TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: AppColors.expense,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
                Text(
                  '收入 ¥${formatCents(group.incomeCents)}',
                  style: const TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: AppColors.income,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            for (var i = 0; i < group.entries.length; i++) ...[
              if (i > 0) const Divider(height: 1, indent: 52),
              _EntryRow(
                entry: group.entries[i],
                isFamily: isFamily,
                isMe: group.entries[i].payerId == state.userId,
                onTap: () => _showEntryActions(group.entries[i]),
              ),
            ],
          ],
        ),
      ),
    );
  }

  // --------------------------------------------------------------- filters

  List<LedgerEntry> _filteredEntries(List<LedgerEntry> entries) {
    final query = _searchQuery.trim().toLowerCase();
    return entries.where((e) {
      if (_typeFilter != null && e.type != _typeFilter) return false;
      if (_category != null && e.category != _category) return false;
      if (query.isNotEmpty) {
        final haystack =
            '${e.note} ${categoryLabel(e.category)} ${e.payerName}'
                .toLowerCase();
        if (!haystack.contains(query)) return false;
      }
      return true;
    }).toList();
  }

  List<_DayGroup> _groupByDay(List<LedgerEntry> entries) {
    final map = <DateTime, List<LedgerEntry>>{};
    for (final e in entries) {
      final dt = DateTime.fromMillisecondsSinceEpoch(e.occurredAt);
      final day = DateTime(dt.year, dt.month, dt.day);
      map.putIfAbsent(day, () => []).add(e);
    }
    final days = map.keys.toList()..sort((a, b) => b.compareTo(a));
    final groups = <_DayGroup>[];
    for (final day in days) {
      final list = map[day]!
        ..sort((a, b) => b.occurredAt.compareTo(a.occurredAt));
      var expenseCents = 0;
      var incomeCents = 0;
      for (final e in list) {
        if (e.type == EntryType.expense) {
          expenseCents += e.amountCents;
        } else {
          incomeCents += e.amountCents;
        }
      }
      groups.add(
        _DayGroup(
          day: day,
          entries: list,
          expenseCents: expenseCents,
          incomeCents: incomeCents,
        ),
      );
    }
    return groups;
  }

  String _scopeLabel(EntryScope scope) {
    switch (scope) {
      case EntryScope.month:
        return '本月';
      case EntryScope.year:
        return '本年';
      case EntryScope.all:
        return '全部';
    }
  }
}

// ---------------------------------------------------------------------------
// Helpers & private widgets
// ---------------------------------------------------------------------------

const TextStyle _filterLabelStyle = TextStyle(
  fontSize: 12,
  fontWeight: FontWeight.w600,
  color: AppColors.ink2,
);

String _formatDate(DateTime day) {
  final m = day.month.toString().padLeft(2, '0');
  final d = day.day.toString().padLeft(2, '0');
  return '${day.year}-$m-$d';
}

String _formatTime(DateTime when) {
  final h = when.hour.toString().padLeft(2, '0');
  final m = when.minute.toString().padLeft(2, '0');
  return '$h:$m';
}

String _weekdayLabel(DateTime day) {
  const labels = ['周一', '周二', '周三', '周四', '周五', '周六', '周日'];
  return labels[(day.weekday - 1).clamp(0, 6)];
}

enum _EntryAction { edit, delete }

class _DayGroup {
  _DayGroup({
    required this.day,
    required this.entries,
    required this.expenseCents,
    required this.incomeCents,
  });

  final DateTime day;
  final List<LedgerEntry> entries;
  final int expenseCents;
  final int incomeCents;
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
    final amountText =
        '${isIncome ? '+' : '−'}¥${formatCents(entry.amountCents)}';
    final note = entry.note.trim();
    final time = _formatTime(
      DateTime.fromMillisecondsSinceEpoch(entry.occurredAt),
    );
    final payerName =
        entry.payerName.trim().isEmpty ? '成员' : entry.payerName.trim();

    return Material(
      color: Colors.transparent,
      child: InkWell(
        key: ValueKey('entries-row-${entry.id}'),
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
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
                          Flexible(
                            child: _PayerPill(name: payerName, isMe: isMe),
                          ),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 130),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerRight,
                  child: Text(
                    amountText,
                    maxLines: 1,
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: isIncome ? AppColors.income : AppColors.expense,
                      letterSpacing: -0.02,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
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

class _EmptyCard extends StatelessWidget {
  const _EmptyCard({
    required this.icon,
    required this.title,
    required this.hint,
    this.actionLabel,
    this.onAction,
  });

  final IconData icon;
  final String title;
  final String hint;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    return GlassCard(
      margin: const EdgeInsets.only(top: 12),
      radius: 24,
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 28),
      child: Column(
        children: [
          Icon(icon, size: 32, color: AppColors.ink3),
          const SizedBox(height: 10),
          Text(
            title,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w600,
              color: AppColors.ink2,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            hint,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 12, color: AppColors.ink3),
          ),
          if (actionLabel != null && onAction != null) ...[
            const SizedBox(height: 8),
            TextButton(onPressed: onAction, child: Text(actionLabel!)),
          ],
        ],
      ),
    );
  }
}

class _EntrySheet extends StatelessWidget {
  const _EntrySheet({
    required this.entry,
    required this.canEdit,
    required this.isFamily,
    required this.onEdit,
    required this.onDelete,
  });

  final LedgerEntry entry;
  final bool canEdit;
  final bool isFamily;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final isIncome = entry.type == EntryType.income;
    final when = DateTime.fromMillisecondsSinceEpoch(entry.occurredAt);
    final note = entry.note.trim();
    final payer =
        entry.payerName.trim().isEmpty ? '成员' : entry.payerName.trim();
    final typeLabel = isIncome ? '收入' : '支出';

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(18, 0, 18, 8),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const _SheetGrabber(),
          const SizedBox(height: 10),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              CategoryIcon(category: entry.category, size: 42, iconSize: 20),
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
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        color: AppColors.ink,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${_formatDate(when)} ${_formatTime(when)} · '
                      '$typeLabel${isFamily ? ' · $payer' : ''}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 11.5,
                        color: AppColors.ink3,
                      ),
                    ),
                    if (note.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Text(
                        note,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 13,
                          height: 1.4,
                          color: AppColors.ink2,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 8),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 132),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerRight,
                  child: Text(
                    '${isIncome ? '+' : '−'}¥${formatCents(entry.amountCents)}',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: isIncome ? AppColors.income : AppColors.expense,
                      letterSpacing: -0.02,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          const Divider(height: 1),
          if (canEdit) ...[
            _SheetAction(
              key: const ValueKey('entries-action-edit'),
              icon: Icons.edit_outlined,
              label: '编辑',
              onTap: onEdit,
            ),
            _SheetAction(
              key: const ValueKey('entries-action-delete'),
              icon: Icons.delete_outline_rounded,
              label: '删除',
              color: AppColors.expense,
              onTap: onDelete,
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
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
    this.color = AppColors.ink,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final Color color;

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
              child: Text(
                label,
                style: TextStyle(
                  fontSize: 14.5,
                  fontWeight: FontWeight.w500,
                  color: color,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
