import 'package:flutter_test/flutter_test.dart';
import 'package:ledger_app/services/family_change_detector.dart';
import 'package:ledger_core/ledger_core.dart';

const _self = 'u-self';
const _wife = 'u-wife';
const _mom = 'u-mom';

LedgerEntry _entry(
  String id, {
  String createdBy = _wife,
  String payerName = '小美',
  EntryType type = EntryType.expense,
  int amountCents = 3250,
  String category = 'food',
  int updatedAt = 100,
  int? deletedAt,
}) =>
    LedgerEntry(
      id: id,
      ledgerId: 'ledger-1',
      createdBy: createdBy,
      payerId: createdBy,
      payerName: payerName,
      type: type,
      amountCents: amountCents,
      category: category,
      note: '',
      occurredAt: 1000,
      createdAt: 1000,
      updatedAt: updatedAt,
      deletedAt: deletedAt,
    );

FamilyMember _member(String userId, String name) => FamilyMember(
      familyId: 'family-1',
      userId: userId,
      displayName: name,
      role: 'member',
      joinedAt: 1000,
    );

FamilySnapshot _snap({
  List<LedgerEntry> entries = const [],
  List<FamilyMember> members = const [],
}) =>
    FamilySnapshot.from(entries: entries, members: members);

FamilyUpdateSummary _detect(FamilySnapshot before, FamilySnapshot after) =>
    FamilyChangeDetector.detect(before: before, after: after, selfUserId: _self);

void main() {
  group('FamilyChangeDetector', () {
    test('reports a new member but never the current user', () {
      final s = _detect(
        _snap(members: [_member(_self, '我'), _member(_wife, '小美')]),
        _snap(members: [
          _member(_self, '我'),
          _member(_wife, '小美'),
          _member(_mom, '妈妈'),
        ]),
      );
      expect(s.changes, hasLength(1));
      expect(s.changes.single.kind, FamilyChangeKind.memberJoined);
      expect(s.changes.single.message, '新成员加入：妈妈');
    });

    test('reports an entry added by another member', () {
      final s = _detect(
        _snap(entries: [_entry('a')]),
        _snap(entries: [
          _entry('a'),
          _entry('b', payerName: '爸爸', amountCents: 12800, category: 'shopping'),
        ]),
      );
      expect(s.changes, hasLength(1));
      expect(s.changes.single.kind, FamilyChangeKind.entryAdded);
      expect(s.changes.single.message, '爸爸 记了一笔：购物 支出 ¥128.00');
    });

    test('uses 收入 for income entries', () {
      final s = _detect(
        _snap(entries: [_entry('a')]),
        _snap(entries: [
          _entry('a'),
          _entry('b', type: EntryType.income, category: 'salary', amountCents: 500000),
        ]),
      );
      expect(s.changes.single.message, '小美 记了一笔：工资 收入 ¥5,000.00');
    });

    test('ignores entries created by the current user', () {
      final s = _detect(
        _snap(entries: [_entry('a')]),
        _snap(entries: [
          _entry('a'),
          _entry('mine', createdBy: _self, payerName: '我'),
          _entry('mine-edited', createdBy: _self, updatedAt: 5),
        ]),
      );
      expect(s.isEmpty, isTrue);
    });

    test('ignores own edits to an existing entry', () {
      final s = _detect(
        _snap(entries: [
          _entry('a', createdBy: _self, payerName: '我', updatedAt: 100),
        ]),
        _snap(entries: [
          _entry('a', createdBy: _self, payerName: '我', updatedAt: 200,
              amountCents: 999),
        ]),
      );
      expect(s.isEmpty, isTrue);
    });

    test('reports an edited entry only when updatedAt advanced', () {
      final same = _detect(
        _snap(entries: [_entry('a', updatedAt: 100, amountCents: 100)]),
        _snap(entries: [_entry('a', updatedAt: 100, amountCents: 250)]),
      );
      expect(same.isEmpty, isTrue);

      final edited = _detect(
        _snap(entries: [_entry('a', updatedAt: 100, amountCents: 100)]),
        _snap(entries: [_entry('a', updatedAt: 200, amountCents: 250)]),
      );
      expect(edited.changes.single.kind, FamilyChangeKind.entryEdited);
      expect(edited.changes.single.message, '小美 修改了一笔：餐饮 ¥2.50');
    });

    test('reports a soft-deleted entry using its previous content', () {
      final s = _detect(
        _snap(entries: [_entry('a', updatedAt: 100, amountCents: 3250)]),
        _snap(entries: [_entry('a', updatedAt: 200, deletedAt: 200)]),
      );
      expect(s.changes.single.kind, FamilyChangeKind.entryDeleted);
      expect(s.changes.single.message, '小美 删除了一笔：餐饮 ¥32.50');
    });

    test('does not report an entry that was already deleted', () {
      final s = _detect(
        _snap(entries: [_entry('a', deletedAt: 100)]),
        _snap(entries: [_entry('a', deletedAt: 100)]),
      );
      expect(s.isEmpty, isTrue);
    });

    test('does not report newly pulled entries that were already deleted', () {
      final s = _detect(
        _snap(entries: [_entry('a')]),
        _snap(entries: [
          _entry('a'),
          _entry('gone', deletedAt: 200, updatedAt: 200),
        ]),
      );
      expect(s.isEmpty, isTrue);
    });

    test('falls back to the member name or 家人 when payerName is empty', () {
      final s = _detect(
        _snap(entries: [_entry('a')], members: [_member(_wife, '小美')]),
        _snap(
          entries: [
            _entry('a'),
            _entry('b', payerName: '', updatedAt: 100),
          ],
          members: [_member(_wife, '小美')],
        ),
      );
      expect(s.changes.single.message, '小美 记了一笔：餐饮 支出 ¥32.50');

      final anon = _detect(
        _snap(entries: [_entry('a')]),
        _snap(entries: [_entry('a'), _entry('b', payerName: '')]),
      );
      expect(anon.changes.single.message, startsWith('家人 记了一笔：'));
    });

    test('suppressing a first sync is the caller\'s baseline decision', () {
      // The detector itself is stateless: it reports every difference it is
      // given. AppState skips detection on a ledger's baseline sync.
      final before = _snap(entries: [_entry('a')]);
      final after = _snap(
        entries: [_entry('a'), _entry('b')],
        members: [_member(_self, '我'), _member(_wife, '小美')],
      );
      final s = _detect(before, after);
      expect(s.changes.map((c) => c.kind), [
        FamilyChangeKind.memberJoined,
        FamilyChangeKind.entryAdded,
      ]);
    });

    test('aggregates at most three detail lines plus a remainder count', () {
      final before = [_entry('a')];
      final after = [
        ...before,
        _entry('b'),
        _entry('c'),
        _entry('d'),
        _entry('e'),
        _entry('f'),
      ];
      final s = _detect(_snap(entries: before), _snap(entries: after));
      expect(s.changes, hasLength(5));
      final body = s.body;
      expect(body.split('\n'), hasLength(4));
      expect(body.split('\n').last, '…还有 2 项更新');
      expect(FamilyUpdateSummary.title, '家庭账本更新');
    });

    test('members and entries changed together are listed together', () {
      final s = _detect(
        _snap(entries: [_entry('a')], members: [_member(_self, '我')]),
        _snap(
          entries: [_entry('a'), _entry('b')],
          members: [_member(_self, '我'), _member(_mom, '妈妈')],
        ),
      );
      expect(s.body.split('\n'), [
        '新成员加入：妈妈',
        '小美 记了一笔：餐饮 支出 ¥32.50',
      ]);
    });
  });
}