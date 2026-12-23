import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ledger_app/state/app_state.dart';
import 'package:ledger_app/sync/cloud_sync.dart';
import 'package:ledger_app/theme/app_theme.dart';
import 'package:ledger_app/ui/pages/mine_page.dart';
import 'package:ledger_app/ui/widgets/database_capacity_card.dart';
import 'package:ledger_core/ledger_core.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// Minimal cloud used only to drive the capacity card: the signed-in user is
/// fixed and every sync call is a no-op.
class _FakeCloud implements CloudSync {

  DatabaseUsage? usage = const DatabaseUsage(
    usedBytes: 4194304, // 4 MiB
    quotaBytes: 524288000, // 500 MiB
  );
  bool fail = false;
  int calls = 0;

  @override
  bool get isEnabled => true;

  @override
  CloudUser? get currentUser =>
      const CloudUser(id: 'u1', email: 'me@example.com', displayName: '我');

  @override
  Stream<void> get onRemoteChange => const Stream<void>.empty();

  @override
  Future<DatabaseUsage> fetchDatabaseUsage() async {
    calls++;
    if (fail) throw CloudException('数据库容量查询尚未启用，请在 SQL Editor 执行最新 schema');
    return usage!;
  }

  @override
  Future<void> updateAvatar(String avatarBase64) async {}
  @override
  Future<List<CachedAvatar>> pullAvatars() async => const [];
  @override
  Future<List<FamilyBudget>> pullFamilyBudgets(List<String> ledgerIds) async => const [];
  @override
  Future<FamilyBudget> upsertFamilyBudget(FamilyBudget budget) async => budget;
  @override
  Future<void> updateDisplayName(String displayName) async {}
  @override
  Future<void> updateMemberDisplayName(String familyId, String userId, String displayName) async {}
  @override
  Future<void> signOut() async {}
  @override
  Future<CloudUser> signInWithPassword(String email, String password) async => throw UnimplementedError();
  @override
  Future<CloudUser> signUpWithPassword(String email, String password, String displayName) async =>
      throw UnimplementedError();
  @override
  Future<List<LedgerEntry>> pullEntries(String ledgerId, {int sinceUpdatedAt = 0}) async => const [];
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
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();

  late Directory tmp;
  late AppState state;
  late _FakeCloud? cloud;
  var opened = false;

  Future<void> open({bool signedIn = true, bool usageFail = false}) async {
    tmp = await Directory.systemTemp.createTemp('ledger_capacity_test_');
    final store = await LedgerStore.open(
      databaseFactoryFfi,
      '${tmp.path}${Platform.pathSeparator}ledger.db',
    );
    cloud = signedIn ? _FakeCloud() : null;
    cloud?.fail = usageFail;
    state = AppState(store: store, cloud: cloud);
    await state.init();
    opened = true;
    // Let init()'s background sync + capacity fetch finish.
    for (var i = 0; i < 60; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
      if (!state.syncing && !state.databaseUsageLoading) break;
    }
  }

  tearDown(() async {
    if (!opened) return;
    opened = false;
    state.dispose();
    await state.store.db.close();
    if (tmp.existsSync()) await tmp.delete(recursive: true);
  });

  test('storage byte formatting is compact and readable', () {
    expect(formatStorageBytes(0), '0 B');
    expect(formatStorageBytes(512), '512 B');
    expect(formatStorageBytes(1024), '1.00 KB');
    expect(formatStorageBytes(4194304), '4.00 MB');
    expect(formatStorageBytes(524288000), '500 MB');
    expect(formatStorageBytes(1073741824), '1.00 GB');
    expect(formatStorageBytes(2 * 1024 * 1024 * 1024 * 1024), '2.00 TB');
  });

  testWidgets('capacity card shows used vs quota and a proportional bar',
      (tester) async {
    // sqflite and the background sync use real timers/isolates, which only
    // run inside runAsync during a widget test.
    await tester.runAsync(open);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(
          body: ListView(children: [DatabaseCapacityCard(state: state)]),
        ),
      ),
    );
    await tester.pump();
    expect(find.text('数据库容量'), findsOneWidget);
    expect(find.textContaining('已用 4.00 MB'), findsOneWidget);
    expect(find.textContaining('/  500 MB'), findsOneWidget);
    expect(find.text('0.8%'), findsOneWidget);
    final bar = tester.widget<LinearProgressIndicator>(
      find.byKey(const ValueKey('database-capacity-bar')),
    );
    expect(bar.value, closeTo(4194304 / 524288000, 1e-9));
    expect(find.textContaining('剩余 496 MB'), findsOneWidget);
  });

  testWidgets('missing RPC shows an inline hint and retry recovers',
      (tester) async {
    // The SQL function is not deployed yet: the initial background fetch fails.
    await tester.runAsync(() => open(usageFail: true));
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(
          body: ListView(children: [DatabaseCapacityCard(state: state)]),
        ),
      ),
    );
    await tester.pump();
    expect(state.databaseUsage, isNull);
    expect(find.textContaining('数据库容量查询尚未启用'), findsOneWidget);
    expect(
      tester
          .widget<LinearProgressIndicator>(
            find.byKey(const ValueKey('database-capacity-bar')),
          )
          .value,
      0,
    );

    // Retry succeeds once the SQL function exists on the server.
    cloud!.fail = false;
    await tester.tap(find.text('重试'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.textContaining('已用 4.00 MB'), findsOneWidget);
    expect(find.textContaining('数据库容量查询尚未启用'), findsNothing);
  });

  testWidgets('local mode explains that capacity needs a cloud login',
      (tester) async {
    await tester.runAsync(() => open(signedIn: false));
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(
          body: ListView(children: [DatabaseCapacityCard(state: state)]),
        ),
      ),
    );
    await tester.pump();
    expect(find.textContaining('登录云端账号并同步后'), findsOneWidget);
    expect(find.byKey(const ValueKey('database-capacity-bar')), findsOneWidget);
    final bar = tester.widget<LinearProgressIndicator>(
      find.byKey(const ValueKey('database-capacity-bar')),
    );
    expect(bar.value, 0);
  });

  testWidgets('Mine page includes the database capacity card', (tester) async {
    await tester.runAsync(open);
    await tester.pumpWidget(
      AppScope(
        state: state,
        child: MaterialApp(
          theme: AppTheme.light(),
          home: const Scaffold(body: MinePage()),
        ),
      ),
    );
    await tester.pump();
    await tester.scrollUntilVisible(
      find.text('数据库容量'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pump();
    expect(find.byKey(const ValueKey('database-capacity-card')), findsOneWidget);
    expect(find.text('数据库容量'), findsOneWidget);
    expect(find.textContaining('已用 4.00 MB'), findsOneWidget);
  });
}
