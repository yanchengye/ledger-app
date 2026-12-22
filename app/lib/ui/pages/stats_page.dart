import 'package:flutter/material.dart';
import 'package:ledger_core/ledger_core.dart';

import '../../state/app_state.dart';
import '../../theme/app_theme.dart';
import '../widgets/category_icon.dart';
import 'entries_page.dart';

/// Bottom-tab page: monthly summary, category ranking and (for family ledgers)
/// spending per member.
class StatsPage extends StatefulWidget {
  const StatsPage({super.key});

  @override
  State<StatsPage> createState() => _StatsPageState();
}

class _StatsPageState extends State<StatsPage> {
  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);

    // `allMonthEntries` is the unfiltered list for the current month; `entries`
    // would exclude rows hidden by an active category filter or search.
    final entries = state.allMonthEntries;
    final categories = expenseByCategory(entries);
    final members = expenseByPayer(entries);
    final summary = state.summary;

    return ListView(
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 120),
      children: [
        _Header(state: state),
        const SizedBox(height: 14),
        _SummaryCard(
          expenseCents: summary.expenseCents,
          incomeCents: summary.incomeCents,
          balanceCents: summary.balanceCents,
          entryCount: categories.fold<int>(0, (sum, t) => sum + t.count),
        ),
        const SizedBox(height: 12),
        _EntriesShortcut(entryCount: entries.length),
        const SectionTitle(title: '支出分类排行'),
        _CategoryCard(totals: categories, totalExpense: summary.expenseCents),
        if (state.isFamilyLedger) ...[
          const SectionTitle(title: '成员支出'),
          _MemberCard(totals: members, totalExpense: summary.expenseCents),
        ],
      ],
    );
  }
}

// ---------------------------------------------------------------- header

class _Header extends StatelessWidget {
  const _Header({required this.state});

  final AppState state;

