import 'package:ledger_core/ledger_core.dart';

/// A signed-in cloud account.
class CloudUser {
  const CloudUser({required this.id, this.email, this.displayName});

  final String id;
  final String? email;
  final String? displayName;
}

class CloudException implements Exception {
  CloudException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Project-wide database usage reported by Supabase (not per-account data).
class DatabaseUsage {
  const DatabaseUsage({required this.usedBytes, required this.quotaBytes});

  /// Size of the whole Supabase project database, in bytes.
  final int usedBytes;

  /// Database allowance shown in the capacity bar, in bytes.
  final int quotaBytes;

  double get ratio => quotaBytes <= 0 ? 0 : usedBytes / quotaBytes;
}

/// The optional cloud layer. When Supabase is not configured the app runs in
/// pure local mode and `cloud` is null.
///
/// Implementations live in `supabase_cloud_sync.dart`; the UI only depends on
/// this interface.
abstract class CloudSync {
  /// Whether a Supabase URL + anon key are configured at build time.
  bool get isEnabled;

  CloudUser? get currentUser;

  /// Emits when the server reports a change relevant to the current user
  /// (Realtime insert/update on entries or members). The app responds by
  /// pulling incrementally. Never relied on as the only sync trigger.
  Stream<void> get onRemoteChange;

  Future<CloudUser> signInWithPassword(String email, String password);

  /// Creates an account. If email confirmation is required, the returned user
  /// may exist without an active session; the UI tells the user to confirm.
  Future<CloudUser> signUpWithPassword(
      String email, String password, String displayName);

  Future<void> signOut();

  /// Updates the signed-in account's display name (user metadata).
  Future<void> updateDisplayName(String displayName);

  /// Uploads the signed-in user's avatar as base64 JPEG text (empty = none)
  /// to the server profile table, readable by family members.
  Future<void> updateAvatar(String avatarBase64);

  /// Reads the avatars visible to the current user: their own profile plus
  /// the profiles of people sharing a family ledger with them.
  Future<List<CachedAvatar>> pullAvatars();

  /// Family ledger monthly / yearly targets stored on the server.
  Future<List<FamilyBudget>> pullFamilyBudgets(List<String> ledgerIds);

  /// Inserts or updates one family budget row and returns the stored row with
  /// the server authoritative timestamp.
  Future<FamilyBudget> upsertFamilyBudget(FamilyBudget budget);

  /// Uploads one entry (insert or update, keyed by id).
  Future<void> upsertEntry(LedgerEntry entry);

  /// Downloads entries for a ledger whose `updated_at` is greater than
  /// [sinceUpdatedAt] (0 = everything), newest first.
  Future<List<LedgerEntry>> pullEntries(String ledgerId, {int sinceUpdatedAt = 0});

  /// All family ledgers the signed-in user can access. Used after signing in
  /// on a new device, and to discover families joined on another device.
  Future<List<Ledger>> pullLedgers();

  Future<void> upsertLedger(Ledger ledger);

  Future<void> upsertMember(FamilyMember member);

  /// Updates this user's own display name in one family's member list.
  /// Plain members are allowed to change their own name (RLS update policy).
  Future<void> updateMemberDisplayName(
    String familyId,
    String userId,
    String displayName,
  );

  Future<List<FamilyMember>> pullMembers(String familyId);

  /// Moves a locally-created family to the cloud (ledger + owner membership).
  Future<void> createFamilyRemote(Ledger ledger, FamilyMember owner);

  /// Returns a fresh 6-char invite code valid for 24 hours.
  Future<String> createInvite(String familyId);

  /// Redeems an invite code via the `join_family` SQL function. Returns the
  /// family ledger row (created on the server if missing).
  Future<Ledger> joinFamily(String code);

  Future<void> removeMember(String familyId, String userId);

  Future<void> leaveFamily(String familyId);

  /// Family owner only: permanently deletes the family ledger on the server
  /// (members, entries, invites and the ledger row itself).
  Future<void> deleteFamily(String familyId);

  /// Whole-project database usage for the capacity bar on the Mine page.
  /// Reads the `get_database_usage` SQL function in supabase/schema.sql.
  Future<DatabaseUsage> fetchDatabaseUsage();

  /// Registers this device's Huawei push token for the signed-in account,
  /// so family updates can be delivered even when the app is closed.
  Future<void> registerPushToken(String token);

  /// Removes a Huawei push token previously registered by this account.
  Future<void> unregisterPushToken(String token);

  /// Asks the server (Edge Function push-send) to notify the other members
  /// of the family ledgers about these freshly uploaded entries / deletions.
  /// [changed] carries the ids of the new, edited and soft-deleted entries;
  /// the server reads the authoritative rows itself before sending.
  Future<void> notifyFamilyEntryChanges(List<String> changedEntryIds);
}
