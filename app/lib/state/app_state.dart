import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:ledger_core/ledger_core.dart';

import '../sync/cloud_sync.dart';

/// Central app state: local SQLite is the source of truth for what is shown.
/// The cloud is optional; when signed in, family ledgers sync through it.
class AppState extends ChangeNotifier {
  AppState({required this.store, this.cloud});

  final LedgerStore store;
  final CloudSync? cloud;

  bool _ready = false;
  bool get ready => _ready;

  String _userId = 'local';
  String _displayName = '我';
  String get userId => _userId;
  String get displayName => _displayName;
  bool get isCloudSignedIn => cloud?.currentUser != null;
  String? get email => cloud?.currentUser?.email;

  List<Ledger> _ledgers = const [];
  List<Ledger> get ledgers => _ledgers;
  Ledger? _activeLedger;
  Ledger? get activeLedger => _activeLedger;

  MonthRange _month = MonthRange.of(DateTime.now());
  MonthRange get month => _month;

  List<LedgerEntry> _entries = const [];
  List<LedgerEntry> get entries => _entries;

  List<LedgerEntry> _allMonthEntries = const [];

  /// All entries of the active ledger for the selected month, before category
  /// filter and search. Stats should use this list.
  List<LedgerEntry> get allMonthEntries => _allMonthEntries;

  PeriodSummary _summary = PeriodSummary.zero;
  PeriodSummary get summary => _summary;

  List<FamilyMember> _members = const [];
  List<FamilyMember> get members => _members;

  String? _categoryFilter;
  String? get categoryFilter => _categoryFilter;
  String _search = '';
  String get search => _search;

  bool _syncing = false;
  bool get syncing => _syncing;
  String? _syncError;
  String? get syncError => _syncError;
  DateTime? _lastSyncedAt;
  DateTime? get lastSyncedAt => _lastSyncedAt;

  StreamSubscription<void>? _remoteSub;
  Timer? _syncDebounce;

  bool get isFamilyLedger => _activeLedger?.isFamily ?? false;

  Permissions get permissions => Permissions(userId: _userId, members: _members);

  // ------------------------------------------------------------------ init
  Future<void> init() async {
    _userId = await store.getMeta('user_id') ?? 'local';
    _displayName = await store.getMeta('display_name') ?? '我';

    final signedIn = cloud?.currentUser;
    if (signedIn != null) {
      _userId = signedIn.id;
      _displayName = signedIn.displayName ?? _displayName;
      await store.setMeta('user_id', _userId);
      await store.setMeta('display_name', _displayName);
      // Restored session on start-up: make sure locally-created personal data
      // belongs to this account as well.
      await store.claimLocalPersonalLedgers(_userId);
    }

    await _reloadLedgers();
    final activeId = await store.getMeta('active_ledger');
    _activeLedger = _findLedger(activeId) ?? (_ledgers.isNotEmpty ? _ledgers.first : null);
    await _reloadEntries();
    await _reloadMembers();

    _remoteSub?.cancel();
    _remoteSub = cloud?.onRemoteChange.listen((_) => _scheduleSync());
    _ready = true;
    notifyListeners();

    if (cloud?.currentUser != null) {
      unawaited(syncNow());
    }
  }

  Ledger? _findLedger(String? id) {
    for (final l in _ledgers) {
      if (l.id == id) return l;
    }
    return null;
  }

  Future<void> _reloadLedgers() async {
    _ledgers = await store.listLedgers();
    // Keep the active ledger object in sync with the reloaded list: ownership
    // can change (e.g. claimLocalPersonalLedgers after sign-in, renamed family).
    final activeId = _activeLedger?.id;
    if (activeId != null) {
      _activeLedger = _findLedger(activeId) ?? _activeLedger;
    }
  }

  Future<void> _reloadEntries() async {
    final ledger = _activeLedger;
    if (ledger == null) {
      _entries = const [];
      _allMonthEntries = const [];
      _summary = PeriodSummary.zero;
      return;
    }
    final all = await store.entriesForLedger(
      ledger.id,
      fromMs: _month.fromMs,
      toMs: _month.toMs,
    );
    _allMonthEntries = all;

    var filtered = all;
    if (_categoryFilter != null) {
      filtered = filtered.where((e) => e.category == _categoryFilter).toList();
    }
    if (_search.trim().isNotEmpty) {
      final q = _search.trim().toLowerCase();
      filtered = filtered
          .where((e) =>
              e.note.toLowerCase().contains(q) ||
              e.payerName.toLowerCase().contains(q) ||
              categoryLabel(e.category).contains(q))
          .toList();
    }
    _entries = filtered;
    _summary = summarize(all);
  }

  Future<void> _reloadMembers() async {
    final familyId = _activeLedger?.familyId;
    _members = familyId == null ? const [] : await store.membersOf(familyId);
  }

  // --------------------------------------------------------------- setters
  Future<void> setActiveLedger(String id) async {
    final ledger = _findLedger(id);
    if (ledger == null) return;
    _activeLedger = ledger;
    _categoryFilter = null;
    _search = '';
    await store.setMeta('active_ledger', id);
    await _reloadEntries();
    await _reloadMembers();
    notifyListeners();
  }

