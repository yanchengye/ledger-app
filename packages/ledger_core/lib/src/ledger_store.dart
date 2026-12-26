import 'package:sqflite_common/sqlite_api.dart';

import 'assets.dart';
import 'avatar_and_budget_sync.dart';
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
        onUpgrade: (db, oldVersion, newVersion) async {
          if (oldVersion < 2) await createBudgetsTable(db);
          if (oldVersion < 3) await createAssetAccountsTable(db);
          if (oldVersion < 4) {
            await upgradeBudgetsForSync(db);
            await createAvatarCacheTable(db);
          }
        },
      ),
    );
    final store = LedgerStore(db);
    await store._ensureSeed();
    return store;
  }

  /// Creates the personal ledger on first launch.
  Future<void> _ensureSeed() async {
    if (await getMeta('seeded') == '1') return;
    final ledger = await createPersonalLedger(ownerId: 'local');
    await setMeta('active_ledger', ledger.id);
    await setMeta('seeded', '1');
  }

  Future<Ledger> createPersonalLedger({
    required String ownerId,
    String name = '我的账本',
  }) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    final id = newId();
    final ledger = Ledger(
      id: id,
      kind: 'personal',
      name: name.trim().isEmpty ? '我的账本' : name.trim(),
      ownerId: ownerId,
      createdAt: now,
      updatedAt: now,
    );
    await db.insert('ledgers', ledger.toMap());
    return ledger;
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

  /// Families created on this device while it was not signed in to the cloud
  /// (for example right after a fresh install, before login) are stored with
  /// the placeholder id `local` as owner and as the only member row. After
  /// sign-in they belong to the real account: without this the server would
  /// reject the owner row (`family_members_insert_owner` requires
  /// `user_id = auth.uid()`), the family would never reach the cloud, and the
  /// app would still think the user is not the owner, so deleting the family
  /// failed with "没有权限". Re-own those pending families for [userId].
  ///
  /// Families already owned by a real account are never changed, so switching
  /// accounts cannot steal another user's family.
  Future<List<String>> claimLocalFamilyLedgers(String userId) async {
    if (userId.isEmpty || userId == 'local') return const [];
    final owned = await db.query(
      'ledgers',
      columns: ['id'],
      where:
          "kind = 'family' AND owner_id = 'local' AND deleted_at IS NULL",
    );
    if (owned.isEmpty) return const [];
    final ids = [for (final row in owned) row['id'] as String];
    await db.transaction((txn) async {
      for (final id in ids) {
        await txn.update(
          'ledgers',
          {'owner_id': userId, 'updated_at': DateTime.now().millisecondsSinceEpoch},
          where: 'id = ?',
          whereArgs: [id],
        );
        await txn.update(
          'family_members',
          {'user_id': userId},
          where: "family_id = ? AND user_id = 'local' AND role = 'owner'",
          whereArgs: [id],
        );
        // Entries of such a family were created locally by the placeholder
        // user; re-own them too so the member can keep editing/deleting them.
        await txn.update(
          'entries',
          {'created_by': userId, 'payer_id': userId},
          where: "ledger_id = ? AND created_by = 'local'",
          whereArgs: [id],
        );
      }
    });
    // These families existed only on this device under the placeholder owner;
    // queue them so the next sync uploads them under the claimed account.
    for (final id in ids) {
      await markFamilyPendingUpload(id);
    }
    return ids;
  }

  // Pending family uploads: families created on this device that have not
  // reached the cloud yet (created while signed out, or the upload failed).
  // Stored as comma-separated ledger ids in app_meta.
  static const String _pendingFamiliesKey = 'family_pending_upload_ids';

  Future<Set<String>> pendingFamilyUploads() async {
    final raw = await getMeta(_pendingFamiliesKey) ?? '';
    return {
      for (final id in raw.split(','))
        if (id.trim().isNotEmpty) id.trim(),
    };
  }

  Future<void> markFamilyPendingUpload(String ledgerId) async {
    final ids = await pendingFamilyUploads()..add(ledgerId);
    await setMeta(_pendingFamiliesKey, ids.join(','));
  }

  Future<void> clearFamilyPendingUpload(String ledgerId) async {
    final ids = await pendingFamilyUploads()..remove(ledgerId);
    await setMeta(_pendingFamiliesKey, ids.join(','));
  }

  Future<void> renameLedger(String id, String name) async {
    await db.update('ledgers', {
      'name': name.trim().isEmpty ? '未命名账本' : name.trim(),
      'updated_at': DateTime.now().millisecondsSinceEpoch,
    }, where: 'id = ?', whereArgs: [id]);
  }

  Future<void> deleteLedger(String id) async {
    // Local soft delete. Callers are responsible for permission checks and
    // for leaving / closing a family on the server first.
    final now = DateTime.now().millisecondsSinceEpoch;
    await db.update('ledgers', {'deleted_at': now, 'updated_at': now},
        where: 'id = ?', whereArgs: [id]);
  }

  /// Permanently removes all local data of a ledger (entries, budgets,
  /// memberships and invite cache) and marks the ledger row itself deleted.
  /// Used when the user deletes a ledger from this device.
  Future<void> purgeLedger(String id) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    await db.transaction((txn) async {
      await txn.delete('entries', where: 'ledger_id = ?', whereArgs: [id]);
      await txn.delete('budgets', where: 'ledger_id = ?', whereArgs: [id]);
      await txn.delete('family_members',
          where: 'family_id = ?', whereArgs: [id]);
      await txn.delete('invite_codes',
          where: 'family_id = ?', whereArgs: [id]);
      await txn.update('ledgers', {'deleted_at': now, 'updated_at': now},
          where: 'id = ?', whereArgs: [id]);
    });
  }

  // ---------------------------------------------------------------- budgets
  // A target is stored per ledger and period: period is 'month' with a
  // `YYYY-MM` key, or 'year' with a `YYYY` key.
  Future<int?> budgetTarget({
    required String ledgerId,
    required String period,
    required String periodKey,
  }) async {
    final rows = await db.query(
      'budgets',
      columns: ['amount_cents'],
      where: 'ledger_id = ? AND period = ? AND period_key = ?',
      whereArgs: [ledgerId, period, periodKey],
    );
    if (rows.isEmpty) return null;
    return (rows.first['amount_cents'] as num).toInt();
  }

  Future<void> setBudgetTarget({
    required String ledgerId,
    required String period,
    required String periodKey,
    required int amountCents,
  }) async {
    if (amountCents <= 0) {
      throw ArgumentError.value(amountCents, 'amountCents', 'must be > 0');
    }
    await db.insert(
      'budgets',
      {
        'ledger_id': ledgerId,
        'period': period,
        'period_key': periodKey,
        'amount_cents': amountCents,
        'updated_at': DateTime.now().millisecondsSinceEpoch,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<void> clearBudgetTarget({
    required String ledgerId,
    required String period,
    required String periodKey,
  }) async {
    await db.delete(
      'budgets',
      where: 'ledger_id = ? AND period = ? AND period_key = ?',
      whereArgs: [ledgerId, period, periodKey],
    );
  }

  // ---------------------------------------- syncable family budget targets
  // Personal ledgers keep using the simple methods above (local only).
  // Family ledgers use the rows below; `updated_at` is the server timestamp
  // used for last-write-wins, `dirty` marks local edits waiting for upload.

  Future<FamilyBudget?> familyBudgetTarget({
    required String ledgerId,
    required String period,
    required String periodKey,
  }) async {
    final rows = await db.query(
      'budgets',
      where: 'ledger_id = ? AND period = ? AND period_key = ?',
      whereArgs: [ledgerId, period, periodKey],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return _familyBudgetFromRow(rows.first);
  }

  Future<List<FamilyBudget>> listFamilyBudgets(String ledgerId) async {
    final rows = await db.query(
      'budgets',
      where: 'ledger_id = ?',
      whereArgs: [ledgerId],
    );
    return rows.map(_familyBudgetFromRow).toList();
  }

  Future<List<FamilyBudget>> dirtyFamilyBudgets() async {
    final rows = await db.query('budgets', where: 'dirty = 1');
    return rows.map(_familyBudgetFromRow).toList();
  }

  FamilyBudget _familyBudgetFromRow(Map<String, Object?> r) => FamilyBudget(
        ledgerId: r['ledger_id'] as String,
        period: r['period'] as String,
        periodKey: r['period_key'] as String,
        amountCents: (r['amount_cents'] as num?)?.toInt(),
        updatedAt: (r['updated_at'] as num?)?.toInt() ?? 0,
        dirty: ((r['dirty'] as num?)?.toInt() ?? 0) == 1,
      );

  /// Marks a local edit of a family budget. [nowMs] (local clock) is only
  /// used until the server returns its authoritative timestamp.
  Future<void> setDirtyFamilyBudget({
    required String ledgerId,
    required String period,
    required String periodKey,
    required int? amountCents,
    int? nowMs,
  }) async {
    if (amountCents != null && amountCents <= 0) {
      throw ArgumentError.value(amountCents, 'amountCents', 'must be > 0');
    }
    await db.insert(
      'budgets',
      {
        'ledger_id': ledgerId,
        'period': period,
        'period_key': periodKey,
        'amount_cents': amountCents,
        'updated_at': nowMs ?? DateTime.now().millisecondsSinceEpoch,
        'dirty': 1,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  /// Applies a row received from the server (last-write-wins by updated_at).
  /// A pending local edit that is newer is kept. Deleted (null amount) rows
  /// stay as tombstones so a clear is synced rather than resurrected.
  Future<bool> applyRemoteFamilyBudget(FamilyBudget remote) async {
    final local = await familyBudgetTarget(
      ledgerId: remote.ledgerId,
      period: remote.period,
      periodKey: remote.periodKey,
    );
    if (local != null && local.dirty && local.updatedAt > remote.updatedAt) {
      return false;
    }
    if (local != null &&
        !local.dirty &&
        local.updatedAt >= remote.updatedAt) {
      return false;
    }
    await db.insert(
      'budgets',
      {
        'ledger_id': remote.ledgerId,
        'period': remote.period,
        'period_key': remote.periodKey,
        'amount_cents': remote.amountCents,
        'updated_at': remote.updatedAt,
        'dirty': 0,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
    return true;
  }

  Future<void> markFamilyBudgetSynced({
    required String ledgerId,
    required String period,
    required String periodKey,
    required int updatedAt,
  }) async {
    await db.update(
      'budgets',
      {'dirty': 0, 'updated_at': updatedAt},
      where: 'ledger_id = ? AND period = ? AND period_key = ?',
      whereArgs: [ledgerId, period, periodKey],
    );
  }

  // ------------------------------------------------------- avatar cache
  Future<CachedAvatar?> avatarFor(String userId) async {
    final rows = await db.query('avatar_cache',
        where: 'user_id = ?', whereArgs: [userId], limit: 1);
    if (rows.isEmpty) return null;
    return CachedAvatar.fromMap(rows.first);
  }

  Future<List<CachedAvatar>> listAvatars() async {
    final rows = await db.query('avatar_cache');
    return rows.map(CachedAvatar.fromMap).toList();
  }

  Future<void> upsertAvatar(CachedAvatar avatar) async {
    await db.insert('avatar_cache', avatar.toMap(),
        conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<void> deleteAvatar(String userId) async {
    await db.delete('avatar_cache', where: 'user_id = ?', whereArgs: [userId]);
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

  Future<void> softDeleteEntry(String id, {bool syncable = false}) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    await db.update(
        'entries',
        {
          'deleted_at': now,
          'updated_at': now,
          if (syncable) 'sync_state': SyncState.dirty.wire,
        },
        where: 'id = ?', whereArgs: [id]);
  }

  Future<void> restoreEntry(String id, {bool syncable = false}) async {
    await db.update(
        'entries',
        {
          'deleted_at': null,
          'updated_at': DateTime.now().millisecondsSinceEpoch,
          if (syncable) 'sync_state': SyncState.dirty.wire,
        },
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

  /// Updates the cached display name of one user in every family and returns
  /// the updated membership rows so callers can push the change to the server.
  Future<List<FamilyMember>> updateMemberDisplayName(
    String userId,
    String displayName,
  ) async {
    final rows = await db.query(
      'family_members',
      where: 'user_id = ?',
      whereArgs: [userId],
    );
    final updated = [
      for (final row in rows)
        FamilyMember(
          familyId: row['family_id'] as String,
          userId: userId,
          displayName: displayName,
          role: (row['role'] as String?) ?? 'member',
          joinedAt: (row['joined_at'] as num?)?.toInt() ?? 0,
        ),
    ];
    await db.update(
      'family_members',
      {'display_name': displayName},
      where: 'user_id = ?',
      whereArgs: [userId],
    );
    return updated;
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

  /// Removes local entries of [ledgerId] that the cloud no longer has.
  ///
  /// Entries marked `synced` (or `local`) are supposed to exist on the server.
  /// If a full pull from the server does not contain them, they are leftovers
  /// from an earlier sync bug (for example a duplicate bill that only lives on
  /// one device). Pending `dirty` edits are never touched.
  Future<int> purgeEntriesAbsentRemotely(
    String ledgerId,
    Set<String> remoteIds,
  ) async {
    final rows = await db.query(
      'entries',
      columns: ['id'],
      where: 'ledger_id = ? AND sync_state != ?',
      whereArgs: [ledgerId, SyncState.dirty.wire],
    );
    var removed = 0;
    for (final row in rows) {
      final id = row['id'] as String;
      if (remoteIds.contains(id)) continue;
      await db.delete('entries', where: 'id = ?', whereArgs: [id]);
      removed++;
    }
    return removed;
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

  // ----------------------------------------------------------- asset accounts
  // Local-only, user-entered assets and liabilities. Sorted so the most
  // recently updated account appears first inside each kind.
  Future<List<AssetAccount>> listAssetAccounts() async {
    final rows = await db.query(
      'asset_accounts',
      orderBy: "CASE kind WHEN 'asset' THEN 0 ELSE 1 END, updated_at DESC, created_at DESC",
    );
    return rows.map(AssetAccount.fromMap).toList();
  }

  Future<AssetAccount?> assetAccountById(String id) async {
    final rows = await db.query('asset_accounts',
        where: 'id = ?', whereArgs: [id], limit: 1);
    if (rows.isEmpty) return null;
    return AssetAccount.fromMap(rows.first);
  }

  Future<AssetAccount> addAssetAccount({
    required String name,
    required AssetKind kind,
    required String category,
    required int balanceCents,
    int? nowMs,
  }) async {
    _checkAssetInput(name: name, balanceCents: balanceCents);
    final now = nowMs ?? DateTime.now().millisecondsSinceEpoch;
    final account = AssetAccount(
      id: newId(),
      name: name.trim(),
      kind: kind,
      category: category,
      balanceCents: balanceCents,
      createdAt: now,
      updatedAt: now,
    );
    await db.insert('asset_accounts', account.toMap());
    return account;
  }

  Future<AssetAccount> updateAssetAccount({
    required String id,
    required String name,
    required AssetKind kind,
    required String category,
    required int balanceCents,
    int? nowMs,
  }) async {
    _checkAssetInput(name: name, balanceCents: balanceCents);
    final existing = await assetAccountById(id);
    if (existing == null) {
      throw StateError('资产不存在或已被删除');
    }
    final updated = AssetAccount(
      id: id,
      name: name.trim(),
      kind: kind,
      category: category,
      balanceCents: balanceCents,
      createdAt: existing.createdAt,
      updatedAt: nowMs ?? DateTime.now().millisecondsSinceEpoch,
    );
    await db.update('asset_accounts', updated.toMap(),
        where: 'id = ?', whereArgs: [id]);
    return updated;
  }

  Future<void> deleteAssetAccount(String id) async {
    await db.delete('asset_accounts', where: 'id = ?', whereArgs: [id]);
  }

  void _checkAssetInput({required String name, required int balanceCents}) {
    final trimmed = name.trim();
    if (trimmed.isEmpty) throw ArgumentError('请输入名称');
    if (trimmed.length > 20) throw ArgumentError('名称最多 20 个字');
    if (balanceCents < 0) {
      throw ArgumentError.value(balanceCents, 'balanceCents', 'must be >= 0');
    }
    if (balanceCents > kMaxAssetBalanceCents) {
      throw ArgumentError('金额超出可记录范围');
    }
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
