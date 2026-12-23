import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ledger_app/state/app_state.dart';
import 'package:ledger_app/sync/cloud_sync.dart';
import 'package:ledger_core/ledger_core.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// In-memory cloud that mirrors the important cloud-side invariants:
/// * a family can only be inserted when its owner row belongs to the
///   signed-in user (`family_members_insert_owner` RLS);
/// * `deleteFamily` only removes a ledger owned by the signed-in user;
/// * deleted ledgers disappear from pull.
class _FakeCloud implements CloudSync {
  _FakeCloud({CloudUser? user}) : _user = user;

  CloudUser? _user;

  final Map<String, Ledger> ledgers = {};
  final Map<String, List<FamilyMember>> members = {};
  final List<String> calls = [];

  @override
  bool get isEnabled => true;

  @override
  CloudUser? get currentUser => _user;

  @override
  Stream<void> get onRemoteChange => const Stream<void>.empty();

  @override
  Future<CloudUser> signInWithPassword(String email, String password) async {
    _user = CloudUser(id: 'u1', email: email, displayName: 'ycy');
    calls.add('signIn');
    return _user!;
  }

  @override
  Future<CloudUser> signUpWithPassword(
      String email, String password, String displayName) async {
    throw UnimplementedError();
  }

  @override
  Future<void> notifyFamilyEntryChanges(List<String> changedEntryIds) async {}

  @override
  Future<void> signOut() async => _user = null;

  @override
  Future<void> createFamilyRemote(Ledger ledger, FamilyMember owner) async {
    final uid = _user?.id;
    if (uid == null) throw CloudException('请先登录云端账号');
    if (owner.userId != uid) {
      // Simulates the Postgres RLS check for the owner bootstrap row.
      throw CloudException('new row violates row-level security policy');
    }
    ledgers[ledger.id] = ledger;
    members[ledger.familyId!] = [owner];
    calls.add('createFamilyRemote:${ledger.id}');
  }

  @override
  Future<void> upsertLedger(Ledger ledger) async {
    if (ledgers.containsKey(ledger.id)) {
      final owner = ledgers[ledger.id]!.ownerId;
      if (owner != _user?.id) throw CloudException('permission denied');
    }
    ledgers[ledger.id] = ledger;
    calls.add('upsertLedger:${ledger.id}');
  }

  @override
  Future<void> upsertMember(FamilyMember member) async {
    final list = members.putIfAbsent(member.familyId, () => []);
    list.removeWhere((m) => m.userId == member.userId);
    list.add(member);
  }

  @override
  Future<List<Ledger>> pullLedgers() async => ledgers.values.toList();

  @override
  Future<List<FamilyMember>> pullMembers(String familyId) async =>
      members[familyId] ?? const [];

  @override
  Future<void> deleteFamily(String familyId) async {
    final ledger = ledgers[familyId];
    if (ledger == null) return;
    if (ledger.ownerId != _user?.id) {
      throw CloudException('云端删除失败：可能没有权限');
    }
    ledgers.remove(familyId);
    members.remove(familyId);
    calls.add('deleteFamily:$familyId');
  }

  @override
  Future<void> leaveFamily(String familyId) async {
    calls.add('leaveFamily:$familyId');
  }

  @override
  Future<void> removeMember(String familyId, String userId) async {}

  @override
  Future<DatabaseUsage> fetchDatabaseUsage() async =>
      const DatabaseUsage(usedBytes: 1, quotaBytes: 100);

  @override
  Future<String> createInvite(String familyId) async => 'ABC234';

  @override
  Future<Ledger> joinFamily(String code) async => throw UnimplementedError();

  @override
  Future<void> updateDisplayName(String displayName) async {}

  @override
  Future<void> updateMemberDisplayName(
      String familyId, String userId, String displayName) async {}

  @override
  Future<void> updateAvatar(String avatarBase64) async {}

  @override
  Future<List<CachedAvatar>> pullAvatars() async => const [];

  @override
  Future<List<FamilyBudget>> pullFamilyBudgets(List<String> ledgerIds) async =>
      const [];

  @override
  Future<FamilyBudget> upsertFamilyBudget(FamilyBudget budget) async => budget;

