import 'dart:async';
import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase/supabase.dart';

import 'package:ledger_core/ledger_core.dart';

import 'cloud_sync.dart';
import 'supabase_config.dart';

/// Supabase-backed implementation of [CloudSync] using the pure-Dart
/// `supabase` client (no Flutter plugin, so it also works on Windows desktop
/// or in tests).
///
/// Auth session persistence: the session JSON is stored in SharedPreferences
/// and recovered on start-up with `auth.recoverSession`.
class SupabaseCloudSync implements CloudSync {
  SupabaseCloudSync(this._client);

  final SupabaseClient _client;

  static const _sessionKey = 'supabase_session_v1';

  static bool isConfigured() =>
      SupabaseConfig.url.isNotEmpty && SupabaseConfig.anonKey.isNotEmpty;

  /// Creates the sync layer and restores a stored session when available.
  static Future<SupabaseCloudSync> create() async {
    final client = SupabaseClient(
      SupabaseConfig.url,
      SupabaseConfig.anonKey,
      authOptions: const AuthClientOptions(
        autoRefreshToken: true,
        authFlowType: AuthFlowType.implicit,
      ),
    );
    final sync = SupabaseCloudSync(client);
    await sync._restoreSession();
    return sync;
  }

  SupabaseClient get client => _client;

  @override
  bool get isEnabled => isConfigured();

  @override
  CloudUser? get currentUser {
    final user = _client.auth.currentUser;
    if (user == null) return null;
    final meta = user.userMetadata;
    return CloudUser(
      id: user.id,
      email: user.email,
      displayName: (meta?['display_name'] as String?) ?? user.email?.split('@').first,
    );
  }

  Stream<void>? _remoteChanges;

  @override
  Stream<void> get onRemoteChange => _remoteChanges ??= _watchRemoteChanges();

