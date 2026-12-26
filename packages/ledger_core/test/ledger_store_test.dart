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
    // A unique file per test: in-memory databases are shared by path in ffi.
    tmp = await Directory.systemTemp.createTemp('ledger_store_test_');
    store = await LedgerStore.open(
        databaseFactoryFfi, '${tmp.path}${Platform.pathSeparator}ledger.db');
    ledger = (await store.listLedgers()).first;
    expect(ledger.kind, 'personal');
  });

  tearDown(() async {
    await store.db.close();
    await tmp.delete(recursive: true);
  });

  test('first launch seeds one personal ledger and selects it', () async {
    expect(await store.listLedgers(), hasLength(1));
    expect(await store.getMeta('active_ledger'), ledger.id);
  });

  test('add, list and filter entries by month', () async {
    final dec = DateTime(2026, 12, 18, 12, 30).millisecondsSinceEpoch;
    final nov = DateTime(2026, 11, 30, 23, 59).millisecondsSinceEpoch;
    await store.addEntry(
      ledgerId: ledger.id,
      createdBy: 'local',
      payerId: 'local',
      payerName: '我',
      type: EntryType.expense,
      amountCents: 2500,
      category: 'food',
      note: '午饭',
      occurredAt: dec,
    );
    await store.addEntry(
      ledgerId: ledger.id,
      createdBy: 'local',
      payerId: 'local',
      payerName: '我',
      type: EntryType.expense,
      amountCents: 1000,
      category: 'shopping',
      note: '上月',
      occurredAt: nov,
    );

    final range = MonthRange(2026, 12);
    final decEntries = await store.entriesForLedger(ledger.id,
        fromMs: range.fromMs, toMs: range.toMs);
    expect(decEntries, hasLength(1));
    expect(decEntries.first.amountCents, 2500);

    final all = await store.entriesForLedger(ledger.id);
    expect(all, hasLength(2));
    // newest first
    expect(all.first.occurredAt, dec);

    final search = await store.entriesForLedger(ledger.id, search: '午饭');
    expect(search, hasLength(1));

    final byCat = await store.entriesForLedger(ledger.id, category: 'shopping');
    expect(byCat, hasLength(1));
  });

  test('amount must be positive', () async {
    expect(
      () => store.addEntry(
        ledgerId: ledger.id,
        createdBy: 'local',
        payerId: 'local',
        payerName: '我',
        type: EntryType.expense,
        amountCents: 0,
        category: 'food',
        note: '',
        occurredAt: 0,
      ),
      throwsArgumentError,
    );
  });

  test('soft delete hides entry and restore brings it back', () async {
    final e = await store.addEntry(
      ledgerId: ledger.id,
      createdBy: 'local',
      payerId: 'local',
      payerName: '我',
      type: EntryType.expense,
      amountCents: 999,
      category: 'food',
      note: '',
      occurredAt: DateTime(2026, 12, 1).millisecondsSinceEpoch,
    );
    await store.softDeleteEntry(e.id);
    expect(await store.entriesForLedger(ledger.id), isEmpty);
    await store.restoreEntry(e.id);
    expect(await store.entriesForLedger(ledger.id), hasLength(1));
  });

  test('summary uses only the selected month', () async {
    await store.addEntry(
      ledgerId: ledger.id,
      createdBy: 'local',
      payerId: 'local',
      payerName: '我',
      type: EntryType.expense,
      amountCents: 100,
      category: 'food',
      note: '',
      occurredAt: DateTime(2026, 12, 2).millisecondsSinceEpoch,
    );
    final s = await summaryForMonth(store, ledger.id, MonthRange(2026, 12));
    expect(s.expenseCents, 100);
    expect(s.incomeCents, 0);
    final empty = await summaryForMonth(store, ledger.id, MonthRange(2026, 11));
    expect(empty.expenseCents, 0);
  });

  test('family ledger creation adds owner as member with same id', () async {
    final fam = await store.createFamilyLedger(
      name: '我们的小家',
      ownerId: 'u1',
      ownerName: '我',
    );
    expect(fam.isFamily, isTrue);
    expect(fam.familyId, fam.id);
    final members = await store.membersOf(fam.familyId!);
    expect(members, hasLength(1));
    expect(members.first.isOwner, isTrue);
    final ledgers = await store.listLedgers();
    expect(ledgers, hasLength(2));
  });

  test('signing in claims personal ledgers created as local', () async {
    expect(ledger.ownerId, 'local');
    await store.claimLocalPersonalLedgers('u9');
    final after = await store.ledgerById(ledger.id);
    expect(after!.ownerId, 'u9');
    // family ledgers created locally keep their owner (they are re-owned by
    // whoever creates them online)
    final fam = await store.createFamilyLedger(
        name: '家', ownerId: 'u9', ownerName: '我');
    await store.claimLocalPersonalLedgers('other');
    expect((await store.ledgerById(fam.id))!.ownerId, 'u9');
  });

  test('remote entry apply respects last-write-wins', () async {
    final e = await store.addEntry(
      ledgerId: ledger.id,
      createdBy: 'local',
      payerId: 'local',
      payerName: '我',
      type: EntryType.expense,
      amountCents: 100,
      category: 'food',
      note: 'a',
      occurredAt: 0,
      syncable: true,
    );
    expect(e.syncState, SyncState.dirty);
    expect(await store.dirtyEntries(), hasLength(1));

    // older remote update is ignored
    await store.applyRemoteEntry(e.copyWith(amountCents: 500, updatedAt: e.updatedAt - 1000));
    expect((await store.entryById(e.id))!.amountCents, 100);

    // newer remote update wins and becomes synced
    await store.applyRemoteEntry(e.copyWith(amountCents: 500, updatedAt: e.updatedAt + 1000));
    final merged = await store.entryById(e.id);
    expect(merged!.amountCents, 500);
    expect(merged.syncState, SyncState.synced);
    expect(await store.dirtyEntries(), isEmpty);
  });

  test('purgeEntriesAbsentRemotely drops stale synced rows but keeps pending edits', () async {
    final synced = await store.addEntry(
      ledgerId: ledger.id,
      createdBy: 'u1',
      payerId: 'u1',
      payerName: 'ycy',
      type: EntryType.expense,
      amountCents: 21000,
      category: 'transport',
      note: '地铁次卡',
      occurredAt: 1000,
      syncable: true,
    );
    await store.markSynced(synced.id);
    final pending = await store.addEntry(
      ledgerId: ledger.id,
      createdBy: 'u1',
      payerId: 'u1',
      payerName: 'ycy',
      type: EntryType.expense,
      amountCents: 500,
      category: 'food',
      note: 'pending',
      occurredAt: 1000,
      syncable: true,
    );
    // Server only knows about the pending one's remote twin; the synced row
    // is a leftover from an earlier duplicate that never reached the cloud.
    final removed = await store.purgeEntriesAbsentRemotely(ledger.id, {pending.id});
    expect(removed, 1);
    expect(await store.entryById(synced.id), isNull);
    expect((await store.entryById(pending.id))!.syncState, SyncState.dirty);
  });
}
