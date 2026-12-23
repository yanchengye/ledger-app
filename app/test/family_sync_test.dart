import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ledger_app/state/app_state.dart';
import 'package:ledger_app/sync/cloud_sync.dart';
import 'package:ledger_core/ledger_core.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// In-memory cloud used to verify AppState's budget and avatar sync logic
/// without network access.
class _FakeCloud implements CloudSync {
  _FakeCloud({CloudUser? user}) : _user = user;

  CloudUser? _user;
  bool enabled = true;
  bool failAvatarUpload = false;
  DatabaseUsage? usage;
  bool usageFail = false;
  int _clock = 1000;

  final Map<String, FamilyBudget> budgets = {};
  final Map<String, CachedAvatar> profiles = {};

  @override
  bool get isEnabled => enabled;

  @override
  CloudUser? get currentUser => _user;

  @override
  Stream<void> get onRemoteChange => const Stream<void>.empty();

  int nextClock() => ++_clock;

  void putBudget(String ledgerId, String period, String key, int? cents) {
    budgets['$ledgerId|$period|$key'] = FamilyBudget(
      ledgerId: ledgerId,
      period: period,
      periodKey: key,
      amountCents: cents,
      updatedAt: nextClock(),
    );
  }

  @override
  Future<void> updateAvatar(String avatarBase64) async {
    if (failAvatarUpload) throw CloudException('network down');
    if (_user == null) throw CloudException('请先登录');
    profiles[_user!.id] = CachedAvatar(
      userId: _user!.id,
      avatarBase64: avatarBase64,
      updatedAt: nextClock(),
    );
  }

  @override
  Future<List<CachedAvatar>> pullAvatars() async => profiles.values.toList();

  @override
  Future<List<FamilyBudget>> pullFamilyBudgets(List<String> ledgerIds) async =>
      budgets.values.where((b) => ledgerIds.contains(b.ledgerId)).toList();

  @override
  Future<FamilyBudget> upsertFamilyBudget(FamilyBudget budget) async {
    final saved = FamilyBudget(
      ledgerId: budget.ledgerId,
      period: budget.period,
      periodKey: budget.periodKey,
      amountCents: budget.amountCents,
      updatedAt: nextClock(),
    );
    budgets['${budget.ledgerId}|${budget.period}|${budget.periodKey}'] = saved;
    return saved;
  }

  @override
  Future<void> updateDisplayName(String displayName) async {}

  @override
  Future<void> updateMemberDisplayName(
          String familyId, String userId, String displayName) async {}

  @override
  Future<void> signOut() async => _user = null;

  @override
  Future<CloudUser> signInWithPassword(String email, String password) async =>
      throw UnimplementedError();

  @override
  Future<CloudUser> signUpWithPassword(
          String email, String password, String displayName) async =>
      throw UnimplementedError();

  @override
  Future<List<LedgerEntry>> pullEntries(String ledgerId,
          {int sinceUpdatedAt = 0}) async =>
      const [];

  @override
  Future<List<Ledger>> pullLedgers() async => const [];

  @override
  Future<void> upsertEntry(LedgerEntry entry) async {}

  @override
  Future<void> upsertLedger(Ledger ledger) async {}

  @override
  Future<void> upsertMember(FamilyMember member) async {}

  @override
  Future<List<FamilyMember>> pullMembers(String familyId) async => const [];

  @override
  Future<void> createFamilyRemote(Ledger ledger, FamilyMember owner) async {}

  @override
  Future<String> createInvite(String familyId) async => 'ABC234';

  @override
  Future<Ledger> joinFamily(String code) async => throw UnimplementedError();

  @override
  Future<void> removeMember(String familyId, String userId) async {}

  @override
  Future<void> leaveFamily(String familyId) async {}

  @override
  Future<void> deleteFamily(String familyId) async {}

  @override
  Future<void> registerPushToken(String token) async {}

  @override
  Future<void> unregisterPushToken(String token) async {}

  @override
  Future<void> notifyFamilyEntryChanges(List<String> changedEntryIds) async {}

