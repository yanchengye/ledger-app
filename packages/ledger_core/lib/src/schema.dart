import 'package:sqflite_common/sqlite_api.dart';

/// Current local schema version. All timestamps are local milliseconds since
/// epoch. Amounts are integer cents. Deletes are soft (`deleted_at`) so that
/// they can be synced to family members.
///
/// v2 adds local `budgets`: monthly / yearly spending targets per ledger.
/// v3 adds local `asset_accounts`: personal assets / liabilities (device-only).
/// v4 adds cloud sync support: `budgets` gain `dirty` (local changes waiting
/// to be uploaded), and `avatar_cache` stores other members' base64 avatars.
const int kSchemaVersion = 4;

Future<void> createSchema(DatabaseExecutor db) async {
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
  await db.execute('''
    CREATE TABLE entries (
      id TEXT PRIMARY KEY,
      ledger_id TEXT NOT NULL,
      created_by TEXT NOT NULL,
      payer_id TEXT NOT NULL,
      payer_name TEXT NOT NULL DEFAULT '',
      type TEXT NOT NULL,
      amount_cents INTEGER NOT NULL CHECK (amount_cents > 0),
      category TEXT NOT NULL,
      note TEXT NOT NULL DEFAULT '',
      occurred_at INTEGER NOT NULL,
      created_at INTEGER NOT NULL,
      updated_at INTEGER NOT NULL,
      deleted_at INTEGER,
      sync_state TEXT NOT NULL DEFAULT 'local'
    )
  ''');
  await db.execute(
      'CREATE INDEX idx_entries_ledger_occurred ON entries(ledger_id, occurred_at DESC)');
  await db.execute('CREATE INDEX idx_entries_updated ON entries(updated_at)');
  await db.execute('''
    CREATE TABLE family_members (
      family_id TEXT NOT NULL,
      user_id TEXT NOT NULL,
      display_name TEXT NOT NULL DEFAULT '',
      role TEXT NOT NULL DEFAULT 'member',
      joined_at INTEGER NOT NULL,
      PRIMARY KEY (family_id, user_id)
    )
  ''');
  await db.execute('''
    CREATE TABLE invite_codes (
      code TEXT PRIMARY KEY,
      family_id TEXT NOT NULL,
      expires_at INTEGER NOT NULL,
      revoked INTEGER NOT NULL DEFAULT 0
    )
  ''');
  await db.execute('''
    CREATE TABLE app_meta (
      key TEXT PRIMARY KEY,
      value TEXT
    )
  ''');
  await createBudgetsTable(db);
  await createAssetAccountsTable(db);
  await createAvatarCacheTable(db);
}

/// Idempotent so it can be used both by a fresh install and by the v1 -> v2
/// upgrade of an existing local database.
Future<void> createBudgetsTable(DatabaseExecutor db) async {
  await db.execute('''
    CREATE TABLE IF NOT EXISTS budgets (
      ledger_id TEXT NOT NULL,
      period TEXT NOT NULL,
      period_key TEXT NOT NULL,
      -- NULL is a sync tombstone (the target was cleared); personal ledgers
      -- simply delete their row instead.
      amount_cents INTEGER CHECK (amount_cents IS NULL OR amount_cents > 0),
      updated_at INTEGER NOT NULL,
      dirty INTEGER NOT NULL DEFAULT 0,
      PRIMARY KEY (ledger_id, period, period_key)
    )
  ''');
}

/// Idempotent so it can be used both by a fresh install and by the v2 -> v3
/// upgrade of an existing local database.
Future<void> createAssetAccountsTable(DatabaseExecutor db) async {
  await db.execute('''
    CREATE TABLE IF NOT EXISTS asset_accounts (
      id TEXT PRIMARY KEY,
      name TEXT NOT NULL,
      kind TEXT NOT NULL CHECK (kind IN ('asset', 'liability')),
      category TEXT NOT NULL,
      balance_cents INTEGER NOT NULL CHECK (balance_cents >= 0),
      created_at INTEGER NOT NULL,
      updated_at INTEGER NOT NULL
    )
  ''');
}

/// v3 -> v4: budgets become syncable for family ledgers. The table is rebuilt
/// so `amount_cents` can be NULL (a cleared target is synced as a tombstone)
/// and `dirty` marks unsent local edits. `updated_at` keeps its meaning.
/// Existing targets are preserved.
Future<void> upgradeBudgetsForSync(DatabaseExecutor db) async {
  final cols = await db.rawQuery('PRAGMA table_info(budgets)');
  final names = cols.map((c) => c['name'] as String).toSet();
  final amountCol = cols.firstWhere(
    (c) => c['name'] == 'amount_cents',
    orElse: () => const <String, Object?>{},
  );
  final needsRebuild = names.isEmpty ||
      !names.contains('dirty') ||
      ((amountCol['notnull'] as num?)?.toInt() ?? 0) != 0;
  if (!needsRebuild) return;
  await db.execute('ALTER TABLE budgets RENAME TO budgets_v3_old');
  await createBudgetsTable(db);
  final oldHasDirty = names.contains('dirty');
  await db.execute('''
    INSERT OR REPLACE INTO budgets (ledger_id, period, period_key, amount_cents, updated_at, dirty)
    SELECT ledger_id, period, period_key, amount_cents, updated_at,
           ${oldHasDirty ? 'dirty' : '0'}
    FROM budgets_v3_old
  ''');
  await db.execute('DROP TABLE budgets_v3_old');
  // Family targets created before sync existed only lived on this device.
  // Mark them as pending so the first sync uploads them to the shared family
  // target instead of leaving them local forever (or losing them when another
  // member already set a shared target).
  if (await tableExists(db, 'ledgers')) {
    await db.execute('''
      UPDATE budgets SET dirty = 1
      WHERE ledger_id IN (SELECT id FROM ledgers WHERE kind = 'family')
    ''');
  }
}

/// v3 -> v4: local cache of family members' avatars (base64 text).
Future<void> createAvatarCacheTable(DatabaseExecutor db) async {
  await db.execute('''
    CREATE TABLE IF NOT EXISTS avatar_cache (
      user_id TEXT PRIMARY KEY,
      avatar_base64 TEXT NOT NULL DEFAULT '',
      updated_at INTEGER NOT NULL DEFAULT 0
    )
  ''');
}

Future<bool> tableExists(DatabaseExecutor db, String name) async {
  final rows = await db.query('sqlite_master',
      columns: ['name'], where: 'type = ? AND name = ?', whereArgs: ['table', name]);
  return rows.isNotEmpty;
}
