import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ledger_app/state/app_state.dart';
import 'package:ledger_core/ledger_core.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();

  late Directory tmp;
  late AppState state;
  var opened = false;

  Future<void> openState() async {
    tmp = await Directory.systemTemp.createTemp('ledger_features_test_');
    final store = await LedgerStore.open(
      databaseFactoryFfi,
      '${tmp.path}${Platform.pathSeparator}ledger.db',
    );
    state = AppState(store: store);
    await state.init();
    opened = true;
  }

  tearDown(() async {
    if (!opened) return;
    opened = false;
    await state.store.db.close();
    if (tmp.existsSync()) await tmp.delete(recursive: true);
  });

  testWidgets('date picker renders in Chinese', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('zh', 'CN'),
        supportedLocales: const [Locale('zh', 'CN'), Locale('en')],
        localizationsDelegates: const [
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => showDatePicker(
              context: context,
              locale: const Locale('zh', 'CN'),
              initialDate: DateTime(2026, 12, 21),
              firstDate: DateTime(2000),
              lastDate: DateTime(2100),
              helpText: '选择日期',
              cancelText: '取消',
              confirmText: '确定',
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('取消'), findsOneWidget);
    expect(find.text('确定'), findsOneWidget);
    // zh_CN date headers use 年/月/日 instead of English month names.
    expect(find.textContaining('年'), findsWidgets);
    expect(find.textContaining('December'), findsNothing);
  });

  test('budgets are per ledger, per period and stay on the device', () async {
    await openState();
    await state.setMonthBudget(300000);
    await state.setYearBudget(3600000);
    expect(state.monthBudgetCents, 300000);
    expect(state.yearBudgetCents, 3600000);

    // Adding an expense updates monthly and yearly spent totals.
    await state.addEntry(
      type: EntryType.expense,
      amountCents: 12500,
      category: 'food',
      note: '午饭',
      occurredAt: state.month.start.millisecondsSinceEpoch,
    );
    expect(state.summary.expenseCents, 12500);
    expect(state.yearExpenseCents, 12500);

    // Another month starts with no target but shares the yearly target.
    await state.setMonth(state.month.next());
    expect(state.monthBudgetCents, isNull);
    // The next month may be in another calendar year, which has no target yet.
    expect(state.yearBudgetCents,
        state.month.year == 2026 ? 3600000 : isNull);
    await state.setMonthBudget(100000);
    await state.setMonth(state.month.previous());
    expect(state.monthBudgetCents, 300000);

    // Clearing works.
    await state.setMonthBudget(null);
    expect(state.monthBudgetCents, isNull);
  });

  test('home month/year view switches data range and keeps monthly stats', () async {
    await openState();
    final y = state.month.year;
    await state.setMonth(MonthRange(y, 3));
    // March: personal expense
    await state.addEntry(
      type: EntryType.expense,
      amountCents: 25000,
      category: 'food',
      note: '三月午饭',
      occurredAt: DateTime(y, 3, 10, 12).millisecondsSinceEpoch,
    );
    // July: income (different month, same year) should be invisible in March.
    await state.addEntry(
      type: EntryType.income,
      amountCents: 100000,
      category: 'salary',
      note: '七月工资',
      occurredAt: DateTime(y, 7, 1, 9).millisecondsSinceEpoch,
    );
    // Previous year expense must not be counted in this year's view.
    await state.addEntry(
      type: EntryType.expense,
      amountCents: 99999,
      category: 'food',
      note: '去年',
      occurredAt: DateTime(y - 1, 3, 15, 12).millisecondsSinceEpoch,
    );

    expect(state.homeViewMode, HomeViewMode.month);
    expect(state.homeAllEntries.map((e) => e.note), ['三月午饭']);
    expect(state.homeSummary.expenseCents, 25000);
    expect(state.homeSummary.incomeCents, 0);

    await state.setHomeViewMode(HomeViewMode.year);
    expect(state.isYearView, isTrue);
    expect(state.homeAllEntries.map((e) => e.note).toSet(), {'三月午饭', '七月工资'});
    expect(state.homeSummary.expenseCents, 25000);
    expect(state.homeSummary.incomeCents, 100000);

    // Month-only views used by 统计 and 家庭 remain on March.
    expect(state.allMonthEntries.map((e) => e.note), ['三月午饭']);
    expect(state.summary.expenseCents, 25000);
    expect(state.summary.incomeCents, 0);

    // Search and category filters apply to the yearly list.
    await state.setSearch('七月');
    expect(state.homeEntries.map((e) => e.note), ['七月工资']);
    await state.setHomeViewMode(HomeViewMode.month);
    expect(state.homeEntries.map((e) => e.note), ['三月午饭']);
    expect(state.search, isEmpty);

    // Year navigation moves the selected year.
    await state.setHomeViewMode(HomeViewMode.year);
    state.nextYear();
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(state.month.year, y + 1);
    expect(state.homeAllEntries, isEmpty);
    state.previousYear();
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(state.month.year, y);
    expect(state.homeAllEntries, hasLength(2));

    // The chosen mode is remembered across app restarts.
    await state.setHomeViewMode(HomeViewMode.year);
    await state.store.setMeta('home_view_mode', 'year');
    final reopened = AppState(store: state.store);
    await reopened.init();
    expect(reopened.homeViewMode, HomeViewMode.year);
    reopened.dispose();
  });

  test('deleting the active personal ledger removes its entries and falls back',
      () async {
    await openState();
    await state.setMonthBudget(50000);
    await state.addEntry(
      type: EntryType.expense,
      amountCents: 900,
      category: 'food',
      note: 'x',
      occurredAt: state.month.start.millisecondsSinceEpoch,
    );
    final first = state.activeLedger!;
    expect(state.canDeleteLedger(first), isTrue);

    final second = await state.createPersonal('旅行基金');
    expect(state.ledgers, hasLength(2));
    expect(state.activeLedger!.id, second.id);

    await state.deleteLedger(second);
    expect(state.ledgers.map((l) => l.id), [first.id]);
    expect(state.activeLedger!.id, first.id);
    expect(state.monthBudgetCents, 50000);
    expect(state.entries, hasLength(1));

    // Deleting the last remaining ledger leaves the app usable with a fresh
    // personal ledger.
    await state.deleteLedger(first);
    expect(state.ledgers, hasLength(1));
    expect(state.ledgers.single.id, isNot(first.id));
    expect(state.activeLedger!.id, state.ledgers.single.id);
    expect(state.entries, isEmpty);
    expect(state.monthBudgetCents, isNull);
  });

  test('family deletion cleans members and invites on this device', () async {
    await openState();
    final family = await state.createFamily('我们家');
    await state.store.upsertInvite(InviteCode(
      code: 'ABCDEF',
      familyId: family.familyId!,
      expiresAt: DateTime.now().millisecondsSinceEpoch + 1000,
    ));
    await state.addEntry(
      type: EntryType.expense,
      amountCents: 500,
      category: 'food',
      note: '家里买菜',
      occurredAt: state.month.start.millisecondsSinceEpoch,
    );
    await state.store.setBudgetTarget(
      ledgerId: family.id,
      period: 'month',
      periodKey: '2026-12',
      amountCents: 10000,
    );

    await state.deleteLedger(family);

    final personal = state.activeLedger!;
    expect(personal.isFamily, isFalse);
    expect(await state.store.membersOf(family.id), isEmpty);
    expect(await state.store.invitesFor(family.id), isEmpty);
    expect(
      await state.store.entriesForLedger(family.id, includeDeleted: true),
      isEmpty,
    );
    expect(
      await state.store.budgetTarget(
          ledgerId: family.id, period: 'month', periodKey: '2026-12'),
      isNull,
    );
  });

  test('nickname edits are saved locally and validated', () async {
    await openState();
    final family = await state.createFamily('我们家');
    expect(state.members.single.displayName, '我');
    await state.updateDisplayName('  小明  ');
    expect(state.displayName, '小明');
    expect(state.members.single.displayName, '小明');
    expect(await state.store.getMeta('display_name'), '小明');

    // Entries created afterwards use the new name as payer.
    final e = await state.addEntry(
      type: EntryType.expense,
      amountCents: 100,
      category: 'food',
      note: '',
      occurredAt: state.month.start.millisecondsSinceEpoch,
      ledgerId: family.id,
    );
    expect(e.payerName, '小明');

    await expectLater(state.updateDisplayName('   '), throwsStateError);
    await expectLater(state.updateDisplayName('a' * 21), throwsStateError);
    expect(state.displayName, '小明');
  });

  test('asset accounts are local, categorized and summarised into net worth',
      () async {
    await openState();
    expect(state.assets, isEmpty);
    expect(state.assetSummary.netWorthCents, 0);

    final cash = await state.addAssetAccount(
      name: '钱包现金',
      kind: AssetKind.asset,
      category: 'cash',
      balanceCents: 150000,
    );
    final fund = await state.addAssetAccount(
      name: '沪深300',
      kind: AssetKind.asset,
      category: 'fund',
      balanceCents: 8000000,
    );
    final card = await state.addAssetAccount(
      name: '招行信用卡',
      kind: AssetKind.liability,
      category: 'credit_card',
      balanceCents: 325000,
    );

    // Assets come first, liabilities last; totals add up.
    expect(state.assets.map((a) => a.name), ['沪深300', '钱包现金', '招行信用卡']);
    final s = state.assetSummary;
    expect(s.totalAssetsCents, 8150000);
    expect(s.totalLiabilitiesCents, 325000);
    expect(s.netWorthCents, 7825000);
    expect(s.assetCount, 2);
    expect(s.liabilityCount, 1);

    // Editing the value is reflected immediately.
    await state.updateAssetAccount(
      id: cash.id,
      name: '钱包现金',
      kind: AssetKind.asset,
      category: 'cash',
      balanceCents: 180000,
    );
    expect(state.assetSummary.netWorthCents, 8150000 - 150000 + 180000 - 325000);

    // Asset data does not create entries or touch ledgers/budgets.
    expect(state.entries, isEmpty);
    expect(state.summary.expenseCents, 0);
    expect(state.ledgers, hasLength(1));
    // Nor does it need a cloud account.
    expect(state.isCloudSignedIn, isFalse);

    await state.deleteAssetAccount(fund.id);
    expect(state.assets.map((a) => a.id), isNot(contains(fund.id)));
    expect(state.assetSummary.assetCount, 1);

    // Data is persisted and reloaded on a fresh AppState.
    final reopened = AppState(store: state.store);
    await reopened.init();
    expect(reopened.assets, hasLength(2));
    expect(reopened.assetSummary.totalAssetsCents, 180000);
    expect(card.category, 'credit_card');
    reopened.dispose();
  });
}
