import 'models.dart';

/// Aggregated numbers for a period. All values are integer cents.
class PeriodSummary {
  const PeriodSummary({
    required this.expenseCents,
    required this.incomeCents,
  });

  final int expenseCents;
  final int incomeCents;

  int get balanceCents => incomeCents - expenseCents;

  static const zero = PeriodSummary(expenseCents: 0, incomeCents: 0);
}

class CategoryTotal {
  const CategoryTotal({
    required this.category,
    required this.amountCents,
    required this.count,
  });

  final String category;
  final int amountCents;
  final int count;
}

class MemberTotal {
  const MemberTotal({
    required this.payerId,
    required this.payerName,
    required this.amountCents,
    required this.count,
  });

  final String payerId;
  final String payerName;
  final int amountCents;
  final int count;
}

/// Aggregates a list of entries regardless of their period (callers pass the
/// already filtered list). Deleted entries are always ignored.
PeriodSummary summarize(Iterable<LedgerEntry> entries) {
  var expense = 0;
  var income = 0;
  for (final e in entries) {
    if (e.isDeleted) continue;
    if (e.type == EntryType.expense) {
      expense += e.amountCents;
    } else {
      income += e.amountCents;
    }
  }
  return PeriodSummary(expenseCents: expense, incomeCents: income);
}

/// Expense totals per category, sorted by amount descending.
List<CategoryTotal> expenseByCategory(Iterable<LedgerEntry> entries) {
  final map = <String, CategoryTotal>{};
  for (final e in entries) {
    if (e.isDeleted || e.type != EntryType.expense) continue;
    final prev = map[e.category];
    map[e.category] = CategoryTotal(
      category: e.category,
      amountCents: (prev?.amountCents ?? 0) + e.amountCents,
      count: (prev?.count ?? 0) + 1,
    );
  }
  final list = map.values.toList()
    ..sort((a, b) => b.amountCents.compareTo(a.amountCents));
  return list;
}

/// Expense totals per payer, sorted by amount descending.
List<MemberTotal> expenseByPayer(Iterable<LedgerEntry> entries) {
  final map = <String, MemberTotal>{};
  for (final e in entries) {
    if (e.isDeleted || e.type != EntryType.expense) continue;
    final prev = map[e.payerId];
    map[e.payerId] = MemberTotal(
      payerId: e.payerId,
      payerName: e.payerName.isEmpty ? (prev?.payerName ?? '成员') : e.payerName,
      amountCents: (prev?.amountCents ?? 0) + e.amountCents,
      count: (prev?.count ?? 0) + 1,
    );
  }
  final list = map.values.toList()
    ..sort((a, b) => b.amountCents.compareTo(a.amountCents));
  return list;
}