  Future<void> setMonth(MonthRange month) async {
    _month = month;
    _categoryFilter = null;
    await _reloadEntries();
    notifyListeners();
  }

  void nextMonth() => unawaited(setMonth(_month.next()));
  void previousMonth() => unawaited(setMonth(_month.previous()));

  Future<void> setCategoryFilter(String? category) async {
    _categoryFilter = category;
    await _reloadEntries();
    notifyListeners();
  }

  Future<void> setSearch(String q) async {
    _search = q;
    await _reloadEntries();
    notifyListeners();
  }

  // --------------------------------------------------------------- entries
  bool canEditEntry(LedgerEntry e) {
    final l = _activeLedger;
    if (l == null) return false;
    return permissions.canEdit(l, e);
  }

  Future<LedgerEntry> addEntry({
    required EntryType type,
    required int amountCents,
    required String category,
    required String note,
    required int occurredAt,
    String? payerId,
    String? payerName,
    String? ledgerId,
  }) async {
    final ledger = ledgerId == null ? _activeLedger : _findLedger(ledgerId);
    if (ledger == null) throw StateError('没有可用账本');
    final pid = payerId ?? _userId;
    final pname = payerName ?? _displayName;
    final entry = await store.addEntry(
      ledgerId: ledger.id,
      createdBy: _userId,
      payerId: pid,
      payerName: pname,
      type: type,
      amountCents: amountCents,
      category: category,
      note: note,
      occurredAt: occurredAt,
      syncable: ledger.isFamily && (cloud?.isEnabled ?? false),
    );
    await _reloadEntries();
    notifyListeners();
    _scheduleSync();
    return entry;
  }

  Future<void> updateEntry(LedgerEntry entry) async {
    final ledger = _findLedger(entry.ledgerId);
    if (ledger == null || !permissions.canEdit(ledger, entry)) {
      throw StateError('你没有权限修改这条记录');
    }
    final updated = entry.copyWith(
      updatedAt: DateTime.now().millisecondsSinceEpoch,
      syncState: (ledger.isFamily && (cloud?.isEnabled ?? false))
          ? SyncState.dirty
          : entry.syncState,
    );
    await store.updateEntry(updated);
    await _reloadEntries();
    notifyListeners();
    _scheduleSync();
  }

  Future<void> deleteEntry(LedgerEntry entry) async {
    final ledger = _findLedger(entry.ledgerId);
    if (ledger == null || !permissions.canEdit(ledger, entry)) {
      throw StateError('你没有权限删除这条记录');
    }
    await store.softDeleteEntry(entry.id);
    await _reloadEntries();
    notifyListeners();
    _scheduleSync();
  }

  /// Undo a delete (used by the "已删除 · 撤销" snackbar).
  Future<void> restoreEntry(LedgerEntry entry) async {
    final ledger = _findLedger(entry.ledgerId);
    if (ledger == null || !permissions.canEdit(ledger, entry)) return;
    await store.restoreEntry(entry.id);
    await _reloadEntries();
    notifyListeners();
    _scheduleSync();
  }

  // ---------------------------------------------------------------- family
  Future<Ledger> createFamily(String name) async {
    final ledger = await store.createFamilyLedger(
      name: name,
      ownerId: _userId,
      ownerName: _displayName,
    );
    await _reloadLedgers();
    if (ledger.familyId != null) {
      final owner = FamilyMember(
        familyId: ledger.familyId!,
        userId: _userId,
        displayName: _displayName,
        role: 'owner',
        joinedAt: DateTime.now().millisecondsSinceEpoch,
      );
      await store.upsertMember(owner);
      if (cloud?.isEnabled ?? false) {
        try {
          await cloud!.createFamilyRemote(ledger, owner);
          await cloud!.upsertLedger(ledger);
        } catch (e) {
          _syncError = '$e';
        }
      }
    }
    await setActiveLedger(ledger.id);
    return ledger;
  }

  Future<void> renameFamily(Ledger ledger, String name) async {
    await store.renameLedger(ledger.id, name);
    await _reloadLedgers();
    final updated = _findLedger(ledger.id);
    if (updated != null) {
      _activeLedger = updated;
      if (cloud?.isEnabled ?? false) {
        try {
          await cloud!.upsertLedger(updated);
        } catch (e) {
          _syncError = '$e';
        }
      }
    }
    notifyListeners();
  }

  Future<String> createInvite() async {
    final ledger = _activeLedger;
    if (ledger == null || !ledger.isFamily) throw StateError('请先进入家庭账本');
    if (cloud == null || !cloud!.isEnabled || !isCloudSignedIn) {
      throw StateError('邀请家人需要先登录云端账号');
    }
    final code = await cloud!.createInvite(ledger.familyId!);
    await store.upsertInvite(InviteCode(
      code: code,
      familyId: ledger.familyId!,
      expiresAt: DateTime.now().millisecondsSinceEpoch + 24 * 3600 * 1000,
    ));
    notifyListeners();
    return code;
  }

