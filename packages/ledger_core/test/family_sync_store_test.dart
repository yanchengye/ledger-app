import 'dart:io';

import 'package:ledger_core/ledger_core.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:test/test.dart';

void main() {
  sqfliteFfiInit();

  late Directory tmp;
  late LedgerStore store;

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('ledger_sync_test_');
    store = await LedgerStore.open(
        databaseFactoryFfi, '${tmp.path}${Platform.pathSeparator}ledger.db');
  });

  tearDown(() async {
    await store.db.close();
    await tmp.delete(recursive: true);
  });

  FamilyBudget b(String ledger, String period, String key, int? cents,
          int at, bool dirty) =>
      FamilyBudget(
          ledgerId: ledger,
          period: period,
          periodKey: key,
          amountCents: cents,
          updatedAt: at,
          dirty: dirty);

  group('family budgets', () {
    test('dirty local edits are listed and marked synced', () async {
      expect(await store.dirtyFamilyBudgets(), isEmpty);
      await store.setDirtyFamilyBudget(
          ledgerId: 'fam1', period: 'month', periodKey: '2026-12',
          amountCents: 300000, nowMs: 1000);
      await store.setDirtyFamilyBudget(
          ledgerId: 'fam1', period: 'year', periodKey: '2026',
          amountCents: 3600000, nowMs: 1000);
      final dirty = await store.dirtyFamilyBudgets();
      expect(dirty, hasLength(2));
      expect(dirty.map((d) => d.amountCents).toSet(), {300000, 3600000});

      await store.markFamilyBudgetSynced(
          ledgerId: 'fam1', period: 'month', periodKey: '2026-12',
          updatedAt: 5000);
      final stored = await store.familyBudgetTarget(
          ledgerId: 'fam1', period: 'month', periodKey: '2026-12');
      expect(stored!.amountCents, 300000);
      expect(stored.updatedAt, 5000);
      expect(stored.dirty, isFalse);
      expect(await store.dirtyFamilyBudgets(), hasLength(1));
    });

    test('remote updates apply unless a newer local edit is pending', () async {
      // No local data -> remote applies.
      expect(
          await store.applyRemoteFamilyBudget(b('fam1', 'month', '2026-12', 550000, 2000, false)),
          isTrue);
      expect(
          (await store.familyBudgetTarget(ledgerId: 'fam1', period: 'month', periodKey: '2026-12'))!.amountCents,
          550000);

      // Older remote is ignored.
      expect(
          await store.applyRemoteFamilyBudget(b('fam1', 'month', '2026-12', 111, 1000, false)),
          isFalse);
      // Equal remote is ignored; newer applies.
      expect(
          await store.applyRemoteFamilyBudget(b('fam1', 'month', '2026-12', 999, 2000, false)),
          isFalse);
      expect(
          await store.applyRemoteFamilyBudget(b('fam1', 'month', '2026-12', 600000, 3000, false)),
          isTrue);

      // Pending local edit (future timestamp) wins over older remote...
      await store.setDirtyFamilyBudget(
          ledgerId: 'fam1', period: 'month', periodKey: '2026-12',
          amountCents: 450000, nowMs: 9000);
      expect(
          await store.applyRemoteFamilyBudget(b('fam1', 'month', '2026-12', 700000, 4000, false)),
          isFalse);
      expect(
          (await store.familyBudgetTarget(ledgerId: 'fam1', period: 'month', periodKey: '2026-12'))!.amountCents,
          450000);
      // ...but a newer server row wins and clears the dirty flag.
      expect(
          await store.applyRemoteFamilyBudget(b('fam1', 'month', '2026-12', 700000, 9500, false)),
          isTrue);
      final stored = await store.familyBudgetTarget(
          ledgerId: 'fam1', period: 'month', periodKey: '2026-12');
      expect(stored!.amountCents, 700000);
      expect(stored.updatedAt, 9500);
      expect(stored.dirty, isFalse);
    });

    test('clearing a target is a tombstone that syncs and wins by time', () async {
      await store.setDirtyFamilyBudget(
          ledgerId: 'fam1', period: 'year', periodKey: '2027',
          amountCents: 1200000, nowMs: 1000);
      await store.markFamilyBudgetSynced(
          ledgerId: 'fam1', period: 'year', periodKey: '2027', updatedAt: 1000);
      await store.setDirtyFamilyBudget(
          ledgerId: 'fam1', period: 'year', periodKey: '2027',
          amountCents: null, nowMs: 2000);
      final dirty = await store.dirtyFamilyBudgets();
      expect(dirty, hasLength(1));
      expect(dirty.single.amountCents, isNull);
      expect(dirty.single.dirty, isTrue);

      // A newer remote "cleared" tombstone removes the value locally.
      await store.markFamilyBudgetSynced(
          ledgerId: 'fam1', period: 'year', periodKey: '2027', updatedAt: 2000);
      expect(
          (await store.familyBudgetTarget(ledgerId: 'fam1', period: 'year', periodKey: '2027'))!.amountCents,
          isNull);
      // A stale remote value cannot resurrect the cleared target.
      expect(
          await store.applyRemoteFamilyBudget(b('fam1', 'year', '2027', 1200000, 1500, false)),
          isFalse);
      // The newer remote tombstone clears a value that exists locally.
      await store.applyRemoteFamilyBudget(b('fam2', 'year', '2027', 5000, 1000, false));
      expect(
          await store.applyRemoteFamilyBudget(b('fam2', 'year', '2027', null, 3000, false)),
          isTrue);
      final cleared = await store.familyBudgetTarget(
          ledgerId: 'fam2', period: 'year', periodKey: '2027');
      expect(cleared!.amountCents, isNull);
      expect(cleared.dirty, isFalse);
    });

    test('dirty budgets can be queried per ledger and are dropped on purge',
        () async {
      await store.setDirtyFamilyBudget(
          ledgerId: 'famA', period: 'month', periodKey: '2026-12', amountCents: 100);
      await store.setDirtyFamilyBudget(
          ledgerId: 'famB', period: 'month', periodKey: '2026-12', amountCents: 200);
      expect((await store.listFamilyBudgets('famA')).single.amountCents, 100);
      await store.purgeLedger('famA');
      expect(await store.listFamilyBudgets('famA'), isEmpty);
      expect(await store.dirtyFamilyBudgets(), hasLength(1));
      expect((await store.dirtyFamilyBudgets()).single.ledgerId, 'famB');
    });

    test('personal budget methods keep working alongside sync rows', () async {
      await store.setBudgetTarget(
          ledgerId: 'personal', period: 'month', periodKey: '2026-12', amountCents: 777);
      final row = await store.familyBudgetTarget(
          ledgerId: 'personal', period: 'month', periodKey: '2026-12');
      expect(row!.amountCents, 777);
      expect(row.dirty, isFalse);
      await store.setDirtyFamilyBudget(
          ledgerId: 'personal', period: 'month', periodKey: '2026-12', amountCents: 888);
      expect(
          await store.budgetTarget(ledgerId: 'personal', period: 'month', periodKey: '2026-12'),
          888);
    });
  });

  group('avatar cache', () {
    test('upsert, read, list and delete base64 avatars', () async {
      expect(await store.avatarFor('u1'), isNull);
      await store.upsertAvatar(const CachedAvatar(
          userId: 'u1', avatarBase64: 'QUJD', updatedAt: 100));
      await store.upsertAvatar(const CachedAvatar(
          userId: 'u2', avatarBase64: 'REVG', updatedAt: 200));
      expect((await store.avatarFor('u1'))!.avatarBase64, 'QUJD');
      expect((await store.listAvatars()).map((a) => a.userId).toSet(), {'u1', 'u2'});
      await store.upsertAvatar(const CachedAvatar(
          userId: 'u1', avatarBase64: 'WFla', updatedAt: 300));
      expect((await store.avatarFor('u1'))!.avatarBase64, 'WFla');
      expect((await store.listAvatars()), hasLength(2));
      await store.deleteAvatar('u1');
      expect(await store.avatarFor('u1'), isNull);
      await store.upsertAvatar(
          const CachedAvatar(userId: 'u2', avatarBase64: '', updatedAt: 400));
      expect((await store.avatarFor('u2'))!.avatarBase64, '');
    });
  });

  test('v3 database gains dirty column and avatar cache on upgrade', () async {
    final path = '${tmp.path}${Platform.pathSeparator}v3.db';
    final old = await databaseFactoryFfi.openDatabase(path,
        options: OpenDatabaseOptions(version: 3, onCreate: (db, v) async {
      await db.execute('''
        CREATE TABLE budgets (
          ledger_id TEXT NOT NULL, period TEXT NOT NULL, period_key TEXT NOT NULL,
          amount_cents INTEGER NOT NULL CHECK (amount_cents > 0),
          updated_at INTEGER NOT NULL,
          PRIMARY KEY (ledger_id, period, period_key))
      ''');
      await db.execute('''
        CREATE TABLE ledgers (
          id TEXT PRIMARY KEY, kind TEXT NOT NULL, name TEXT NOT NULL,
          owner_id TEXT NOT NULL, family_id TEXT,
          created_at INTEGER NOT NULL, updated_at INTEGER NOT NULL, deleted_at INTEGER)
      ''');
      await db.execute('CREATE TABLE app_meta (key TEXT PRIMARY KEY, value TEXT)');
    }));
    await old.insert('budgets', {
      'ledger_id': 'p', 'period': 'month', 'period_key': '2026-12',
      'amount_cents': 12345, 'updated_at': 1,
    });
    await old.insert('app_meta', {'key': 'seeded', 'value': '1'});
    await old.close();

    final reopened = await LedgerStore.open(databaseFactoryFfi, path);
    final kept = await reopened.familyBudgetTarget(
        ledgerId: 'p', period: 'month', periodKey: '2026-12');
    expect(kept!.amountCents, 12345);
    expect(kept.dirty, isFalse);
    await reopened.upsertAvatar(const CachedAvatar(
        userId: 'u', avatarBase64: 'eA==', updatedAt: 5));
    expect((await reopened.avatarFor('u'))!.avatarBase64, 'eA==');
    await reopened.db.close();
  });
}