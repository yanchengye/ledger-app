/// Domain models shared by the local store, the UI and the optional cloud sync.
library;

enum EntryType { expense, income }

extension EntryTypeX on EntryType {
  static EntryType fromName(String value) =>
      value == 'income' ? EntryType.income : EntryType.expense;

  String get wire => name;

  bool get isExpense => this == EntryType.expense;
}

class Ledger {
  const Ledger({
    required this.id,
    required this.kind,
    required this.name,
    required this.ownerId,
    required this.createdAt,
    required this.updatedAt,
    this.familyId,
    this.deletedAt,
  });

  final String id;

  /// 'personal' or 'family'.
  final String kind;
  final String name;
  final String ownerId;
  final String? familyId;
  final int createdAt;
  final int updatedAt;
  final int? deletedAt;

  bool get isFamily => kind == 'family';

  Ledger copyWith({String? name, int? updatedAt, int? deletedAt}) => Ledger(
        id: id,
        kind: kind,
        name: name ?? this.name,
        ownerId: ownerId,
        familyId: familyId,
        createdAt: createdAt,
        updatedAt: updatedAt ?? this.updatedAt,
        deletedAt: deletedAt ?? this.deletedAt,
      );

  Map<String, Object?> toMap() => {
        'id': id,
        'kind': kind,
        'name': name,
        'owner_id': ownerId,
        'family_id': familyId,
        'created_at': createdAt,
        'updated_at': updatedAt,
        'deleted_at': deletedAt,
      };

  factory Ledger.fromMap(Map<String, Object?> m) => Ledger(
        id: m['id'] as String,
        kind: m['kind'] as String,
        name: m['name'] as String,
        ownerId: m['owner_id'] as String,
        familyId: m['family_id'] as String?,
        createdAt: m['created_at'] as int,
        updatedAt: m['updated_at'] as int,
        deletedAt: m['deleted_at'] as int?,
      );
}

class LedgerEntry {
  const LedgerEntry({
    required this.id,
    required this.ledgerId,
    required this.createdBy,
    required this.payerId,
    required this.payerName,
    required this.type,
    required this.amountCents,
    required this.category,
    required this.note,
    required this.occurredAt,
    required this.createdAt,
    required this.updatedAt,
    this.deletedAt,
    this.syncState = SyncState.local,
  });

  final String id;
  final String ledgerId;
  final String createdBy;
  final String payerId;
  final String payerName;
  final EntryType type;

  /// Always an integer number of cents, strictly greater than zero.
  final int amountCents;

  /// Category key from `categories.dart`, e.g. `food`.
  final String category;
  final String note;

  /// When the expense happened (local milliseconds since epoch).
  final int occurredAt;
  final int createdAt;
  final int updatedAt;
  final int? deletedAt;

  /// 'local' (personal, never uploaded), 'dirty' (needs upload), 'synced'.
  final SyncState syncState;

  bool get isDeleted => deletedAt != null;

  LedgerEntry copyWith({
    String? payerId,
    String? payerName,
    EntryType? type,
    int? amountCents,
    String? category,
    String? note,
    int? occurredAt,
    int? updatedAt,
    int? deletedAt,
    bool clearDeletedAt = false,
    SyncState? syncState,
  }) =>
      LedgerEntry(
        id: id,
        ledgerId: ledgerId,
        createdBy: createdBy,
        payerId: payerId ?? this.payerId,
        payerName: payerName ?? this.payerName,
        type: type ?? this.type,
        amountCents: amountCents ?? this.amountCents,
        category: category ?? this.category,
        note: note ?? this.note,
        occurredAt: occurredAt ?? this.occurredAt,
        createdAt: createdAt,
        updatedAt: updatedAt ?? this.updatedAt,
        deletedAt: clearDeletedAt ? null : (deletedAt ?? this.deletedAt),
        syncState: syncState ?? this.syncState,
      );

  Map<String, Object?> toMap() => {
        'id': id,
        'ledger_id': ledgerId,
        'created_by': createdBy,
        'payer_id': payerId,
        'payer_name': payerName,
        'type': type.wire,
        'amount_cents': amountCents,
        'category': category,
        'note': note,
        'occurred_at': occurredAt,
        'created_at': createdAt,
        'updated_at': updatedAt,
        'deleted_at': deletedAt,
        'sync_state': syncState.wire,
      };

  factory LedgerEntry.fromMap(Map<String, Object?> m) => LedgerEntry(
        id: m['id'] as String,
        ledgerId: m['ledger_id'] as String,
        createdBy: m['created_by'] as String,
        payerId: m['payer_id'] as String,
        payerName: (m['payer_name'] as String?) ?? '',
        type: EntryTypeX.fromName(m['type'] as String),
        amountCents: (m['amount_cents'] as num).toInt(),
        category: m['category'] as String,
        note: (m['note'] as String?) ?? '',
        occurredAt: (m['occurred_at'] as num).toInt(),
        createdAt: (m['created_at'] as num).toInt(),
        updatedAt: (m['updated_at'] as num).toInt(),
        deletedAt: (m['deleted_at'] as num?)?.toInt(),
        syncState: SyncStateX.fromName((m['sync_state'] as String?) ?? 'local'),
      );
}

enum SyncState { local, dirty, synced }

extension SyncStateX on SyncState {
  static SyncState fromName(String v) => switch (v) {
        'dirty' => SyncState.dirty,
        'synced' => SyncState.synced,
        _ => SyncState.local,
      };

  String get wire => name;
}

class FamilyMember {
  const FamilyMember({
    required this.familyId,
    required this.userId,
    required this.displayName,
    required this.role,
    required this.joinedAt,
  });

  final String familyId;
  final String userId;
  final String displayName;

  /// 'owner' or 'member'.
  final String role;
  final int joinedAt;

  bool get isOwner => role == 'owner';

  Map<String, Object?> toMap() => {
        'family_id': familyId,
        'user_id': userId,
        'display_name': displayName,
        'role': role,
        'joined_at': joinedAt,
      };

  factory FamilyMember.fromMap(Map<String, Object?> m) => FamilyMember(
        familyId: m['family_id'] as String,
        userId: m['user_id'] as String,
        displayName: (m['display_name'] as String?) ?? '',
        role: (m['role'] as String?) ?? 'member',
        joinedAt: (m['joined_at'] as num?)?.toInt() ?? 0,
      );
}

class InviteCode {
  const InviteCode({
    required this.code,
    required this.familyId,
    required this.expiresAt,
    this.revoked = false,
  });

  final String code;
  final String familyId;
  final int expiresAt;
  final bool revoked;

  bool isActiveAt(int now) => !revoked && expiresAt > now;
}