  @override
  Future<DatabaseUsage> fetchDatabaseUsage() async {
    if (usageFail) throw CloudException('数据库容量查询尚未启用');
    return usage ??
        const DatabaseUsage(usedBytes: 1048576, quotaBytes: 524288000);
  }
}

Future<void> settle(AppState state) async {
  for (var i = 0; i < 40; i++) {
    await Future<void>.delayed(const Duration(milliseconds: 5));
    if (!state.syncing) break;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();

  late Directory tmp;
  late AppState state;
  late _FakeCloud cloud;

  Future<void> open() async {
    tmp = await Directory.systemTemp.createTemp('ledger_family_sync_');
    final store = await LedgerStore.open(
      databaseFactoryFfi,
      '${tmp.path}${Platform.pathSeparator}ledger.db',
    );
    cloud = _FakeCloud(
      user: const CloudUser(id: 'u1', email: 'me@example.com', displayName: '我'),
    );
    state = AppState(store: store, cloud: cloud);
    await state.init();
    await settle(state);
  }

  tearDown(() async {
    state.dispose();
    await state.store.db.close();
    if (tmp.existsSync()) await tmp.delete(recursive: true);
  });

  test('family monthly and yearly targets are pushed and shared', () async {
    await open();
    final family = await state.createFamily('我们家');
    await settle(state);
    expect(state.activeLedger!.id, family.id);
    expect(state.areBudgetsShared, isTrue);

    await state.setMonthBudget(300000); // 3000.00
    await state.setYearBudget(3600000); // 36000.00
    expect(state.monthBudgetCents, 300000);
    expect(state.yearBudgetCents, 3600000);
    // Both targets reached the server (shared with the family).
    final keys = cloud.budgets.keys.toList();
    expect(keys, contains('${family.id}|month|${state.month.year}-${state.month.month.toString().padLeft(2, '0')}'));
    expect(keys, contains('${family.id}|year|${state.month.year}'));
    expect(cloud.budgets['${family.id}|year|${state.month.year}']!.amountCents, 3600000);
    // Nothing is left pending after the immediate push.
    expect(await state.store.dirtyFamilyBudgets(), isEmpty);

    // Another member changes the yearly target; a sync pulls the newer value.
    cloud.putBudget(family.id, 'year', '${state.month.year}', 4200000);
    await state.syncNow();
    expect(state.yearBudgetCents, 4200000);

    // A stale server value must not overwrite the newer local target.
    cloud.budgets['${family.id}|year|${state.month.year}'] = FamilyBudget(
      ledgerId: family.id,
      period: 'year',
      periodKey: '${state.month.year}',
      amountCents: 111111,
      updatedAt: 5,
    );
    await state.syncNow();
    expect(state.yearBudgetCents, 4200000);

    // Clearing the target is synced as a tombstone (null on the server).
    await state.setYearBudget(null);
    expect(state.yearBudgetCents, isNull);
    final cleared =
        cloud.budgets['${family.id}|year|${state.month.year}']!;
    expect(cleared.amountCents, isNull);

    // Re-sync keeps it cleared: an older remote value must not resurrect it.
    cloud.budgets['${family.id}|year|${state.month.year}'] = FamilyBudget(
      ledgerId: family.id,
      period: 'year',
      periodKey: '${state.month.year}',
      amountCents: 4200000,
      updatedAt: 5,
    );
    await state.syncNow();
    expect(state.yearBudgetCents, isNull);
    // But a newer remote value does win (last write wins).
    cloud.putBudget(family.id, 'year', '${state.month.year}', 4200000);
    await state.syncNow();
    expect(state.yearBudgetCents, 4200000);
  });

  test('personal budgets stay local and are never uploaded', () async {
    await open();
    final personal = state.activeLedger!;
    expect(personal.isFamily, isFalse);
    expect(state.areBudgetsShared, isFalse);
    await state.setMonthBudget(123400);
    await state.syncNow();
    expect(state.monthBudgetCents, 123400);
    expect(cloud.budgets, isEmpty);
  });

  test('a server failure keeps the family target pending for the next sync',
      () async {
    await open();
    final family = await state.createFamily('我们家');
    await settle(state);
    // Simulate an offline server: the row stays dirty so the next sync retries.
    await state.store.setDirtyFamilyBudget(
      ledgerId: family.id,
      period: 'month',
      periodKey:
          '${state.month.year}-${state.month.month.toString().padLeft(2, '0')}',
      amountCents: 555000,
    );
    await state.syncNow();
    expect(state.monthBudgetCents, 555000);
    final key =
        '${family.id}|month|${state.month.year}-${state.month.month.toString().padLeft(2, '0')}';
    expect(cloud.budgets[key]!.amountCents, 555000);
    expect(await state.store.dirtyFamilyBudgets(), isEmpty);
  });

  test('avatar is saved locally, uploaded as base64 and shown for family',
      () async {
    await open();
    expect(state.myAvatarBase64, isNull);
    expect(state.avatarFor('u1'), isNull);

    final error = await state.updateAvatar('QUJDRA==');
    expect(error, isNull);
    expect(state.myAvatarBase64, 'QUJDRA==');
    expect(cloud.profiles['u1']!.avatarBase64, 'QUJDRA==');

    // A family member's avatar is pulled and cached.
    cloud.profiles['u2'] = const CachedAvatar(
        userId: 'u2', avatarBase64: 'WFla', updatedAt: 999999);
    await state.syncNow();
    expect(state.avatarFor('u2'), 'WFla');
    expect((await state.store.avatarFor('u2'))!.avatarBase64, 'WFla');

    // Upload failure still keeps the local avatar and retries later.
    cloud.failAvatarUpload = true;
    final fail = await state.updateAvatar('TkVX');
    expect(fail, isNotNull);
    expect(state.myAvatarBase64, 'TkVX');
    expect(await state.store.getMeta('avatar_dirty'), '1');
    cloud.failAvatarUpload = false;
    await state.syncNow();
    expect(await state.store.getMeta('avatar_dirty'), '0');
    expect(cloud.profiles['u1']!.avatarBase64, 'TkVX');

    // Removing clears both local and server copies.
    final removed = await state.updateAvatar('');
    expect(removed, isNull);
    expect(state.myAvatarBase64, isNull);
    expect(cloud.profiles['u1']!.avatarBase64, '');
    await state.syncNow();
    expect(state.myAvatarBase64, isNull);
  });

  test('database usage is fetched after sync and refresh errors are inline',
      () async {
    await open();
    // init() -> syncNow() refreshes the capacity in the background.
    for (var i = 0; i < 40 && state.databaseUsage == null; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    expect(state.databaseUsage, isNotNull);
    expect(state.databaseUsage!.usedBytes, 1048576);
    expect(state.databaseUsage!.quotaBytes, 524288000);
    expect(state.databaseUsage!.ratio, closeTo(1048576 / 524288000, 1e-12));

    // A new value replaces the old one on manual refresh.
    cloud.usage = const DatabaseUsage(
        usedBytes: 3145728, quotaBytes: 524288000);
    await state.refreshDatabaseUsage();
    expect(state.databaseUsage!.usedBytes, 3145728);
    expect(state.databaseUsageError, isNull);

    // A failing query never throws: the last good value is kept and the
    // error is exposed for the inline hint/retry button.
    cloud.usageFail = true;
    await state.refreshDatabaseUsage();
    expect(state.databaseUsage!.usedBytes, 3145728);
    expect(state.databaseUsageError, contains('数据库容量查询尚未启用'));
    expect(state.databaseUsageLoading, isFalse);

    // Recovery clears the error on the next successful fetch.
    cloud.usageFail = false;
    await state.refreshDatabaseUsage();
    expect(state.databaseUsageError, isNull);

    // Signing out clears the capacity so a different account starts fresh.
    await state.signOut();
    expect(state.databaseUsage, isNull);
    expect(state.databaseUsageError, isNull);
    await state.refreshDatabaseUsage();
    expect(state.databaseUsage, isNull);
  });
}
