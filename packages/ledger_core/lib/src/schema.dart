import 'package:sqflite_common/sqlite_api.dart';

/// Current local schema version. All timestamps are local milliseconds since
/// epoch. Amounts are integer cents. Deletes are soft (`deleted_at`) so that
/// they can be synced to family members.
///
/// v2 adds local `budgets`: monthly / yearly spending targets per ledger.
/// v3 adds local `asset_accounts`: personal assets / liabilities (device-only).
const int kSchemaVersion = 3;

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
}

/// Idempotent so it can be used both by a fresh install and by the v1 -> v2
/// upgrade of an existing local database.
Future<void> createBudgetsTable(DatabaseExecutor db) async {
  await db.execute('''
    CREATE TABLE IF NOT EXISTS budgets (
      ledger_id TEXT NOT NULL,
      period TEXT NOT NULL,
      period_key TEXT NOT NULL,
      amount_cents INTEGER NOT NULL CHECK (amount_cents > 0),
      updated_at INTEGER NOT NULL,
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

Future<bool> tableExists(DatabaseExecutor db, String name) async {
  final rows = await db.query('sqlite_master',
      columns: ['name'], where: 'type = ? AND name = ?', whereArgs: ['table', name]);
  return rows.isNotEmpty;
}