  @override
  Widget build(BuildContext context) {
    final ledger = state.activeLedger;
    return Column(
      children: [
        Row(
          children: [
            const Text(
              '统计',
              style: TextStyle(
                fontSize: 19,
                fontWeight: FontWeight.w700,
                color: AppColors.ink,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Align(
                alignment: Alignment.centerRight,
                child: ledger == null
                    ? const SizedBox.shrink()
                    : ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 190),
                        child: GlassPill(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 11,
                            vertical: 6,
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                ledger.isFamily
                                    ? Icons.group_outlined
                                    : Icons.person_outline,
                                size: 13,
                                color: AppColors.ink2,
                              ),
                              const SizedBox(width: 4),
                              Flexible(
                                child: Text(
                                  ledger.name,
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
                        ),
                      ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            RoundIconButton(
              icon: Icons.chevron_left,
              tooltip: '上个月',
              onTap: state.previousMonth,
            ),
            Expanded(
              child: Center(
                child: Text(
                  state.month.label,
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: AppColors.ink,
                  ),
                ),
              ),
            ),
            RoundIconButton(
              icon: Icons.chevron_right,
              tooltip: '下个月',
              onTap: state.nextMonth,
            ),
          ],
        ),
      ],
    );
  }
}

// --------------------------------------------------------------- summary

class _SummaryCard extends StatelessWidget {
  const _SummaryCard({
    required this.expenseCents,
    required this.incomeCents,
    required this.balanceCents,
    required this.entryCount,
  });

  final int expenseCents;
  final int incomeCents;
  final int balanceCents;
  final int entryCount;

  @override
  Widget build(BuildContext context) {
    final balanceColor = balanceCents > 0
        ? AppColors.income
        : (balanceCents < 0 ? AppColors.expense : AppColors.ink);

    return GlassCard(
      padding: const EdgeInsets.fromLTRB(12, 14, 12, 16),
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6),
            child: Row(
              children: [
                const Text(
                  '收支汇总',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: AppColors.ink2,
                  ),
                ),
                const Spacer(),
                Text(
                  '共 $entryCount 笔支出',
                  style: const TextStyle(fontSize: 11.5, color: AppColors.ink3),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: _SummaryCell(
                  label: '支出',
                  value: '¥${formatCents(expenseCents)}',
                  color: AppColors.expense,
                ),
              ),
              const _SummaryDivider(),
              Expanded(
                child: _SummaryCell(
                  label: '收入',
                  value: '¥${formatCents(incomeCents)}',
                  color: AppColors.income,
                ),
              ),
              const _SummaryDivider(),
              Expanded(
                child: _SummaryCell(
                  label: '结余',
                  value: _signedYuan(balanceCents),
                  color: balanceColor,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Prepends the currency symbol after the sign given by [formatSignedCents]:
/// `+123` -> `+¥1.23`, `-123` -> `-¥1.23`, `0` -> `¥0.00`.
String _signedYuan(int cents) {
  final signed = formatSignedCents(cents);
  if (signed.startsWith('+') || signed.startsWith('-')) {
    return '${signed[0]}¥${signed.substring(1)}';
  }
  return '¥$signed';
}

class _SummaryCell extends StatelessWidget {
  const _SummaryCell({
    required this.label,
    required this.value,
    required this.color,
  });

  final String label;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Text(
          label,
          style: const TextStyle(fontSize: 12, color: AppColors.ink2),
        ),
        const SizedBox(height: 5),
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            value,
            maxLines: 1,
            style: TextStyle(
              fontSize: 19,
              fontWeight: FontWeight.w700,
              color: color,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ),
      ],
    );
  }
}

class _SummaryDivider extends StatelessWidget {
  const _SummaryDivider();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 1,
      height: 34,
      margin: const EdgeInsets.symmetric(horizontal: 4),
      color: const Color(0x1A463728),
    );
  }
}

/// 统计页的账单明细入口：统计只展示本月数据，因此进入明细时固定在「本月」。
class _EntriesShortcut extends StatelessWidget {
  const _EntriesShortcut({required this.entryCount});

  final int entryCount;

  @override
  Widget build(BuildContext context) {
    return GlassCard(
      key: const ValueKey('stats-entries-shortcut'),
      radius: 20,
      padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
      onTap: () => Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => const EntriesPage(initialScope: EntryScope.month),
        ),
      ),
      child: Row(
        children: [
          const Icon(
            Icons.receipt_long_outlined,
            size: 20,
            color: AppColors.primaryDeep,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  '查看账单明细',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: AppColors.ink,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  '本月共 $entryCount 笔 · 按天查看每一笔收支',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 11.5, color: AppColors.ink3),
                ),
              ],
            ),
          ),
          const SizedBox(width: 6),
          const Icon(
            Icons.chevron_right_rounded,
            size: 20,
            color: AppColors.ink3,
          ),
        ],
      ),
    );
  }
}

// -------------------------------------------------------- category ranking

class _CategoryCard extends StatelessWidget {
  const _CategoryCard({required this.totals, required this.totalExpense});

  final List<CategoryTotal> totals;
  final int totalExpense;

  @override
  Widget build(BuildContext context) {
    return GlassCard(
      padding: const EdgeInsets.fromLTRB(14, 16, 14, 16),
      child: totals.isEmpty
          ? const _EmptyHint(text: '本月还没有支出记录')
          : Column(
              children: [
                for (var i = 0; i < totals.length; i++)
                  Padding(
                    padding: EdgeInsets.only(
                      bottom: i == totals.length - 1 ? 0 : 16,
                    ),
                    child: _CategoryRow(
                      total: totals[i],
                      maxCents: totals.first.amountCents,
                      totalExpense: totalExpense,
                    ),
                  ),
              ],
            ),
    );
  }
}

class _CategoryRow extends StatelessWidget {
  const _CategoryRow({
    required this.total,
    required this.maxCents,
    required this.totalExpense,
  });

  final CategoryTotal total;
  final int maxCents;
  final int totalExpense;

