import 'package:sqflite_common/sqlite_api.dart';

import 'ids.dart';
import 'models.dart';
import 'schema.dart';
import 'stats.dart';

/// Local SQLite-backed store. All money values are integer cents.
///
/// The store is deliberately dumb about permissions: it is a cache. Permission
/// enforcement lives in the cloud (Postgres RLS) and in the app's own checks
/// for the local UI. `canEditEntry` is the single place the UI asks.
class LedgerStore {
  LedgerStore(this.db);

  final Database db;

  static Future<LedgerStore> open(DatabaseFactory factory, String path) async {
    final db = await factory.openDatabase(
      path,
      options: OpenDatabaseOptions(
        version: kSchemaVersion,
        onCreate: (db, version) => createSchema(db),
      ),
    );
    final store = LedgerStore(db);
    await store._ensureSeed();
    return store;
  }

  /// Creates the personal ledger on first launch.
  Future<void> _ensureSeed() async {
    if (await getMeta('seeded') == '1') return;
    final now = DateTime.now().millisecondsSinceEpoch;
    final id = newId();
    await db.insert('ledgers', {
      'id': id,
      'kind': 'personal',
      'name': '我的账本',
      'owner_id': 'local',
      'family_id': null,
      'created_at': now,
      'updated_at': now,
      'deleted_at': null,
    });
    await setMeta('active_ledger', id);
    await setMeta('seeded', '1');
  }

  // ---------------------------------------------------------------- meta
  Future<String?> getMeta(String key) async {
    final rows = await db.query('app_meta', where: 'key = ?', whereArgs: [key]);
    if (rows.isEmpty) return null;
    return rows.first['value'] as String?;
  }

  Future<void> setMeta(String key, String value) async {
    await db.insert(
      'app_meta',
      {'key': key, 'value': value},
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  // -------------------------------------------------------------- ledgers
  Future<List<Ledger>> listLedgers() async {
    final rows = await db.query('ledgers',
        where: 'deleted_at IS NULL', orderBy: 'created_at ASC');
    return rows.map(Ledger.fromMap).toList();
  }

  Future<Ledger?> ledgerById(String id) async {
    final rows = await db.query('ledgers', where: 'id = ?', whereArgs: [id]);
    return rows.isEmpty ? null : Ledger.fromMap(rows.first);
  }

  Future<Ledger> createFamilyLedger({
    required String name,
    required String ownerId,
    required String ownerName,
  }) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    final ledgerId = newId();
    // The family id is the family ledger row id on the server: this keeps
    // `family_members.family_id` a foreign key to `ledgers.id` and makes the
    // RLS helper functions straightforward.
    final familyId = ledgerId;
    final ledger = Ledger(
      id: ledgerId,
      kind: 'family',
      name: name.trim().isEmpty ? '家庭账本' : name.trim(),
      ownerId: ownerId,
      familyId: familyId,
      createdAt: now,
      updatedAt: now,
    );
    await db.insert('ledgers', ledger.toMap());
    await db.insert('family_members', {
      'family_id': familyId,
      'user_id': ownerId,
      'display_name': ownerName,
      'role': 'owner',
      'joined_at': now,
    });
    return ledger;
  }

  /// When a user signs in for the first time after using the app locally, the
  /// local personal ledger still belongs to the placeholder id `local`. Claim
  /// it for the real account so it stays editable. Personal ledgers are never
  /// uploaded, this only changes the local owner id.
  Future<void> claimLocalPersonalLedgers(String userId) async {
    if (userId.isEmpty || userId == 'local') return;
    await db.update(
      'ledgers',
      {'owner_id': userId},
      where: "kind = 'personal' AND owner_id = 'local'",
    );
  }

  Future<void> renameLedger(String id, String name) async {
    await db.update('ledgers', {
      'name': name.trim().isEmpty ? '未命名账本' : name.trim(),
      'updated_at': DateTime.now().millisecondsSinceEpoch,
    }, where: 'id = ?', whereArgs: [id]);
  }

  Future<void> deleteLedger(String id) async {
    // The personal ledger is never deleted; only family ledgers can be left.
    final now = DateTime.now().millisecondsSinceEpoch;
    await db.update('ledgers', {'deleted_at': now, 'updated_at': now},
        where: 'id = ?', whereArgs: [id]);
  }

  // -------------------------------------------------------------- entries
  Future<List<LedgerEntry>> entriesForLedger(
    String ledgerId, {
    int? fromMs,
    int? toMs,
    String? category,
    String? search,
    bool includeDeleted = false,
  }) async {
    final where = <String>['ledger_id = ?'];
    final args = <Object?>[ledgerId];
    if (!includeDeleted) where.add('deleted_at IS NULL');
    if (fromMs != null) {
      where.add('occurred_at >= ?');
      args.add(fromMs);
    }
    if (toMs != null) {
      where.add('occurred_at < ?');
      args.add(toMs);
    }
    if (category != null) {
      where.add('category = ?');
      args.add(category);
    }
    if (search != null && search.trim().isNotEmpty) {
      where.add('(note LIKE ? OR payer_name LIKE ?)');
      final pattern = '%${search.trim().replaceAll('%', '')}%';
      args..add(pattern)..add(pattern);
    }
    final rows = await db.query(
      'entries',
      where: where.join(' AND '),
      whereArgs: args,
      orderBy: 'occurred_at DESC, created_at DESC',
    );
    return rows.map(LedgerEntry.fromMap).toList();
  }

  Future<LedgerEntry?> entryById(String id) async {
    final rows = await db.query('entries', where: 'id = ?', whereArgs: [id]);
    return rows.isEmpty ? null : LedgerEntry.fromMap(rows.first);
  }

  Future<LedgerEntry> addEntry({
    required String ledgerId,
    required String createdBy,
    required String payerId,
    required String payerName,
    required EntryType type,
    required int amountCents,
    required String category,
    required String note,
    required int occurredAt,
    bool syncable = false,
  }) async {
    if (amountCents <= 0) {
      throw ArgumentError.value(amountCents, 'amountCents', 'must be > 0');
    }
    final now = DateTime.now().millisecondsSinceEpoch;
    final entry = LedgerEntry(
      id: newId(),
      ledgerId: ledgerId,
      createdBy: createdBy,
      payerId: payerId,
      payerName: payerName,
      type: type,
      amountCents: amountCents,
      category: category,
      note: note.trim(),
      occurredAt: occurredAt,
      createdAt: now,
      updatedAt: now,
      syncState: syncable ? SyncState.dirty : SyncState.local,
    );
    await db.insert('entries', entry.toMap());
    return entry;
  }

  Future<void> updateEntry(LedgerEntry updated) async {
    await db.update('entries', updated.toMap(),
        where: 'id = ?', whereArgs: [updated.id]);
  }

  Future<void> softDeleteEntry(String id) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    await db.update('entries', {'deleted_at': now, 'updated_at': now},
        where: 'id = ?', whereArgs: [id]);
  }