  Future<void> _restoreSession() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_sessionKey);
      if (raw == null || raw.isEmpty) return;
      await _client.auth.recoverSession(raw);
      _persistSession();
    } catch (_) {
      // A stale or malformed session must never block app start.
      await _clearPersistedSession();
    }
  }

  Future<void> _persistSession() async {
    final session = _client.auth.currentSession;
    final prefs = await SharedPreferences.getInstance();
    if (session == null) {
      await prefs.remove(_sessionKey);
      return;
    }
    await prefs.setString(_sessionKey, jsonEncode(session.toJson()));
  }

  Future<void> _clearPersistedSession() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_sessionKey);
  }

  @override
  Future<CloudUser> signInWithPassword(String email, String password) async {
    final res = await _client.auth.signInWithPassword(
      email: email.trim(),
      password: password,
    );
    await _persistSession();
    final user = res.user ?? _client.auth.currentUser;
    if (user == null) throw CloudException('登录失败，请稍后重试');
    final meta = user.userMetadata;
    return CloudUser(
      id: user.id,
      email: user.email,
      displayName: (meta?['display_name'] as String?) ?? user.email?.split('@').first,
    );
  }

  @override
  Future<CloudUser> signUpWithPassword(
      String email, String password, String displayName) async {
    final res = await _client.auth.signUp(
      email: email.trim(),
      password: password,
      data: {'display_name': displayName},
    );
    await _persistSession();
    final user = res.user ?? _client.auth.currentUser;
    if (user == null) throw CloudException('注册失败，请稍后重试');
    return CloudUser(
      id: user.id,
      email: user.email,
      displayName: displayName,
    );
  }

  @override
  Future<void> signOut() async {
    try {
      await _client.auth.signOut();
    } finally {
      await _clearPersistedSession();
    }
  }

  @override
  Future<void> updateDisplayName(String displayName) async {
    _requireUser();
    final response = await _client.auth.updateUser(
      UserAttributes(data: {'display_name': displayName}),
    );
    if (response.user == null) throw CloudException('昵称保存失败，请稍后重试');
    await _persistSession();
  }

  // ---------------------------------------------------- avatar / family budgets
  @override
  Future<void> updateAvatar(String avatarBase64) async {
    final uid = _client.auth.currentUser?.id;
    if (uid == null) throw CloudException('请先登录');
    if (avatarBase64.length > 320000) {
      throw CloudException('头像图片过大，请换一张小一点的图片');
    }
    await _client.from('profiles').upsert({
      'user_id': uid,
      'avatar_base64': avatarBase64,
      'updated_at': DateTime.now().millisecondsSinceEpoch,
    });
  }

  @override
  Future<List<CachedAvatar>> pullAvatars() async {
    final uid = _client.auth.currentUser?.id;
    if (uid == null) throw CloudException('请先登录');
    final rows = await _client.from('profiles').select();
    return (rows as List)
        .map((r) => CachedAvatar.fromMap(Map<String, dynamic>.from(r as Map)))
        .toList();
  }

  @override
  Future<List<FamilyBudget>> pullFamilyBudgets(List<String> ledgerIds) async {
    if (ledgerIds.isEmpty) return const [];
    final rows = await _client
        .from('ledger_budgets')
        .select()
        .inFilter('ledger_id', ledgerIds);
    return (rows as List)
        .map((r) {
          final m = Map<String, dynamic>.from(r as Map);
          return FamilyBudget(
            ledgerId: m['ledger_id'] as String,
            period: (m['period'] as String?) ?? 'month',
            periodKey: (m['period_key'] as String?) ?? '',
            amountCents: (m['amount_cents'] as num?)?.toInt(),
            updatedAt: (m['updated_at'] as num?)?.toInt() ?? 0,
          );
        })
        .toList();
  }

  @override
  Future<FamilyBudget> upsertFamilyBudget(FamilyBudget budget) async {
    final uid = _client.auth.currentUser?.id;
    if (uid == null) throw CloudException('请先登录');
    final now = DateTime.now().millisecondsSinceEpoch;
    final rows = await _client
        .from('ledger_budgets')
        .upsert({
          'ledger_id': budget.ledgerId,
          'period': budget.period,
          'period_key': budget.periodKey,
          'amount_cents': budget.amountCents,
          'updated_at': now,
          'updated_by': uid,
        }, onConflict: 'ledger_id,period,period_key')
        .select();
    final list = rows as List;
    final m = list.isEmpty
        ? <String, dynamic>{}
        : Map<String, dynamic>.from(list.first as Map);
    return FamilyBudget(
      ledgerId: budget.ledgerId,
      period: budget.period,
      periodKey: budget.periodKey,
      amountCents: m.containsKey('amount_cents')
          ? (m['amount_cents'] as num?)?.toInt()
          : budget.amountCents,
      updatedAt: (m['updated_at'] as num?)?.toInt() ?? now,
    );
  }

  // ---------------------------------------------------------- push tokens
  // Huawei Push Kit device token for the signed-in account. One account may
  // have several devices; the primary key is the token so a device that
  // switches accounts just moves the row to the new user (old row must have
  // been removed at sign-out by the app; RLS only lets owners touch own rows).
  @override
  Future<void> registerPushToken(String token) async {
    final uid = _client.auth.currentUser?.id;
    if (uid == null) throw CloudException('请先登录');
    if (token.trim().isEmpty) return;
    await _client.from('device_tokens').upsert({
      'token': token,
      'user_id': uid,
      'platform': 'huawei',
      'updated_at': DateTime.now().millisecondsSinceEpoch,
    }, onConflict: 'token');
  }

  @override
  Future<void> unregisterPushToken(String token) async {
    final uid = _client.auth.currentUser?.id;
    if (uid == null || token.trim().isEmpty) return;
    await _client
        .from('device_tokens')
        .delete()
        .eq('token', token)
        .eq('user_id', uid);
  }

  @override
  Future<void> notifyFamilyEntryChanges(List<String> changedEntryIds) async {
    if (changedEntryIds.isEmpty) return;
    if (_client.auth.currentUser == null) return;
    // Huawei Push is server side (Edge Function `push-send`). If the function
    // is not deployed yet this throws; the caller treats it as best-effort and
    // local notifications keep working.
    await _client.functions.invoke('push-send', body: {
      'entries': [
        for (final id in changedEntryIds) {'id': id},
      ],
    });
  }
  // ------------------------------------------------------------- mapping
  static Map<String, dynamic> _entryToRow(LedgerEntry e) => {
        'id': e.id,
        'ledger_id': e.ledgerId,
        'created_by': e.createdBy,
        'payer_id': e.payerId,
        'payer_name': e.payerName,
        'type': e.type.wire,
        'amount_cents': e.amountCents,
        'category': e.category,
        'note': e.note,
        'occurred_at': e.occurredAt,
        'created_at': e.createdAt,
        'updated_at': e.updatedAt,
        'deleted_at': e.deletedAt,
      };

  static LedgerEntry _rowToEntry(Map<String, dynamic> r) => LedgerEntry(
        id: r['id'] as String,
        ledgerId: r['ledger_id'] as String,
        createdBy: r['created_by'] as String,
        payerId: (r['payer_id'] as String?) ?? (r['created_by'] as String),
        payerName: (r['payer_name'] as String?) ?? '',
        type: EntryTypeX.fromName((r['type'] as String?) ?? 'expense'),
        amountCents: (r['amount_cents'] as num).toInt(),
        category: (r['category'] as String?) ?? 'other',
        note: (r['note'] as String?) ?? '',
        occurredAt: (r['occurred_at'] as num).toInt(),
        createdAt: (r['created_at'] as num).toInt(),
        updatedAt: (r['updated_at'] as num).toInt(),
        deletedAt: (r['deleted_at'] as num?)?.toInt(),
        syncState: SyncState.synced,
      );

  static Ledger _rowToLedger(Map<String, dynamic> r, String currentUserId) => Ledger(
        id: r['id'] as String,
        kind: (r['kind'] as String?) ?? 'family',
        name: (r['name'] as String?) ?? '家庭账本',
        ownerId: (r['owner_id'] as String?) ?? currentUserId,
        familyId: r['family_id'] as String?,
        createdAt: (r['created_at'] as num?)?.toInt() ?? 0,
        updatedAt: (r['updated_at'] as num?)?.toInt() ?? 0,
      );

  static FamilyMember _rowToMember(Map<String, dynamic> r) => FamilyMember(
        familyId: r['family_id'] as String,
        userId: r['user_id'] as String,
        displayName: (r['display_name'] as String?) ?? '成员',
        role: (r['role'] as String?) ?? 'member',
        joinedAt: (r['joined_at'] as num?)?.toInt() ?? 0,
      );

  // ------------------------------------------------------------- entries
  @override
  Future<void> upsertEntry(LedgerEntry entry) async {
    _requireUser();
    await _client.from('entries').upsert(_entryToRow(entry));
  }

  @override
  Future<List<LedgerEntry>> pullEntries(String ledgerId,
      {int sinceUpdatedAt = 0}) async {
    // The RLS policy only returns rows for ledgers the user belongs to.
    final rows = await _client
        .from('entries')
        .select()
        .eq('ledger_id', ledgerId)
        .gt('updated_at', sinceUpdatedAt)
        .order('updated_at', ascending: true);
    return (rows as List)
        .map((r) => _rowToEntry(Map<String, dynamic>.from(r as Map)))
        .toList();
  }

  // ------------------------------------------------------------- ledgers
  @override
  Future<List<Ledger>> pullLedgers() async {
    final uid = _client.auth.currentUser?.id ?? '';
    final rows = await _client
        .from('ledgers')
        .select()
        .eq('kind', 'family')
        .isFilter('deleted_at', null)
        .order('created_at', ascending: true);
    return (rows as List)
        .map((r) => _rowToLedger(Map<String, dynamic>.from(r as Map), uid))
        .toList();
  }

  @override
  Future<void> upsertLedger(Ledger ledger) async {
    _requireUser();
    await _client.from('ledgers').upsert({
      'id': ledger.id,
      'kind': ledger.kind,
      'name': ledger.name,
      'owner_id': ledger.ownerId,
      'family_id': ledger.familyId,
      'created_at': ledger.createdAt,
      'updated_at': ledger.updatedAt,
      'deleted_at': ledger.deletedAt,
    });
  }

  // ------------------------------------------------------------- members
  @override
  Future<void> upsertMember(FamilyMember member) async {
    _requireUser();
    await _client.from('family_members').upsert({
      'family_id': member.familyId,
      'user_id': member.userId,
      'display_name': member.displayName,
      'role': member.role,
      'joined_at': member.joinedAt,
    });
  }

  @override
  Future<List<FamilyMember>> pullMembers(String familyId) async {
    final rows = await _client
        .from('family_members')
        .select()
        .eq('family_id', familyId)
        .order('joined_at', ascending: true);
    return (rows as List)
        .map((r) => _rowToMember(Map<String, dynamic>.from(r as Map)))
        .toList();
  }

  @override
  Future<void> updateMemberDisplayName(
    String familyId,
    String userId,
    String displayName,
  ) async {
    _requireUser();
    // A plain member cannot INSERT via upsert (the insert policy only allows
    // the owner's bootstrap row), but the update policy allows user_id = uid.
    await _client
        .from('family_members')
        .update({'display_name': displayName})
        .eq('family_id', familyId)
        .eq('user_id', userId);
  }

  @override
  Future<void> createFamilyRemote(Ledger ledger, FamilyMember owner) async {
    _requireUser();
    await upsertLedger(ledger);
    await upsertMember(owner);
  }

  // ------------------------------------------------------------- invites
  @override
  Future<String> createInvite(String familyId) async {
    _requireUser();
    // The SQL function is SECURITY DEFINER and checks that the caller is the
    // family owner; it generates an unused 6-char code and returns it.
    final result = await _client.rpc('create_invite', params: {'p_family_id': familyId});
    if (result is List) {
      if (result.isEmpty) throw CloudException('生成邀请码失败');
      return (result.first as Map)['code'].toString();
    }
    if (result is Map && result['code'] != null) return result['code'].toString();
    if (result is String) return result;
    throw CloudException('生成邀请码失败');
  }

  @override
  Future<Ledger> joinFamily(String code) async {
    _requireUser();
    final result = await _client.rpc('join_family', params: {'p_code': code});
    final row = result is List
        ? (result.isEmpty ? null : Map<String, dynamic>.from(result.first as Map))
        : (result is Map ? Map<String, dynamic>.from(result) : null);
    if (row == null) throw CloudException('邀请码无效或已过期');
    // The RPC returns the ledger row. Ledger id is mirrored inside a family
    // record; when the ledger row was created on the server the client also
    // needs its own local copy under the same id.
    return _rowToLedger(row, _client.auth.currentUser?.id ?? '');
  }

  @override
  Future<void> removeMember(String familyId, String userId) async {
    _requireUser();
    await _client
        .from('family_members')
        .delete()
        .eq('family_id', familyId)
        .eq('user_id', userId);
  }

  @override
  Future<void> leaveFamily(String familyId) async {
    final uid = _client.auth.currentUser?.id;
    if (uid == null) throw CloudException('请先登录');
    await removeMember(familyId, uid);
  }

  @override
  Future<void> deleteFamily(String familyId) async {
    _requireUser();
    // RLS only allows the owner to delete the ledger row. Child rows (entries,
    // members, invites) reference ledgers with ON DELETE CASCADE. Ask for the
    // deleted rows back so a policy that silently removes nothing is detected
    // instead of pretending the family was dissolved.
    final removed = await _client
        .from('ledgers')
        .delete()
        .eq('id', familyId)
        .select('id');
    if ((removed as List).isEmpty) {
      // Nothing was deleted. Distinguish "no permission" from "already gone":
      // a family created on this device while signed out may never have been
      // uploaded (or was removed on another device). RLS still hides rows the
      // user cannot see, so if the row is not visible to this account there is
      // nothing left to dissolve and deleting the local copy is enough.
      final visible = await _client
          .from('ledgers')
          .select('id')
          .eq('id', familyId)
          .limit(1);
      if ((visible as List).isEmpty) return;
      throw CloudException(
        '云端删除失败：可能没有权限，或数据库尚未更新 ledgers 的删除策略',
      );
    }
  }

  void _requireUser() {
    if (_client.auth.currentUser == null) {
      throw CloudException('请先登录云端账号');
    }
  }

  // ------------------------------------------------------- database capacity
  @override
  Future<DatabaseUsage> fetchDatabaseUsage() async {
    _requireUser();
    try {
      final result = await _client.rpc('get_database_usage');
      final row = result is List
          ? (result.isEmpty
              ? null
              : Map<String, dynamic>.from(result.first as Map))
          : (result is Map ? Map<String, dynamic>.from(result) : null);
      final used = (row?['used_bytes'] as num?)?.toInt();
      final quota = (row?['quota_bytes'] as num?)?.toInt();
      if (row == null || used == null || quota == null || quota <= 0) {
        throw CloudException('容量查询返回格式异常，请更新 supabase/schema.sql');
      }
      return DatabaseUsage(
        usedBytes: used < 0 ? 0 : used,
        quotaBytes: quota,
      );
    } on PostgrestException catch (e) {
      // 42883 = function does not exist; PGRST202 = PostgREST cannot find it.
      if (e.code == '42883' ||
          e.code == 'PGRST202' ||
          e.message.contains('get_database_usage')) {
        throw CloudException(
          '数据库容量查询尚未启用，请在 Supabase SQL Editor 执行最新的 supabase/schema.sql',
        );
      }
      throw CloudException('查询数据库容量失败：${e.message}');
    }
  }

  /// Subscribes to changes on the entries table that pass RLS.
  Stream<void> _watchRemoteChanges() {
    final controller = StreamController<void>.broadcast();
    RealtimeChannel? channel;

    void start() {
      final uid = _client.auth.currentUser?.id;
      if (uid == null) return;
      channel?.unsubscribe();
      channel = _client
          .channel('ledger-entries-$uid')
          .onPostgresChanges(
            event: PostgresChangeEvent.all,
            schema: 'public',
            table: 'entries',
            callback: (_) => controller.add(null),
          )
          .onPostgresChanges(
            event: PostgresChangeEvent.all,
            schema: 'public',
            table: 'family_members',
            callback: (_) => controller.add(null),
          )
          .onPostgresChanges(
            event: PostgresChangeEvent.all,
            schema: 'public',
            table: 'ledger_budgets',
            callback: (_) => controller.add(null),
          )
          .onPostgresChanges(
            event: PostgresChangeEvent.all,
            schema: 'public',
            table: 'profiles',
            callback: (_) => controller.add(null),
          )
          .subscribe();
    }

    final authSub = _client.auth.onAuthStateChange.listen((state) {
      if (state.event == AuthChangeEvent.signedIn ||
          state.event == AuthChangeEvent.tokenRefreshed) {
        start();
      }
    }, onError: (_) {});

    start();

    controller.onCancel = () async {
      await authSub.cancel();
      await channel?.unsubscribe();
    };
    return controller.stream;
  }

  /// Called by a periodic timer in the app while the app is active: a cheap
  /// query keeps a Supabase free project from being paused after 7 days of
  /// inactivity and also lets us detect changes if Realtime was disconnected.
  Future<void> heartbeat() async {
    try {
      await _client.from('ledgers').select('id').limit(1);
      } catch (_) {
      // best effort only
    }
  }
}

/// Build-time configuration: `--dart-define=SUPABASE_URL=...` and
/// `--dart-define=SUPABASE_ANON_KEY=...` override the defaults in
/// `supabase_config.dart`. Only the publishable (anon) key belongs here.
class SupabaseConfig {
  SupabaseConfig._();

  static const String _defineUrl = String.fromEnvironment('SUPABASE_URL');
  static const String _defineKey = String.fromEnvironment('SUPABASE_ANON_KEY');

  /// Dart-define overrides take priority; otherwise use the project defaults.
  static const String url =
      _defineUrl != '' ? _defineUrl : SupabaseDefaultConfig.url;
  static const String anonKey =
      _defineKey != '' ? _defineKey : SupabaseDefaultConfig.anonKey;
}
