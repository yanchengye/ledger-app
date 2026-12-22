import 'dart:io';

import 'package:ledger_core/ledger_core.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:test/test.dart';

void main() {
  sqfliteFfiInit();

  late LedgerStore store;
  late Directory tmp;

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('ledger_assets_test_');
    store = await LedgerStore.open(
      databaseFactoryFfi,
      '${tmp.path}${Platform.pathSeparator}ledger.db',
    );
  });

  tearDown(() async {
    await store.db.close();
    await tmp.delete(recursive: true);
  });

  test('starts with no asset accounts and supports preset categories', () async {
    expect(await store.listAssetAccounts(), isEmpty);
    // The categories the user asked for are all present.
    final keys = kAssetCategories.map((c) => c.key).toSet();
    for (final k in ['cash', 'house', 'stock', 'gold', 'fund', 'credit_card', 'loan', 'jewelry']) {
      expect(keys, contains(k), reason: k);
    }
    expect(assetCategoriesFor(AssetKind.asset).map((c) => c.label),
        containsAll(['现金', '房产', '股票', '黄金', '基金', '首饰']));
    expect(assetCategoriesFor(AssetKind.liability).map((c) => c.label),
        containsAll(['信用卡', '贷款', '应付款']));
    // Every preset key is unique.
    expect(keys.length, kAssetCategories.length);
  });

  test('adds, updates and deletes local asset accounts', () async {
    final house = await store.addAssetAccount(
      name: '自住房',
      kind: AssetKind.asset,
      category: 'house',
      balanceCents: 300000000, // 3,000,000.00
    );
    final gold = await store.addAssetAccount(
      name: '金条',
      kind: AssetKind.asset,
      category: 'gold',
      balanceCents: 500000,
    );
    final mortgage = await store.addAssetAccount(
      name: '房贷',
      kind: AssetKind.liability,
      category: 'loan',
      balanceCents: 120000000,
    );
    var list = await store.listAssetAccounts();
    expect(list, hasLength(3));
    expect(list.first.kind, AssetKind.asset); // assets before liabilities
    expect(list.last.id, mortgage.id);

    // Totals: assets add, liabilities subtract.
    var summary = summarizeAssets(list);
    expect(summary.totalAssetsCents, 300000000 + 500000);
    expect(summary.totalLiabilitiesCents, 120000000);
    expect(summary.netWorthCents, 180500000);
    expect(summary.assetCount, 2);
    expect(summary.liabilityCount, 1);

    final edited = await store.updateAssetAccount(
      id: gold.id,
      name: '金条（100g）',
      kind: AssetKind.asset,
      category: 'gold',
      balanceCents: 600000,
    );
    expect(edited.name, '金条（100g）');
    expect(edited.balanceCents, 600000);
    expect(edited.createdAt, gold.createdAt);
    expect((await store.assetAccountById(gold.id))!.balanceCents, 600000);

    await store.deleteAssetAccount(house.id);
    list = await store.listAssetAccounts();
    expect(list.map((a) => a.id), [gold.id, mortgage.id]);
    expect(await store.assetAccountById(house.id), isNull);
    summary = summarizeAssets(list);
    expect(summary.netWorthCents, 600000 - 120000000);
  });

  test('rejects empty names, negative balances and unknown accounts', () async {
    expect(
      () => store.addAssetAccount(
          name: '  ', kind: AssetKind.asset, category: 'cash', balanceCents: 0),
      throwsArgumentError,
    );
    expect(
      () => store.addAssetAccount(
          name: '现金', kind: AssetKind.asset, category: 'cash', balanceCents: -1),
      throwsArgumentError,
    );
    expect(
      () => store.addAssetAccount(
          name: '现金', kind: AssetKind.asset, category: 'cash', balanceCents: kMaxAssetBalanceCents + 1),
      throwsArgumentError,
    );
    expect(
      () => store.updateAssetAccount(
          id: 'missing', name: 'x', kind: AssetKind.asset, category: 'cash', balanceCents: 1),
      throwsStateError,
    );

    // Zero is allowed (an empty cash account / a paid-off card).
    final zero = await store.addAssetAccount(
        name: '零钱', kind: AssetKind.asset, category: 'cash', balanceCents: 0);
    expect(zero.balanceCents, 0);
    // Large amounts such as a house are allowed.
    final house = await store.addAssetAccount(
        name: '房子', kind: AssetKind.asset, category: 'house', balanceCents: kMaxAssetBalanceCents);
    expect(house.balanceCents, kMaxAssetBalanceCents);
  });

  test('asset accounts survive reopening the database', () async {
    await store.addAssetAccount(
        name: '股票账户', kind: AssetKind.asset, category: 'stock', balanceCents: 1234567);
    await store.db.close();
    store = await LedgerStore.open(
      databaseFactoryFfi,
      '${tmp.path}${Platform.pathSeparator}ledger.db',
    );
    final list = await store.listAssetAccounts();
    expect(list.single.name, '股票账户');
    expect(list.single.category, 'stock');
    expect(list.single.balanceCents, 1234567);
  });

  test('v2 database gains asset_accounts table on upgrade', () async {
    final path = '${tmp.path}${Platform.pathSeparator}v2.db';
    final old = await databaseFactoryFfi.openDatabase(path,
        options: OpenDatabaseOptions(version: 2, onCreate: (db, v) async {
      await db.execute('CREATE TABLE app_meta (key TEXT PRIMARY KEY, value TEXT)');
      await db.execute('CREATE TABLE ledgers (id TEXT PRIMARY KEY, kind TEXT NOT NULL, name TEXT NOT NULL, owner_id TEXT NOT NULL, family_id TEXT, created_at INTEGER NOT NULL, updated_at INTEGER NOT NULL, deleted_at INTEGER)');
      await db.execute('CREATE TABLE entries (id TEXT PRIMARY KEY, ledger_id TEXT NOT NULL, created_by TEXT NOT NULL, payer_id TEXT NOT NULL, payer_name TEXT NOT NULL DEFAULT \'\', type TEXT NOT NULL, amount_cents INTEGER NOT NULL, category TEXT NOT NULL, note TEXT NOT NULL DEFAULT \'\', occurred_at INTEGER NOT NULL, created_at INTEGER NOT NULL, updated_at INTEGER NOT NULL, deleted_at INTEGER, sync_state TEXT NOT NULL DEFAULT \'local\')');
      await db.execute('CREATE TABLE family_members (family_id TEXT NOT NULL, user_id TEXT NOT NULL, display_name TEXT NOT NULL DEFAULT \'\', role TEXT NOT NULL DEFAULT \'member\', joined_at INTEGER NOT NULL, PRIMARY KEY (family_id, user_id))');
      await db.execute('CREATE TABLE invite_codes (code TEXT PRIMARY KEY, family_id TEXT NOT NULL, expires_at INTEGER NOT NULL, revoked INTEGER NOT NULL DEFAULT 0)');
      await db.execute('CREATE TABLE budgets (ledger_id TEXT NOT NULL, period TEXT NOT NULL, period_key TEXT NOT NULL, amount_cents INTEGER NOT NULL, updated_at INTEGER NOT NULL, PRIMARY KEY (ledger_id, period, period_key))');
    }));
    await old.insert('app_meta', {'key': 'seeded', 'value': '1'});
    await old.close();

    final reopened = await LedgerStore.open(databaseFactoryFfi, path);
    final added = await reopened.addAssetAccount(
        name: '现金', kind: AssetKind.asset, category: 'cash', balanceCents: 100);
    expect((await reopened.listAssetAccounts()).single.id, added.id);
    await reopened.db.close();
  });

  test('asset amount parser allows zero, big values and rejects junk', () {
    expect(parseAssetCents('0'), 0);
    expect(parseAssetCents('380.5'), 38050);
    expect(parseAssetCents('3,000,000'), 300000000);
    expect(parseAssetCents('9999999999.99'), kMaxAssetBalanceCents);
    expect(parseAssetCents('10000000000'), isNull);
    expect(parseAssetCents('1.234'), isNull);
    expect(parseAssetCents('-5'), isNull);
    expect(parseAssetCents('abc'), isNull);
    expect(parseAssetCents('  '), isNull);
    expect(parseAssetCents('.5'), isNull);
    expect(validateAssetAmountText(''), '请输入金额');
    expect(validateAssetAmountText('-5'), '金额不能为负数');
    expect(validateAssetAmountText('abc'), isNotNull);
    expect(validateAssetAmountText('100.5'), isNull);
    // formatCents handles the largest asset balance.
    expect(formatCents(999999999999), '9,999,999,999.99');
  });
}