  @override
  Future<void> upsertEntry(LedgerEntry entry) async {}

  @override
  Future<List<LedgerEntry>> pullEntries(String ledgerId,
          {int sinceUpdatedAt = 0}) async =>
      const [];

  @override
  Future<void> registerPushToken(String token) async {}

  @override
  Future<void> unregisterPushToken(String token) async {}
}

Future<void> settle(AppState state) async {
  for (var i = 0; i < 60; i++) {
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
    tmp = await Directory.systemTemp.createTemp('ledger_family_delete_');
    final store = await LedgerStore.open(
      databaseFactoryFfi,
      '${tmp.path}${Platform.pathSeparator}ledger.db',
    );
    cloud = _FakeCloud();
    state = AppState(store: store, cloud: cloud);
    await state.init();
    await settle(state);
  }

  tearDown(() async {
    state.dispose();
    await state.store.db.close();
    if (tmp.existsSync()) await tmp.delete(recursive: true);
  });

  test('a family created while signed out is claimed, uploaded and can be deleted',
      () async {
    await open();
    expect(state.isCloudSignedIn, isFalse);
    final family = await state.createFamily('测试家庭');
    // Created offline: placeholder owner, never reached the cloud.
    expect(family.ownerId, 'local');
    expect(cloud.ledgers, isEmpty);
    expect(await state.store.pendingFamilyUploads(), contains(family.id));

    await state.signIn('18237872259@163.com', 'x');
    await settle(state);

    // Claimed for the signed-in account and uploaded with a real owner row.
    final claimed = state.ledgers.firstWhere((l) => l.id == family.id);
    expect(claimed.ownerId, 'u1');
    final member = (await state.store.membersOf(claimed.familyId!)).single;
    expect(member.userId, 'u1');
    expect(member.isOwner, isTrue);
    expect(cloud.ledgers, contains(family.id));
    expect(cloud.members[family.familyId!]!.single.userId, 'u1');
    expect(cloud.members[family.familyId!]!.single.isOwner, isTrue);
    expect(await state.store.pendingFamilyUploads(), isEmpty);

    // Now it is an owner family: delete reaches the cloud branch, not leave.
    expect(state.permissions.canManageFamily(claimed), isTrue);
    await state.setActiveLedger(claimed.id);
    await state.deleteLedger(claimed);
    expect(cloud.ledgers, isEmpty);
    expect(cloud.calls, contains('deleteFamily:${family.id}'));
    expect(cloud.calls.where((c) => c.startsWith('leaveFamily')), isEmpty);
    expect(state.ledgers.where((l) => l.id == family.id), isEmpty);
  });

  test('permissions and delete work for a family that is not the active ledger',
      () async {
    await open();
    await state.signIn('18237872259@163.com', 'x');
    final first = await state.createFamily('第一个家');
    final second = await state.createFamily('第二个家');
    await settle(state);
    expect(state.activeLedger!.id, second.id);
    expect(cloud.ledgers.keys, containsAll([first.id, second.id]));

    // Delete the non-active family from the "我的" list: it must be dissolved
    // in the cloud as its owner, even though another family is active.
    expect(state.permissions.canManageFamily(first), isTrue);
    expect(state.canDeleteLedger(first), isTrue);
    await state.deleteLedger(first);
    expect(cloud.ledgers.keys, [second.id]);
    expect(cloud.calls, contains('deleteFamily:${first.id}'));
    expect(cloud.calls.where((c) => c.startsWith('leaveFamily')), isEmpty);
    expect(state.activeLedger!.id, second.id);
  });

  test('a failed upload is retried at the next sync with the right owner',
      () async {
    await open();
    await state.signIn('18237872259@163.com', 'x');
    // Simulate a remote failure during creation (the family stays local).
    final family = await state.createFamily('待上传');
    cloud.ledgers.remove(family.id);
    cloud.members.clear();
    await state.store.markFamilyPendingUpload(family.id);
    expect(await state.store.pendingFamilyUploads(), contains(family.id));

    await state.syncNow();
    expect(cloud.ledgers, contains(family.id));
    expect(cloud.members[family.familyId!]!.single.isOwner, isTrue);
    expect(await state.store.pendingFamilyUploads(), isEmpty);
  });
}
