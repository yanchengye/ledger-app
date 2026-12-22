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
