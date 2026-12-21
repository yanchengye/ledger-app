import 'models.dart';

/// Permission rules that mirror the Postgres RLS policies for the family
/// ledger. The UI asks these before showing edit/delete actions; the server
/// enforces the same rules again and is the source of truth.
class Permissions {
  const Permissions({required this.userId, required this.members});

  final String userId;
  final List<FamilyMember> members;

  FamilyMember? _me(String familyId) {
    for (final m in members) {
      if (m.familyId == familyId && m.userId == userId) return m;
    }
    return null;
  }

  bool isMember(String familyId) => _me(familyId) != null;

  bool isOwner(String familyId) => _me(familyId)?.isOwner ?? false;

  /// Everyone in a family can add entries to the family ledger.
  bool canCreateIn(Ledger ledger) {
    if (ledger.isFamily) {
      return ledger.familyId != null && isMember(ledger.familyId!);
    }
    return ledger.ownerId == userId;
  }

  /// A member can edit/delete their own entries; the family owner can manage
  /// all entries in the family ledger. Personal ledger: only its owner.
  bool canEdit(Ledger ledger, LedgerEntry entry) {
    if (entry.ledgerId != ledger.id) return false;
    if (ledger.isFamily) {
      final familyId = ledger.familyId;
      if (familyId == null || !isMember(familyId)) return false;
      return entry.createdBy == userId || isOwner(familyId);
    }
    return ledger.ownerId == userId;
  }

  /// Owner can rename, invite, revoke invites, remove members and dissolve.
  bool canManageFamily(Ledger ledger) =>
      ledger.isFamily && ledger.familyId != null && isOwner(ledger.familyId!);

  /// A non-owner member may leave. The owner must transfer or dissolve first.
  bool canLeaveFamily(Ledger ledger) =>
      ledger.isFamily &&
      ledger.familyId != null &&
      isMember(ledger.familyId!) &&
      !isOwner(ledger.familyId!);
}