  Future<void> restoreEntry(String id) async {
    await db.update(
        'entries', {'deleted_at': null, 'updated_at': DateTime.now().millisecondsSinceEpoch},
        where: 'id = ?', whereArgs: [id]);
  }

  Future<void> purgeDeletedEntriesBefore(int beforeMs) async {
    await db.delete('entries',
        where: 'deleted_at IS NOT NULL AND deleted_at < ?', whereArgs: [beforeMs]);
  }

  // -------------------------------------------------------- family members
  Future<List<FamilyMember>> membersOf(String familyId) async {
    final rows = await db.query('family_members',
        where: 'family_id = ?', whereArgs: [familyId], orderBy: 'joined_at ASC');
    return rows.map(FamilyMember.fromMap).toList();
  }

  Future<void> upsertMember(FamilyMember member) async {
    await db.insert('family_members', member.toMap(),
        conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<void> removeMember(String familyId, String userId) async {
    await db.delete('family_members',
        where: 'family_id = ? AND user_id = ?', whereArgs: [familyId, userId]);
  }

  // ---------------------------------------------------------- invite codes
  Future<void> upsertInvite(InviteCode invite) async {
    await db.insert('invite_codes', {
      'code': invite.code,
      'family_id': invite.familyId,
      'expires_at': invite.expiresAt,
      'revoked': invite.revoked ? 1 : 0,
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<List<InviteCode>> invitesFor(String familyId) async {
    final rows = await db.query('invite_codes',
        where: 'family_id = ?', whereArgs: [familyId], orderBy: 'expires_at DESC');
    return rows
        .map((r) => InviteCode(
              code: r['code'] as String,
              familyId: r['family_id'] as String,
              expiresAt: r['expires_at'] as int,
              revoked: (r['revoked'] as int) == 1,
            ))
        .toList();
  }

  Future<void> revokeInvite(String code) async {
    await db.update('invite_codes', {'revoked': 1},
        where: 'code = ?', whereArgs: [code]);
  }

  // ----------------------------------------------------------- sync helpers
  Future<List<LedgerEntry>> dirtyEntries() async {
    final rows = await db.query('entries',
        where: 'sync_state = ?', whereArgs: [SyncState.dirty.wire]);
    return rows.map(LedgerEntry.fromMap).toList();
  }

  Future<void> markSynced(String id) async {
    await db.update('entries', {'sync_state': SyncState.synced.wire},
        where: 'id = ?', whereArgs: [id]);
  }

  /// Applies a row received from the server, last-write-wins on updated_at.
  Future<void> applyRemoteEntry(LedgerEntry remote) async {
    final local = await entryById(remote.id);
    if (local != null && local.updatedAt > remote.updatedAt) return;
    final merged = remote.copyWith(syncState: SyncState.synced);
    await db.insert('entries', merged.toMap(),
        conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<void> applyRemoteLedger(Ledger remote) async {
    await db.insert('ledgers', remote.toMap(),
        conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<void> applyRemoteMember(FamilyMember member) async {
    await upsertMember(member);
  }

  Future<int> rowCount(String table) async {
    final rows = await db.rawQuery('SELECT COUNT(*) AS c FROM $table');
    return (rows.first['c'] as num).toInt();
  }
}

/// Period arithmetic for month summaries.
class MonthRange {
  const MonthRange(this.year, this.month);

  final int year;
  final int month;

  factory MonthRange.of(DateTime dt) => MonthRange(dt.year, dt.month);

  DateTime get start => DateTime(year, month, 1);
  DateTime get end => DateTime(year, month + 1, 1);

  int get fromMs => start.millisecondsSinceEpoch;
  int get toMs => end.millisecondsSinceEpoch;

  MonthRange next() => month == 12 ? MonthRange(year + 1, 1) : MonthRange(year, month + 1);
  MonthRange previous() => month == 1 ? MonthRange(year - 1, 12) : MonthRange(year, month - 1);

  String get label => '$year年$month月';
}

/// Sums for a ledger in a month range.
Future<PeriodSummary> summaryForMonth(
  LedgerStore store,
  String ledgerId,
  MonthRange range,
) async {
  final entries = await store.entriesForLedger(
    ledgerId,
    fromMs: range.fromMs,
    toMs: range.toMs,
  );
  return summarize(entries);
}