/// Local caches for data owned by the cloud account:
///  * family ledger budgets (monthly / yearly targets shared by all members)
///  * other members' avatars (base64), so family pages can show them offline.
///
/// All timestamps are local milliseconds since epoch; amounts are integer cents.
library;

class FamilyBudget {
  const FamilyBudget({
    required this.ledgerId,
    required this.period,
    required this.periodKey,
    this.amountCents,
    required this.updatedAt,
    this.dirty = false,
  });

  final String ledgerId;

  /// 'month' (`periodKey` = `YYYY-MM`) or 'year' (`periodKey` = `YYYY`).
  final String period;
  final String periodKey;

  /// Target in cents; null means the target has been cleared (tombstone).
  final int? amountCents;

  /// Server timestamp of the last accepted change (0 for never-synced edits).
  final int updatedAt;

  /// True when the local change has not been uploaded yet.
  final bool dirty;

  bool get isCleared => amountCents == null;

  FamilyBudget copyWith({
    int? amountCents,
    bool clearAmount = false,
    int? updatedAt,
    bool? dirty,
  }) =>
      FamilyBudget(
        ledgerId: ledgerId,
        period: period,
        periodKey: periodKey,
        amountCents: clearAmount ? null : (amountCents ?? this.amountCents),
        updatedAt: updatedAt ?? this.updatedAt,
        dirty: dirty ?? this.dirty,
      );

  Map<String, Object?> toMap() => {
        'ledger_id': ledgerId,
        'period': period,
        'period_key': periodKey,
        'amount_cents': amountCents,
        'updated_at': updatedAt,
        'dirty': dirty ? 1 : 0,
      };

  factory FamilyBudget.fromMap(Map<String, Object?> m) => FamilyBudget(
        ledgerId: m['ledger_id'] as String,
        period: m['period'] as String,
        periodKey: m['period_key'] as String,
        amountCents: (m['amount_cents'] as num?)?.toInt(),
        updatedAt: (m['updated_at'] as num?)?.toInt() ?? 0,
        dirty: ((m['dirty'] as num?)?.toInt() ?? 0) == 1,
      );

  @override
  String toString() =>
      'FamilyBudget($ledgerId, $period/$periodKey, $amountCents, upd=$updatedAt, dirty=$dirty)';
}

/// Cached base64 avatar of one user (other than the current user, or the
/// current user's own fallback cache).
class CachedAvatar {
  const CachedAvatar({
    required this.userId,
    required this.avatarBase64,
    required this.updatedAt,
  });

  final String userId;
  final String avatarBase64;
  final int updatedAt;

  Map<String, Object?> toMap() => {
        'user_id': userId,
        'avatar_base64': avatarBase64,
        'updated_at': updatedAt,
      };

  factory CachedAvatar.fromMap(Map<String, Object?> m) => CachedAvatar(
        userId: m['user_id'] as String,
        avatarBase64: (m['avatar_base64'] as String?) ?? '',
        updatedAt: (m['updated_at'] as num?)?.toInt() ?? 0,
      );
}