  @override
  Widget build(BuildContext context) {
    final visual = CategoryVisual.of(total.category);
    final share = totalExpense <= 0 ? 0.0 : total.amountCents / totalExpense;
    final fraction = maxCents <= 0
        ? 0.0
        : (total.amountCents / maxCents).clamp(0.0, 1.0);

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        CategoryIcon(category: total.category, size: 36, iconSize: 18),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  Expanded(
                    child: Text(
                      categoryLabel(total.category),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                        color: AppColors.ink,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    '¥${formatCents(total.amountCents)}',
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: AppColors.expense,
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 7),
              _ShareBar(fraction: fraction, color: visual.ink),
              const SizedBox(height: 5),
              Text(
                '${total.count} 笔 · ${(share * 100).toStringAsFixed(1)}%',
                style: const TextStyle(fontSize: 11, color: AppColors.ink3),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// A slim, rounded progress bar tracking the leading category / member.
class _ShareBar extends StatelessWidget {
  const _ShareBar({required this.fraction, required this.color});

  final double fraction;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final trackWidth = constraints.maxWidth;
        final fillWidth = trackWidth * fraction.clamp(0.0, 1.0);
        return Container(
          height: 6,
          width: double.infinity,
          decoration: BoxDecoration(
            color: const Color(0x14463728),
            borderRadius: BorderRadius.circular(4),
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Container(
                width: fillWidth < 3 ? 3 : fillWidth,
                height: 6,
                decoration: BoxDecoration(
                  color: color,
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

// ------------------------------------------------------------ member spend

class _MemberCard extends StatelessWidget {
  const _MemberCard({required this.totals, required this.totalExpense});

  final List<MemberTotal> totals;
  final int totalExpense;

  @override
  Widget build(BuildContext context) {
    return GlassCard(
      padding: const EdgeInsets.fromLTRB(14, 16, 14, 16),
      child: totals.isEmpty
          ? const _EmptyHint(text: '本月还没有成员支出')
          : Column(
              children: [
                for (var i = 0; i < totals.length; i++)
                  Padding(
                    padding: EdgeInsets.only(
                      bottom: i == totals.length - 1 ? 0 : 16,
                    ),
                    child: _MemberRow(
                      total: totals[i],
                      maxCents: totals.first.amountCents,
                      totalExpense: totalExpense,
                    ),
                  ),
              ],
            ),
    );
  }
}

class _MemberRow extends StatelessWidget {
  const _MemberRow({
    required this.total,
    required this.maxCents,
    required this.totalExpense,
  });

  final MemberTotal total;
  final int maxCents;
  final int totalExpense;

  @override
  Widget build(BuildContext context) {
    final share = totalExpense <= 0 ? 0.0 : total.amountCents / totalExpense;
    final fraction = maxCents <= 0
        ? 0.0
        : (total.amountCents / maxCents).clamp(0.0, 1.0);
    final name = total.payerName.trim().isEmpty ? '成员' : total.payerName.trim();

    return Row(
      children: [
        _MemberAvatar(name: name),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  Expanded(
                    child: Text(
                      name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                        color: AppColors.ink,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    '¥${formatCents(total.amountCents)}',
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: AppColors.ink,
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 7),
              _ShareBar(fraction: fraction, color: AppColors.primary),
              const SizedBox(height: 5),
              Text(
                '${total.count} 笔 · ${(share * 100).toStringAsFixed(1)}%',
                style: const TextStyle(fontSize: 11, color: AppColors.ink3),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _MemberAvatar extends StatelessWidget {
  const _MemberAvatar({required this.name});

  final String name;

  @override
  Widget build(BuildContext context) {
    final initial = name.isEmpty
        ? '?'
        : String.fromCharCode(name.runes.first).toUpperCase();
    return Container(
      width: 36,
      height: 36,
      alignment: Alignment.center,
      decoration: const BoxDecoration(
        shape: BoxShape.circle,
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [AppColors.primaryLight, AppColors.primary],
        ),
      ),
      child: Text(
        initial,
        style: const TextStyle(
          fontSize: 14,
          fontWeight: FontWeight.w700,
          color: Colors.white,
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------- helpers

class _EmptyHint extends StatelessWidget {
  const _EmptyHint({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 22),
      child: Column(
        children: [
          Icon(
            Icons.bar_chart_rounded,
            size: 28,
            color: AppColors.ink3.withValues(alpha: 0.7),
          ),
          const SizedBox(height: 8),
          Text(
            text,
            style: const TextStyle(fontSize: 12.5, color: AppColors.ink3),
          ),
        ],
      ),
    );
  }
}
