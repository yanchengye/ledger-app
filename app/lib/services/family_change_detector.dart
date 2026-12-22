import 'package:ledger_core/ledger_core.dart';

/// Kind of update another family member made since the previous sync.
enum FamilyChangeKind { memberJoined, entryAdded, entryEdited, entryDeleted }

/// One human-readable update discovered between two sync snapshots.
class FamilyChange {
  const FamilyChange({required this.kind, required this.message});

  final FamilyChangeKind kind;
  final String message;
}

/// Immutable view of the locally stored state of one family ledger at a point
/// in time. Entries include soft-deleted rows so deletions can be detected.
class FamilySnapshot {
  FamilySnapshot({
    required Map<String, LedgerEntry> entries,
    required Map<String, FamilyMember> members,
  })  : entries = Map.unmodifiable(entries),
        members = Map.unmodifiable(members);

  factory FamilySnapshot.from({
    required Iterable<LedgerEntry> entries,
    required Iterable<FamilyMember> members,
  }) =>
      FamilySnapshot(
        entries: {for (final e in entries) e.id: e},
        members: {for (final m in members) m.userId: m},
      );

  final Map<String, LedgerEntry> entries;
  final Map<String, FamilyMember> members;

  bool get hasNoEntries => entries.isEmpty;
}

/// Aggregated notification content for one sync: a fixed title plus a short
/// body with at most [maxLines] detail lines.
class FamilyUpdateSummary {
  const FamilyUpdateSummary(this.changes);

  static const String title = '家庭账本更新';

  /// Maximum number of detail lines shown in the notification body.
  static const int maxLines = 3;

  final List<FamilyChange> changes;

  bool get isEmpty => changes.isEmpty;
  bool get isNotEmpty => changes.isNotEmpty;

  /// The first [maxLines] detail lines; extra changes are folded into a
  /// trailing count line so the notification stays compact.
  String get body {
    final lines = [for (final c in changes.take(maxLines)) c.message];
    final rest = changes.length - maxLines;
    if (rest > 0) lines.add('…还有 $rest 项更新');
    return lines.join('\n');
  }
}

/// Pure, database-free change detection. Compares the snapshot taken before a
/// pull with the one taken after it and describes what OTHER members changed.
/// The current user's own entries and memberships are never reported.
class FamilyChangeDetector {
  const FamilyChangeDetector._();

  static FamilyUpdateSummary detect({
    required FamilySnapshot before,
    required FamilySnapshot after,
    required String selfUserId,
  }) {
    final changes = <FamilyChange>[];

    // 1. Members present after the pull but not before (never the current
    //    user, e.g. after the local user just joined or renamed themselves).
    for (final m in after.members.values) {
      if (m.userId == selfUserId || before.members.containsKey(m.userId)) {
        continue;
      }
      final name = m.displayName.trim();
      changes.add(FamilyChange(
        kind: FamilyChangeKind.memberJoined,
        message: '新成员加入：${name.isEmpty ? '新成员' : name}',
      ));
    }

    // 2. Entries: new rows, soft deletions and edits, all attributed to the
    //    member who created the entry (not the current user).
    for (final e in after.entries.values) {
      final old = before.entries[e.id];
      if (old == null) {
        if (e.isDeleted || e.createdBy == selfUserId) continue;
        final type = e.type == EntryType.income ? '收入' : '支出';
        changes.add(FamilyChange(
          kind: FamilyChangeKind.entryAdded,
          message:
              '${_actor(e, after)} 记了一笔：${categoryLabel(e.category)} $type ¥${formatCents(e.amountCents)}',
        ));
        continue;
      }
      if (e.createdBy == selfUserId) continue;
      if (!old.isDeleted && e.isDeleted) {
        // Deleted rows are soft-deleted in place: report the entry as it was.
        final payer = _actor(old, after);
        changes.add(FamilyChange(
          kind: FamilyChangeKind.entryDeleted,
          message:
              '$payer 删除了一笔：${categoryLabel(old.category)} ¥${formatCents(old.amountCents)}',
        ));
      } else if (!e.isDeleted && e.updatedAt > old.updatedAt) {
        changes.add(FamilyChange(
          kind: FamilyChangeKind.entryEdited,
          message:
              '${_actor(e, after)} 修改了一笔：${categoryLabel(e.category)} ¥${formatCents(e.amountCents)}',
        ));
      }
    }

    return FamilyUpdateSummary(changes);
  }

  /// Display name shown in a notification. Prefers the payer name saved on
  /// the entry, then the member's current nickname, then a generic label.
  static String _actor(LedgerEntry e, FamilySnapshot after) {
    final payer = e.payerName.trim();
    if (payer.isNotEmpty) return payer;
    final memberName = after.members[e.createdBy]?.displayName.trim() ?? '';
    if (memberName.isNotEmpty) return memberName;
    return '家人';
  }
}
