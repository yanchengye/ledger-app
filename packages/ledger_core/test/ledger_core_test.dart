import 'package:ledger_core/ledger_core.dart';
import 'package:test/test.dart';

void main() {
  group('parseCents', () {
    test('accepts integer and decimal amounts', () {
      expect(parseCents('12'), 1200);
      expect(parseCents('12.3'), 1230);
      expect(parseCents('12.34'), 1234);
      expect(parseCents('0.01'), 1);
      expect(parseCents('1,234.50'), 123450);
      expect(parseCents(' 25.00 '), 2500);
    });

    test('rejects invalid input', () {
      expect(parseCents(''), isNull);
      expect(parseCents('0'), isNull);
      expect(parseCents('0.00'), isNull);
      expect(parseCents('-5'), isNull);
      expect(parseCents('12.345'), isNull);
      expect(parseCents('abc'), isNull);
      expect(parseCents('1.2.3'), isNull);
      expect(parseCents('10.'), isNull);
      expect(parseCents('99999999'), isNull);
      expect(parseCents('9999999.99'), 999999999);
    });

    test('money arithmetic stays exact', () {
      final a = parseCents('0.10')!;
      final b = parseCents('0.20')!;
      expect(a + b, 30);
      expect(formatCents(a + b), '0.30');
    });
  });

  group('formatCents', () {
    test('groups thousands and pads decimals', () {
      expect(formatCents(525380), '5,253.80');
      expect(formatCents(5), '0.05');
      expect(formatCents(100000), '1,000.00');
      expect(formatCents(-2500), '-25.00');
      expect(formatCents(123456789), '1,234,567.89');
    });

    test('signed formatting', () {
      expect(formatSignedCents(771360), '+7,713.60');
      expect(formatSignedCents(-2500), '-25.00');
      expect(formatSignedCents(0), '0.00');
    });
  });

  group('amount keypad', () {
    test('builds valid buffers only', () {
      var s = '';
      for (final k in ['0', '.', '2', '5']) {
        s = appendAmountKey(s, k);
      }
      expect(s, '0.25');
      expect(appendAmountKey('0.25', '1'), '0.25'); // max two decimals
      expect(appendAmountKey('0', '5'), '5'); // leading zero collapses
      expect(appendAmountKey('1.5', '.'), '1.5');
      expect(appendAmountKey('12', '.'), '12.');
      expect(appendAmountKey('', '.'), '0.');
      expect(appendAmountKey('1234567', '8'), '1234567'); // max 7 whole digits
      expect(appendAmountKey('0', '3'), '3');
    });

    test('backspace removes one character', () {
      expect(backspaceAmount('12.3'), '12.');
      expect(backspaceAmount(''), '');
    });
  });

  group('validation messages', () {
    test('empty and negative produce messages', () {
      expect(validateAmountText(''), '请输入金额');
      expect(validateAmountText('-1'), '金额不能为负数');
      expect(validateAmountText('abc'), contains('0.01'));
      expect(validateAmountText('12.50'), isNull);
    });
  });

  group('stats', () {
    LedgerEntry e(
      String id,
      EntryType type,
      int cents, {
      String payer = 'u1',
      String category = 'food',
      int? deletedAt,
    }) =>
        LedgerEntry(
          id: id,
          ledgerId: 'L',
          createdBy: payer,
          payerId: payer,
          payerName: payer == 'u1' ? '我' : '她',
          type: type,
          amountCents: cents,
          category: category,
          note: '',
          occurredAt: 0,
          createdAt: 0,
          updatedAt: 0,
          deletedAt: deletedAt,
        );

    test('summary adds expenses and incomes separately', () {
      final s = summarize([
        e('1', EntryType.expense, 2500),
        e('2', EntryType.expense, 3200, category: 'shopping'),
        e('3', EntryType.income, 1300000, category: 'salary'),
      ]);
      expect(s.expenseCents, 5700);
      expect(s.incomeCents, 1300000);
      expect(s.balanceCents, 1294300);
    });

    test('deleted entries are ignored', () {
      final s = summarize([
        e('1', EntryType.expense, 2500),
        e('2', EntryType.expense, 3200, deletedAt: 5),
      ]);
      expect(s.expenseCents, 2500);
    });

    test('category totals sorted and grouped', () {
      final list = expenseByCategory([
        e('1', EntryType.expense, 2500),
        e('2', EntryType.expense, 2000),
        e('3', EntryType.expense, 3200, category: 'shopping'),
        e('4', EntryType.income, 999, category: 'salary'),
      ]);
      expect(list.map((t) => t.category), ['food', 'shopping']);
      expect(list.first.amountCents, 4500);
      expect(list.first.count, 2);
    });

    test('payer totals group by payer', () {
      final list = expenseByPayer([
        e('1', EntryType.expense, 2500, payer: 'u1'),
        e('2', EntryType.expense, 3200, payer: 'u2'),
        e('3', EntryType.expense, 1000, payer: 'u1'),
      ]);
      expect(list.first.payerId, 'u1');
      expect(list.first.amountCents, 3500);
      expect(list.last.payerName, '她');
    });
  });

  group('permissions', () {
    const owner = FamilyMember(
        familyId: 'F', userId: 'u1', displayName: '我', role: 'owner', joinedAt: 0);
    const member = FamilyMember(
        familyId: 'F', userId: 'u2', displayName: '她', role: 'member', joinedAt: 0);
    const familyLedger = Ledger(
      id: 'L1',
      kind: 'family',
      name: '我们的小家',
      ownerId: 'u1',
      familyId: 'F',
      createdAt: 0,
      updatedAt: 0,
    );
    const personalLedger = Ledger(
      id: 'P1',
      kind: 'personal',
      name: '我的账本',
      ownerId: 'u1',
      createdAt: 0,
      updatedAt: 0,
    );
    LedgerEntry madeBy(String who) => LedgerEntry(
          id: 'e-$who',
          ledgerId: 'L1',
          createdBy: who,
          payerId: who,
          payerName: who,
          type: EntryType.expense,
          amountCents: 100,
          category: 'food',
          note: '',
          occurredAt: 0,
          createdAt: 0,
          updatedAt: 0,
        );

    test('members can create in the family ledger, outsiders cannot', () {
      final p = const Permissions(userId: 'u2', members: [owner, member]);
      expect(p.canCreateIn(familyLedger), isTrue);

      final outsider = const Permissions(userId: 'u3', members: [owner, member]);
      expect(outsider.canCreateIn(familyLedger), isFalse);
    });

    test('member edits own entry only; owner can edit all', () {
      final p = const Permissions(userId: 'u2', members: [owner, member]);
      expect(p.canEdit(familyLedger, madeBy('u2')), isTrue);
      expect(p.canEdit(familyLedger, madeBy('u1')), isFalse);

      final o = const Permissions(userId: 'u1', members: [owner, member]);
      expect(o.canEdit(familyLedger, madeBy('u2')), isTrue);
    });

    test('personal ledger is invisible to others', () {
      final p = const Permissions(userId: 'u2', members: [owner, member]);
      expect(p.canCreateIn(personalLedger), isFalse);
      expect(p.canEdit(personalLedger, madeBy('u1')), isFalse);
    });

    test('only the owner manages; only a plain member can leave', () {
      final o = const Permissions(userId: 'u1', members: [owner, member]);
      final p = const Permissions(userId: 'u2', members: [owner, member]);
      expect(o.canManageFamily(familyLedger), isTrue);
      expect(p.canManageFamily(familyLedger), isFalse);
      expect(p.canLeaveFamily(familyLedger), isTrue);
      expect(o.canLeaveFamily(familyLedger), isFalse);
    });
  });

  group('invite codes', () {
    test('normalises and generates unambiguous codes', () {
      expect(normalizeInviteCode(' k7m2 qx '), 'K7M2QX');
      final codes = List.generate(50, (_) => newInviteCode());
      expect(codes.every((c) => RegExp(r'^[A-HJ-NP-Z2-9]{6}$').hasMatch(c)), isTrue);
      expect(codes.toSet().length, greaterThan(40));
    });
  });
}