  Future<void> joinFamilyWithCode(String rawCode) async {
    if (cloud == null || !cloud!.isEnabled) {
      throw StateError('当前为本地模式，无法加入家庭账本');
    }
    if (!isCloudSignedIn) throw StateError('请先登录云端账号');
    final code = normalizeInviteCode(rawCode);
    if (code.length != 6) throw StateError('邀请码应为 6 位');
    final ledger = await cloud!.joinFamily(code);
    await store.applyRemoteLedger(ledger);
    await _reloadLedgers();
    await _reloadMembers();
    await setActiveLedger(ledger.id);
    await syncNow();
  }

  Future<void> removeMember(FamilyMember member) async {
    final ledger = _activeLedger;
    if (ledger?.familyId == null) return;
    if (!permissions.canManageFamily(ledger!)) {
      throw StateError('只有账主可以移除成员');
    }
    if (cloud?.isEnabled ?? false) {
      await cloud!.removeMember(ledger.familyId!, member.userId);
    }
    await store.removeMember(ledger.familyId!, member.userId);
    await _reloadMembers();
    notifyListeners();
  }

  Future<void> leaveFamily() async {
    final ledger = _activeLedger;
    if (ledger == null || ledger.familyId == null) return;
    if (cloud?.isEnabled ?? false) {
      await cloud!.leaveFamily(ledger.familyId!);
    }
    await store.deleteLedger(ledger.id);
    await _reloadLedgers();
    _activeLedger = _ledgers.isNotEmpty ? _ledgers.first : null;
    if (_activeLedger != null) {
      await store.setMeta('active_ledger', _activeLedger!.id);
    }
    await _reloadEntries();
    await _reloadMembers();
    notifyListeners();
  }

  // ------------------------------------------------------------------ auth
  Future<void> signIn(String email, String password) async {
    final user = await cloud!.signInWithPassword(email, password);
    _userId = user.id;
    _displayName = user.displayName ?? (email.split('@').first);
    await store.setMeta('user_id', _userId);
    await store.setMeta('display_name', _displayName);
    // First sign-in after local use: keep previously created personal entries
    // editable instead of stranding them under the placeholder 'local' owner.
    await store.claimLocalPersonalLedgers(_userId);
    await _reloadLedgers();
    notifyListeners();
    await syncNow();
  }

  Future<String?> signUp(String email, String password, String name) async {
    final user = await cloud!.signUpWithPassword(email, password, name);
    if (cloud!.currentUser != null) {
      _userId = user.id;
      _displayName = name;
      await store.setMeta('user_id', _userId);
      await store.setMeta('display_name', _displayName);
      await store.claimLocalPersonalLedgers(_userId);
      await _reloadLedgers();
      notifyListeners();
      await syncNow();
      return null;
    }
    return '注册成功，请到邮箱点击确认链接后再登录';
  }

  Future<void> signOut() async {
    await cloud?.signOut();
    _lastSyncedAt = null;
    notifyListeners();
  }

  // ------------------------------------------------------------------ sync
  void _scheduleSync() {
    if (!(cloud?.isEnabled ?? false) || !isCloudSignedIn) return;
    _syncDebounce?.cancel();
    _syncDebounce = Timer(const Duration(milliseconds: 700), () {
      unawaited(syncNow());
    });
  }

  Future<void> syncNow() async {
    final c = cloud;
    if (c == null || !c.isEnabled || c.currentUser == null || _syncing) return;
    _syncing = true;
    _syncError = null;
    notifyListeners();
    try {
      // 0. Discover family ledgers the user can see (e.g. after logging in on
      //    a new device, or after being invited on another device).
      final remoteLedgers = await c.pullLedgers();
      for (final rl in remoteLedgers) {
        if (_findLedger(rl.id) == null) {
          await store.applyRemoteLedger(rl);
        }
      }
      await _reloadLedgers();
      _activeLedger ??= _ledgers.isNotEmpty ? _ledgers.first : null;

      // 1. push local dirty entries
      final dirty = await store.dirtyEntries();
      for (final e in dirty) {
        await c.upsertEntry(e);
        await store.markSynced(e.id);
      }
      // 2. pull family ledgers the user can see
      for (final ledger in _ledgers.where((l) => l.isFamily)) {
        final remote = await c.pullEntries(ledger.id);
        for (final r in remote) {
          await store.applyRemoteEntry(r);
        }
        if (ledger.familyId != null) {
          final ms = await c.pullMembers(ledger.familyId!);
          for (final m in ms) {
            await store.applyRemoteMember(m);
          }
        }
      }
      await _reloadEntries();
      await _reloadMembers();
      _lastSyncedAt = DateTime.now();
    } catch (e) {
      _syncError = '$e';
    } finally {
      _syncing = false;
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _remoteSub?.cancel();
    _syncDebounce?.cancel();
    super.dispose();
  }
}

/// Provides [AppState] to the widget tree. Same API as provider's watch/read.
class AppScope extends InheritedNotifier<AppState> {
  const AppScope({super.key, required AppState state, required super.child})
      : super(notifier: state);

  static AppState of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AppScope>()!.notifier!;

  static AppState read(BuildContext context) =>
      context.getInheritedWidgetOfExactType<AppScope>()!.notifier!;
}