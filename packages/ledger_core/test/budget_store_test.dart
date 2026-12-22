import 'dart:io';

import 'package:ledger_core/ledger_core.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:test/test.dart';

void main() {
  sqfliteFfiInit();

  late LedgerStore store;
  late Ledger ledger;
  late Directory tmp;

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('ledger_budget_test_');
    store = await LedgerStore.open(
        databaseFactoryFfi, '${tmp.path}${Platform.pathSeparator}ledger.db');
    ledger = (await store.listLedgers()).first;
  });

  tearDown(() async {
    await store.db.close();
    await tmp.delete(recursive: true);
  });

  test('budget target is empty until set and scoped per ledger', () async {
    expect(
      await store.budgetTarget(
          ledgerId: ledger.id, period: 'month', periodKey: '2026-12'),
      isNull,
    );
    await store.setBudgetTarget(
        ledgerId: ledger.id, period: 'month', periodKey: '2026-12', amountCents: 500000);
    expect(
      await store.budgetTarget(
          ledgerId: ledger.id, period: 'month', periodKey: '2026-12'),
      500000,
    );
    // Other months are independent.
    expect(
      await store.budgetTarget(
          ledgerId: ledger.id, period: 'month', periodKey: '2027-01'),
      isNull,
    );

    final family = await store.createFamilyLedger(
        name: '我们家', ownerId: 'local', ownerName: '我');
    expect(
      await store.budgetTarget(
          ledgerId: family.id, period: 'month', periodKey: '2026-12'),
      isNull,
    );
  });

  test('budget target can be overwritten, cleared, and rejects zero', () async {
    Future<void> put(int cents) => store.setBudgetTarget(
        ledgerId: ledger.id, period: 'year', periodKey: '2026', amountCents: cents);

    await put(1200000);
    await put(1800000);
    expect(
      await store.budgetTarget(
          ledgerId: ledger.id, period: 'year', periodKey: '2026'),
      1800000,
    );
    await store.clearBudgetTarget(
        ledgerId: ledger.id, period: 'year', periodKey: '2026');
    expect(
      await store.budgetTarget(
          ledgerId: ledger.id, period: 'year', periodKey: '2026'),
      isNull,
    );
    expect(() => put(0), throwsArgumentError);
  });

  test('deleting a ledger hides it from the list but keeps its row', () async {
    final family = await store.createFamilyLedger(
        name: '临时家庭', ownerId: 'local', ownerName: '我');
    await store.deleteLedger(family.id);
    final ledgers = await store.listLedgers();
    expect(ledgers.map((l) => l.id), isNot(contains(family.id)));
    final row = await store.ledgerById(family.id);
    expect(row, isNotNull);
    expect(row!.deletedAt, isNotNull);
  });

  test('member display name is updated across families', () async {
    final family = await store.createFamilyLedger(
        name: '我们家', ownerId: 'u1', ownerName: '旧昵称');
    final updated = await store.updateMemberDisplayName('u1', '新昵称');
    expect(updated.map((m) => m.familyId), contains(family.id));
    final members = await store.membersOf(family.id);
    expect(members.single.displayName, '新昵称');
  });

  test('pet is an expense category with label, icon and unique key', () async {
    final pet = categoryByKey('pet');
    expect(pet.label, '宠物');
    expect(categoryLabel('pet'), '宠物');
    expect(categoriesFor(EntryType.expense).map((c) => c.key), contains('pet'));
    final keys = [...kExpenseCategories, ...kIncomeCategories].map((c) => c.key).toList();
    expect(keys.toSet().length, keys.length);
    expect(categoriesFor(EntryType.expense).length, 11);

    // A pet entry is stored, summarised and grouped like any other category.
    await store.addEntry(
      ledgerId: ledger.id,
      createdBy: 'local',
      payerId: 'local',
      payerName: '我',
      type: EntryType.expense,
      amountCents: 6800,
      category: 'pet',
      note: '猫粮',
      occurredAt: 1000,
    );
    final rows = await store.entriesForLedger(ledger.id);
    expect(rows.single.category, 'pet');
    expect(expenseByCategory(rows).single.category, 'pet');
  });

  test('existing v1 database gains budgets table on upgrade', () async {
    final path = '${tmp.path}${Platform.pathSeparator}v1.db';
    final old = await databaseFactoryFfi.openDatabase(path,
        options: OpenDatabaseOptions(version: 1, onCreate: (db, v) async {
      await db.execute('''
        CREATE TABLE app_meta (key TEXT PRIMARY KEY, value TEXT)
      ''');
      await db.execute('''
        CREATE TABLE ledgers (
          id TEXT PRIMARY KEY,
          kind TEXT NOT NULL,
          name TEXT NOT NULL,
          owner_id TEXT NOT NULL,
          family_id TEXT,
          created_at INTEGER NOT NULL,
          updated_at INTEGER NOT NULL,
          deleted_at INTEGER
        )
      ''');
    }));
    await old.insert('app_meta', {'key': 'k', 'value': 'v'});
    await old.close();

    final upgraded = await databaseFactoryFfi.openDatabase(path,
        options: OpenDatabaseOptions(version: kSchemaVersion, onUpgrade: (db, o, n) async {
      if (o < 2) await createBudgetsTable(db);
    }));
    await upgraded.insert('budgets', {
      'ledger_id': 'l1',
      'period': 'month',
      'period_key': '2026-12',
      'amount_cents': 100,
      'updated_at': 0,
    });
    await upgraded.close();
    final reopened = await LedgerStore.open(databaseFactoryFfi, path);
    expect(
      await reopened.budgetTarget(
          ledgerId: 'l1', period: 'month', periodKey: '2026-12'),
      100,
    );
    await reopened.db.close();
  });
}