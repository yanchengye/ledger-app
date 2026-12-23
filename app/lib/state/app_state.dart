import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:ledger_core/ledger_core.dart';

import '../services/family_change_detector.dart';
import '../services/family_notifications.dart';
import '../services/huawei_push_service.dart';
import '../sync/cloud_sync.dart';

/// How the home page aggregates and lists entries: by the selected month or
/// by the whole calendar year of that month. Other pages (统计/家庭) always use
/// the monthly figures.
enum HomeViewMode { month, year }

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

  /// Members of every family ledgers on this device, keyed by family id.
  /// Permissions for a family must not depend on which ledger is active: the
  /// ledger switcher lists non-active families too (e.g. a newly-created
  /// family is deleted from the "我的" list while another ledger is active),
  /// and a stale/other-family cache would wrongly report "没有权限".
  Map<String, List<FamilyMember>> _membersByFamily = const {};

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

  // --------------------------------------------------- cloud database usage
  // Whole Supabase project database size, shown as a capacity bar on the Mine
  // page. Kept in memory only; refreshed on sign-in, after a successful sync
  // and when the user asks to refresh.
  DatabaseUsage? _databaseUsage;
  DatabaseUsage? get databaseUsage => _databaseUsage;
  bool _usageLoading = false;
  bool get databaseUsageLoading => _usageLoading;
  String? _usageError;
  String? get databaseUsageError => _usageError;

  /// Fetches the Supabase database size. Never throws: the error is exposed
  /// through [databaseUsageError] so the Mine page can show it inline.
  Future<void> refreshDatabaseUsage() async {
    final c = cloud;
    if (c == null || !c.isEnabled || !isCloudSignedIn) {
      _databaseUsage = null;
      _usageError = null;
      _usageLoading = false;
      notifyListeners();
      return;
    }
    if (_usageLoading) return;
    _usageLoading = true;
    _usageError = null;
    notifyListeners();
    try {
      final usage = await c.fetchDatabaseUsage();
      // Signed out while the request was in flight: drop the stale result.
      if (!isCloudSignedIn) return;
      _databaseUsage = usage;
    } catch (e) {
      _usageError = e is CloudException ? e.message : '$e';
    } finally {
      _usageLoading = false;
      notifyListeners();
    }
  }

  // Budget targets of the active ledger for the selected month / year. The
  // local SQLite store is the source of truth; budgets are per device and per
  // ledger and are not uploaded to the shared family ledger.
  int? _monthBudgetCents;
  int? _yearBudgetCents;
  int? get monthBudgetCents => _monthBudgetCents;
  int? get yearBudgetCents => _yearBudgetCents;

  /// Whether the budget shown for the active ledger is shared with family
  /// members through the cloud (family ledger while signed in).
  bool get areBudgetsShared =>
      isFamilyLedger &&
      isCloudSignedIn &&
      (cloud?.isEnabled ?? false);

  // Avatars (base64 JPEG) keyed by user id: the signed-in user's own avatar
  // plus family members' avatars pulled from the server, cached locally.
  Map<String, String> _avatars = const {};
  String? get myAvatarBase64 {
    final own = _avatars[_userId];
    return (own != null && own.isNotEmpty) ? own : null;
  }

  /// Base64 avatar of a family member, or null when they have none.
  String? avatarFor(String userId) {
    final value = _avatars[userId];
    return (value != null && value.isNotEmpty) ? value : null;
  }

  /// Total expense (cents) of the selected year for the active ledger.
  int _yearExpenseCents = 0;
  int get yearExpenseCents => _yearExpenseCents;

  // ------------------------------------------------------------- assets
  // Personal, user-entered assets and liabilities. Stored only on this
  // device; independent of ledgers and never uploaded to the cloud.
  List<AssetAccount> _assets = const [];
  List<AssetAccount> get assets => _assets;
  AssetSummary get assetSummary => summarizeAssets(_assets);

  // --------------------------------------------------------- home view data
  HomeViewMode _homeViewMode = HomeViewMode.month;
  HomeViewMode get homeViewMode => _homeViewMode;
  bool get isYearView => _homeViewMode == HomeViewMode.year;

  List<LedgerEntry> _homeEntries = const [];
  List<LedgerEntry> _homeAllEntries = const [];
  PeriodSummary _homeSummary = PeriodSummary.zero;

  /// Entries of the home page's current range (month or year), after search
  /// and category filters.
  List<LedgerEntry> get homeEntries => _homeEntries;

  /// Unfiltered entries of the home page's current range; used by the
  /// overview sparkline, category chips and the empty-state hint.
  List<LedgerEntry> get homeAllEntries => _homeAllEntries;
  PeriodSummary get homeSummary => _homeSummary;

  String get _monthKey =>
      '${_month.year.toString().padLeft(4, '0')}-${_month.month.toString().padLeft(2, '0')}';
  String get _yearKey => _month.year.toString().padLeft(4, '0');

  StreamSubscription<void>? _remoteSub;
  Timer? _syncDebounce;

  // ------------------------------------------------- family notifications
  /// Meta key persisting the 「家庭成员通知」 switch ('1' = on, '0' = off).
  static const String familyNotificationsMetaKey =
      'family_notifications_enabled';

  bool _familyNotificationsEnabled = false;

  /// Persisted Huawei push token of this device (last successfully uploaded).
  static const String _pushTokenMetaKey = 'huawei_push_token';
  static const String _pushTokenRegisteredMetaKey = 'huawei_push_registered';
  static const String _pushUnregisterPendingKey = 'huawei_push_unregister_pending';
  String? _pushToken;
  bool _pushTokenRegistered = false;

  /// Whether this device's Huawei push token is registered on the server.
  /// When true, Huawei Push delivers family updates (also while the app is
  /// closed) and the foreground local notification is skipped to avoid
  /// showing the same update twice.
  bool get pushTokenRegistered => _pushTokenRegistered;

  /// Huawei push registration needs Android; other platforms always local.
  bool get isHuaweiPushAvailable => HuaWeiPushService.isAndroid;

  /// Whether local notifications for other family members' updates are on.
  /// Off by default; the flag is persisted in app_meta and loaded in [init].
  bool get familyNotificationsEnabled => _familyNotificationsEnabled;

  /// Family ledgers whose current local state has already been recorded as the
  /// notification baseline. The first sync of a ledger only records a
  /// baseline (no notification), so history imported on a new device or right
  /// after joining a family never produces a burst of notifications.
  final Set<String> _notifBaselineLedgers = <String>{};

  /// Family ledgers just joined through an invite code: the next sync that
  /// sees them only records a baseline, even if local rows remain from an
  /// earlier membership.
  final Set<String> _notifJustJoinedLedgers = <String>{};

  bool get isFamilyLedger => _activeLedger?.isFamily ?? false;

  Permissions get permissions => Permissions(
        userId: _userId,
        members: [
          ..._members,
          for (final list in _membersByFamily.values) ...list,
        ],
      );

  // ------------------------------------------------------------------ init
  Future<void> init() async {
    _userId = await store.getMeta('user_id') ?? 'local';
    _displayName = await store.getMeta('display_name') ?? '我';
    _familyNotificationsEnabled =
        (await store.getMeta(familyNotificationsMetaKey)) == '1';

    final signedIn = cloud?.currentUser;
    if (signedIn != null) {
      _userId = signedIn.id;
      _displayName = signedIn.displayName ?? _displayName;
      await store.setMeta('user_id', _userId);
      await store.setMeta('display_name', _displayName);
      // Restored session on start-up: make sure locally-created personal data
      // belongs to this account as well.
      await store.claimLocalPersonalLedgers(_userId);
      await store.claimLocalFamilyLedgers(_userId);
    }

    await _reloadLedgers();
    final activeId = await store.getMeta('active_ledger');
    _activeLedger = _resolveActiveLedger(_findLedger(activeId));
    _homeViewMode = (await store.getMeta('home_view_mode')) == 'year'
        ? HomeViewMode.year
        : HomeViewMode.month;
    await _reloadEntries();
    await _reloadMembers();
    await _reloadBudgets();
    await _reloadAssets();
    await _reloadAvatars();
    _pushToken = await store.getMeta(_pushTokenMetaKey);
    _pushTokenRegistered = _familyNotificationsEnabled &&
        _pushToken != null &&
        await store.getMeta(_pushTokenRegisteredMetaKey) == '1';
    HuaWeiPushService.onTokenUpdated = _onPushTokenUpdated;

    _remoteSub?.cancel();
    _remoteSub = cloud?.onRemoteChange.listen((_) => _scheduleSync());
    _ready = true;
    notifyListeners();

    if (cloud?.currentUser != null) {
      unawaited(syncNow());
    }
    if (_familyNotificationsEnabled && isCloudSignedIn) {
      unawaited(_ensurePushRegistered());
    }
  }

  Ledger? _findLedger(String? id) {
    for (final l in _ledgers) {
      if (l.id == id) return l;
    }
    return null;
  }

  /// The active ledger must exist; fall back to the first remaining ledger or
  /// create a fresh personal ledger when every ledger has been deleted.
  Ledger? _resolveActiveLedger(Ledger? current) {
    if (current != null) return current;
    if (_ledgers.isNotEmpty) return _ledgers.first;
    return null;
  }

  Future<void> _reloadBudgets() async {
    final ledger = _activeLedger;
    if (ledger == null) {
      _monthBudgetCents = null;
      _yearBudgetCents = null;
      return;
    }
    final int? month;
    final int? year;
    if (ledger.isFamily) {
      month = (await store.familyBudgetTarget(
              ledgerId: ledger.id, period: 'month', periodKey: _monthKey))
          ?.amountCents;
      year = (await store.familyBudgetTarget(
              ledgerId: ledger.id, period: 'year', periodKey: _yearKey))
          ?.amountCents;
    } else {
      month = await store.budgetTarget(
        ledgerId: ledger.id,
        period: 'month',
        periodKey: _monthKey,
      );
      year = await store.budgetTarget(
        ledgerId: ledger.id,
        period: 'year',
        periodKey: _yearKey,
      );
    }
    if (!identical(_activeLedger, ledger)) return;
    _monthBudgetCents = month;
    _yearBudgetCents = year;
  }

  Future<void> _reloadAvatars() async {
    final rows = await store.listAvatars();
    _avatars = {
      for (final row in rows)
        if (row.avatarBase64.isNotEmpty) row.userId: row.avatarBase64,
    };
  }

  Future<void> _reloadAssets() async {
    _assets = await store.listAssetAccounts();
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
      _yearExpenseCents = 0;
      _homeEntries = const [];
      _homeAllEntries = const [];
      _homeSummary = PeriodSummary.zero;
      return;
    }
    final all = await store.entriesForLedger(
      ledger.id,
      fromMs: _month.fromMs,
      toMs: _month.toMs,
    );
    final yearEntries = await store.entriesForLedger(
      ledger.id,
      fromMs: DateTime(_month.year, 1, 1).millisecondsSinceEpoch,
      toMs: DateTime(_month.year + 1, 1, 1).millisecondsSinceEpoch,
    );
    _allMonthEntries = all;
    _entries = _filterEntries(all);
    _summary = summarize(all);
    _yearExpenseCents = summarize(yearEntries).expenseCents;

    // The home page follows the display mode (month / whole year). The
    // monthly fields above stay untouched so 统计 and 家庭 always show month
    // data while the home page is in year mode.
    final homeRange = isYearView ? yearEntries : all;
    _homeAllEntries = homeRange;
    _homeSummary = summarize(homeRange);
    _homeEntries = _filterEntries(homeRange);
  }

  List<LedgerEntry> _filterEntries(List<LedgerEntry> source) {
    var filtered = source;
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
    return filtered;
  }

  Future<void> _reloadMembers() async {
    final familyId = _activeLedger?.familyId;
    _members = familyId == null ? const [] : await store.membersOf(familyId);
    final byFamily = <String, List<FamilyMember>>{};
    for (final ledger in _ledgers) {
      final fid = ledger.familyId;
      if (!ledger.isFamily || fid == null) continue;
      byFamily[fid] = fid == familyId
          ? _members
          : await store.membersOf(fid);
    }
    _membersByFamily = byFamily;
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
    await _reloadBudgets();
    notifyListeners();
  }

  Future<void> setMonth(MonthRange month) async {
    _month = month;
    _categoryFilter = null;
    await _reloadEntries();
    await _reloadBudgets();
    notifyListeners();
  }

  void nextMonth() => unawaited(setMonth(_month.next()));
  void previousMonth() => unawaited(setMonth(_month.previous()));

  /// Switches the home page between 按月显示 and 按年显示. Filter/search are
  /// reset because their scope changes with the range.
  Future<void> setHomeViewMode(HomeViewMode mode) async {
    if (_homeViewMode == mode) return;
    _homeViewMode = mode;
    _categoryFilter = null;
    _search = '';
    await store.setMeta('home_view_mode', mode.name);
    await _reloadEntries();
    notifyListeners();
  }

  /// Moves the selected year in year mode (same month number is kept so that
  /// switching back to month view continues from a familiar month).
  void previousYear() => unawaited(setMonth(MonthRange(_month.year - 1, _month.month)));
  void nextYear() => unawaited(setMonth(MonthRange(_month.year + 1, _month.month)));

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

  // ---------------------------------------------------------------- budgets
  /// Sets (or with a null amount clears) the spending target of the active
  /// ledger for the selected month. Amounts are integer cents > 0.
  Future<void> setMonthBudget(int? amountCents) async {
    final ledger = _activeLedger;
    if (ledger == null) throw StateError('没有可用账本');
    if (ledger.isFamily) {
      await _setFamilyBudget(ledger, period: 'month', periodKey: _monthKey, amountCents: amountCents);
      return;
    }
    if (amountCents == null) {
      await store.clearBudgetTarget(
          ledgerId: ledger.id, period: 'month', periodKey: _monthKey);
    } else {
      await store.setBudgetTarget(
          ledgerId: ledger.id,
          period: 'month',
          periodKey: _monthKey,
          amountCents: amountCents);
    }
    await _reloadBudgets();
    notifyListeners();
  }

  /// Sets (or with a null amount clears) the spending target of the active
  /// ledger for the selected year.
  Future<void> setYearBudget(int? amountCents) async {
    final ledger = _activeLedger;
    if (ledger == null) throw StateError('没有可用账本');
    if (ledger.isFamily) {
      await _setFamilyBudget(ledger, period: 'year', periodKey: _yearKey, amountCents: amountCents);
      return;
    }
    if (amountCents == null) {
      await store.clearBudgetTarget(
          ledgerId: ledger.id, period: 'year', periodKey: _yearKey);
    } else {
      await store.setBudgetTarget(
          ledgerId: ledger.id,
          period: 'year',
          periodKey: _yearKey,
          amountCents: amountCents);
    }
    await _reloadBudgets();
    notifyListeners();
  }

  /// Family ledger target: stored locally as a pending edit and pushed to the
  /// shared server row so every member's device shows the same goal.
  Future<void> _setFamilyBudget(
    Ledger ledger, {
    required String period,
    required String periodKey,
    required int? amountCents,
  }) async {
    await store.setDirtyFamilyBudget(
      ledgerId: ledger.id,
      period: period,
      periodKey: periodKey,
      amountCents: amountCents,
    );
    await _reloadBudgets();
    notifyListeners();
    // Try to push right away so the other members get it via Realtime.
    await _pushDirtyBudgets();
    _scheduleSync();
  }

  /// Uploads pending family targets. A failure keeps them dirty for the next
  /// sync; it never throws (the value is already saved on this device).
  Future<void> _pushDirtyBudgets() async {
    final c = cloud;
    if (c == null || !c.isEnabled || !isCloudSignedIn) return;
    try {
      final dirty = await store.dirtyFamilyBudgets();
      for (final budget in dirty) {
        final saved = await c.upsertFamilyBudget(budget);
        await store.markFamilyBudgetSynced(
          ledgerId: budget.ledgerId,
          period: budget.period,
          periodKey: budget.periodKey,
          updatedAt: saved.updatedAt,
        );
      }
      if (dirty.isNotEmpty) await _reloadBudgets();
    } catch (e) {
      _syncError = '$e';
    }
  }

  /// Push dirty family targets, pull shared ones, and re-check for edits that
  /// raced with the pull. Called from syncNow inside its own try/catch.
  Future<void> _syncFamilyBudgets(
      CloudSync c, List<Ledger> familyLedgers) async {
    for (final budget in await store.dirtyFamilyBudgets()) {
      final saved = await c.upsertFamilyBudget(budget);
      await store.markFamilyBudgetSynced(
        ledgerId: budget.ledgerId,
        period: budget.period,
        periodKey: budget.periodKey,
        updatedAt: saved.updatedAt,
      );
    }
    await _pullFamilyBudgets(c, familyLedgers);
    final pending = await store.dirtyFamilyBudgets();
    for (final budget in pending) {
      // A push from another device may have raced with a newer local edit.
      final saved = await c.upsertFamilyBudget(budget);
      await store.markFamilyBudgetSynced(
        ledgerId: budget.ledgerId,
        period: budget.period,
        periodKey: budget.periodKey,
        updatedAt: saved.updatedAt,
      );
    }
  }

  /// Pulls family targets from the server (last-write-wins by updated_at).
  Future<void> _pullFamilyBudgets(CloudSync c, List<Ledger> familyLedgers) async {
    if (familyLedgers.isEmpty) return;
    final remote = await c.pullFamilyBudgets(
      [for (final l in familyLedgers) l.id],
    );
    var changed = false;
    for (final row in remote) {
      if (await store.applyRemoteFamilyBudget(row)) changed = true;
    }
    if (changed) {
      await _reloadBudgets();
    }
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
      if ((cloud?.isEnabled ?? false) && isCloudSignedIn) {
        try {
          await cloud!.createFamilyRemote(ledger, owner);
          await cloud!.upsertLedger(ledger);
        } catch (e) {
          _syncError = '$e';
          // The family still exists locally; retry the upload on next sync.
          await store.markFamilyPendingUpload(ledger.id);
        }
      } else {
        // Signed out / local mode: remember it so the family is uploaded under
        // the real account after sign-in (otherwise the cloud family would
        // never exist and the user could not dissolve it).
        await store.markFamilyPendingUpload(ledger.id);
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

  // ---------------------------------------------------------- ledger editing
  /// Creates a new empty personal ledger owned by the current user.
  Future<Ledger> createPersonal(String name) async {
    final ledger = await store.createPersonalLedger(
      ownerId: _userId,
      name: name,
    );
    await _reloadLedgers();
    await setActiveLedger(ledger.id);
    return ledger;
  }

  /// Renames any ledger (personal owner only; family owner only).
  Future<void> renameLedger(Ledger ledger, String name) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty) throw StateError('请输入账本名称');
    if (ledger.isFamily && !permissions.canManageFamily(ledger)) {
      throw StateError('只有账主可以修改家庭账本名称');
    }
    if (!ledger.isFamily && ledger.ownerId != _userId) {
      throw StateError('只有账本拥有者可以修改名称');
    }
    await store.renameLedger(ledger.id, trimmed);
    await _reloadLedgers();
    if (_activeLedger?.id == ledger.id) {
      _activeLedger = _findLedger(ledger.id);
    }
    notifyListeners();
    _scheduleSync();
  }

  /// Whether the current user may delete [ledger] from this device.
  /// Personal ledgers: only their owner. Family ledgers: the owner (dissolve
  /// the whole family) or a plain member (leave the family).
  bool canDeleteLedger(Ledger ledger) {
    if (ledger.isFamily) {
      final fid = ledger.familyId;
      if (fid == null) return false;
      return permissions.canManageFamily(ledger) ||
          permissions.canLeaveFamily(ledger);
    }
    return ledger.ownerId == _userId;
  }

  /// Deletes [ledger] from this device.
  ///
  /// * Personal ledger: removes it and all its local entries/budgets.
  /// * Family ledger, owner: dissolves the family (server + members' access).
  /// * Family ledger, member: leaves the family.
  ///
  /// If the deleted ledger was active, another ledger is selected; when none
  /// remains a fresh "我的账本" is created so the app is always usable.
  Future<void> deleteLedger(Ledger ledger) async {
    if (!canDeleteLedger(ledger)) {
      throw StateError(
        ledger.isFamily ? '只有账主可以删除家庭账本，成员可以退出家庭' : '只有账本拥有者可以删除账本',
      );
    }
    final cloudOn = cloud?.isEnabled ?? false;
    if (ledger.isFamily) {
      final fid = ledger.familyId!;
      final pending = await store.pendingFamilyUploads();
      // A family that was never uploaded (created while signed out, e.g. a
      // fresh install before login) exists only on this device. Its cloud
      // delete is a no-op, which deleteFamily treats as already deleted.
      if (cloudOn && isCloudSignedIn && !pending.contains(ledger.id)) {
        if (permissions.canManageFamily(ledger)) {
          await cloud!.deleteFamily(fid);
        } else {
          await cloud!.leaveFamily(fid);
        }
      }
      await store.clearFamilyPendingUpload(ledger.id);
    }
    await store.purgeLedger(ledger.id);
    await _reloadLedgers();
    if (_activeLedger?.id == ledger.id) {
      _activeLedger = _ledgers.isNotEmpty ? _ledgers.first : null;
      _categoryFilter = null;
      _search = '';
    }
    if (_ledgers.isEmpty) {
      final fresh = await store.createPersonalLedger(ownerId: _userId);
      await _reloadLedgers();
      _activeLedger = fresh;
    }
    await store.setMeta('active_ledger', _activeLedger!.id);
    await _reloadEntries();
    await _reloadMembers();
    await _reloadBudgets();
    notifyListeners();
  }

  /// Uploads locally-created families that never reached the cloud (created
  /// while signed out, or a previous upload attempt failed/was made with the
  /// placeholder 'local' owner). Called from [syncNow] and before deleting a
  /// family. Never steals ownership: only families owned by the signed-in user
  /// are pushed.
  Future<void> _pushPendingFamilies() async {
    final c = cloud;
    if (c == null || !c.isEnabled || !isCloudSignedIn) return;
    final pending = await store.pendingFamilyUploads();
    if (pending.isEmpty) return;
    for (final ledgerId in pending) {
      final ledger = _findLedger(ledgerId);
      if (ledger == null || !ledger.isFamily || ledger.ownerId != _userId) {
        // Deleted or not ours (e.g. account switched): drop the marker.
        await store.clearFamilyPendingUpload(ledgerId);
        continue;
      }
      var owner = (await store.membersOf(ledger.familyId!))
          .where((m) => m.userId == _userId && m.isOwner)
          .toList();
      if (owner.isEmpty) {
        owner = [
          FamilyMember(
            familyId: ledger.familyId!,
            userId: _userId,
            displayName: _displayName,
            role: 'owner',
            joinedAt: DateTime.now().millisecondsSinceEpoch,
          ),
        ];
        await store.upsertMember(owner.first);
      }
      try {
        await c.createFamilyRemote(ledger, owner.first);
        await c.upsertLedger(ledger);
        await store.clearFamilyPendingUpload(ledgerId);
      } catch (e) {
        // Keep the marker so the next sync retries; don't lose the family.
        _syncError ??= '家庭「${ledger.name}」尚未上传到云端：$e';
        debugPrint('Pending family upload failed ($ledgerId): $e');
      }
    }
  }

  /// Updates the nickname shown in the app and (when signed in) in the cloud
  /// account metadata and family member lists.
  Future<void> updateDisplayName(String rawName) async {
    final name = rawName.trim();
    if (name.isEmpty) throw StateError('请输入昵称');
    if (name.length > 20) throw StateError('昵称最多 20 个字');
    if (name == _displayName) return;
    final c = cloud;
    if (c != null && c.isEnabled && isCloudSignedIn) {
      await c.updateDisplayName(name);
    }
    _displayName = name;
    await store.setMeta('display_name', name);
    final memberships = await store.updateMemberDisplayName(_userId, name);
    if (c != null && c.isEnabled && isCloudSignedIn) {
      for (final member in memberships) {
        try {
          await c.updateMemberDisplayName(
            member.familyId,
            member.userId,
            name,
          );
        } catch (e) {
          // The local nickname is already saved; sync retries later.
          _syncError = '$e';
        }
      }
    }
    await _reloadMembers();
    notifyListeners();
    _scheduleSync();
  }

  // ------------------------------------------------------------- assets API
  // ------------------------------------------------------------ avatar API
  /// Saves the signed-in user's avatar locally (base64 JPEG) and uploads it
  /// to the server profile table so family and other devices see it.
  /// Pass an empty string to remove the avatar. Returns an error message when
  /// the upload failed (the local save still succeeded), or null on success.
  Future<String?> updateAvatar(String avatarBase64) async {
    final value = avatarBase64.trim();
    final c = cloud;
    final signedIn = c != null && c.isEnabled && isCloudSignedIn;
    String? uploadError;
    if (signedIn) {
      try {
        await c.updateAvatar(value);
        await store.setMeta(_avatarDirtyKey, '0');
      } catch (e) {
        uploadError = e.toString().replaceFirst('CloudException: ', '');
        // Keep the local copy and retry on the next sync.
        await store.setMeta(_avatarDirtyKey, '1');
      }
    } else {
      // Not signed in yet: mark pending so the avatar is uploaded after the
      // next sign-in sync.
      await store.setMeta(_avatarDirtyKey, '1');
    }
    if (value.isEmpty) {
      await store.deleteAvatar(_userId);
    } else {
      await store.upsertAvatar(CachedAvatar(
        userId: _userId,
        avatarBase64: value,
        updatedAt: DateTime.now().millisecondsSinceEpoch,
      ));
    }
    await _reloadAvatars();
    notifyListeners();
    if (signedIn && uploadError == null) _scheduleSync();
    return uploadError;
  }

  static const String _avatarDirtyKey = 'avatar_dirty';

  /// Uploads a locally changed avatar that failed to reach the server before.
  Future<void> _pushDirtyAvatar(CloudSync c) async {
    if (await store.getMeta(_avatarDirtyKey) != '1') return;
    final value = await store.avatarFor(_userId);
    await c.updateAvatar(value?.avatarBase64 ?? '');
    await store.setMeta(_avatarDirtyKey, '0');
  }

  /// Pulls avatars visible to this user and caches them locally.
  Future<void> _pullAvatars(CloudSync c) async {
    final remote = await c.pullAvatars();
    // A local change that could not be uploaded yet must not be overwritten
    // by the older server copy.
    final ownDirty = await store.getMeta(_avatarDirtyKey) == '1';
    var changed = false;
    for (final avatar in remote) {
      if (ownDirty && avatar.userId == _userId) continue;
      final local = await store.avatarFor(avatar.userId);
      if (avatar.avatarBase64.isEmpty) {
        // A removed avatar should disappear from the cache too.
        if (local != null && local.avatarBase64.isNotEmpty) {
          await store.deleteAvatar(avatar.userId);
          changed = true;
        }
        continue;
      }
      if (local == null ||
          local.avatarBase64 != avatar.avatarBase64 ||
          local.updatedAt != avatar.updatedAt) {
        await store.upsertAvatar(avatar);
        changed = true;
      }
    }
    if (changed) await _reloadAvatars();
  }

  Future<AssetAccount> addAssetAccount({
    required String name,
    required AssetKind kind,
    required String category,
    required int balanceCents,
  }) async {
    final account = await store.addAssetAccount(
      name: name,
      kind: kind,
      category: category,
      balanceCents: balanceCents,
    );
    await _reloadAssets();
    notifyListeners();
    return account;
  }

  Future<void> updateAssetAccount({
    required String id,
    required String name,
    required AssetKind kind,
    required String category,
    required int balanceCents,
  }) async {
    await store.updateAssetAccount(
      id: id,
      name: name,
      kind: kind,
      category: category,
      balanceCents: balanceCents,
    );
    await _reloadAssets();
    notifyListeners();
  }

  Future<void> deleteAssetAccount(String id) async {
    await store.deleteAssetAccount(id);
    await _reloadAssets();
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
    // The first sync after joining only records a baseline, so the family's
    // existing entries and members do not trigger notifications.
    _notifJustJoinedLedgers.add(ledger.id);
    _notifBaselineLedgers.remove(ledger.id);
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
    await store.claimLocalFamilyLedgers(_userId);
    await _reloadLedgers();
    notifyListeners();
    await syncNow();
    if (_familyNotificationsEnabled) unawaited(_ensurePushRegistered());
  }

  Future<String?> signUp(String email, String password, String name) async {
    final user = await cloud!.signUpWithPassword(email, password, name);
    if (cloud!.currentUser != null) {
      _userId = user.id;
      _displayName = name;
      await store.setMeta('user_id', _userId);
      await store.setMeta('display_name', _displayName);
      await store.claimLocalPersonalLedgers(_userId);
      await store.claimLocalFamilyLedgers(_userId);
      await _reloadLedgers();
      notifyListeners();
      await syncNow();
      if (_familyNotificationsEnabled) unawaited(_ensurePushRegistered());
      return null;
    }
    return '注册成功，请到邮箱点击确认链接后再登录';
  }

  Future<void> signOut() async {
    await _unregisterPushTokenBestEffort();
    _pushTokenRegistered = false;
    await cloud?.signOut();
    _lastSyncedAt = null;
      _databaseUsage = null;
      _usageError = null;
      _usageLoading = false;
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

  // ------------------------------------------------- family notifications
  /// Enables or disables 「家庭成员通知」 and persists the choice.
  ///
  /// Enabling initializes the local-notification plugin and asks Android for
  /// the POST_NOTIFICATIONS runtime permission (Android 13+). If permission
  /// is denied the switch stays off and a [StateError] is thrown for the UI.
  /// Disabling simply persists the flag. Notification problems never touch
  /// the cloud sync data flow.
  Future<void> setFamilyNotificationsEnabled(bool enabled) async {
    if (!enabled) {
      // Stop server-side push for this device as well (best effort).
      await _unregisterPushTokenBestEffort();
      await store.setMeta(familyNotificationsMetaKey, '0');
      _familyNotificationsEnabled = false;
      _pushTokenRegistered = false;
      notifyListeners();
      return;
    }
    if (!FamilyNotifications.isSupported) {
      throw StateError('当前设备暂不支持本地通知');
    }
    final initialized = await FamilyNotifications.initialize();
    if (!initialized) {
      throw StateError('通知服务初始化失败，请稍后重试');
    }
    final granted = await FamilyNotifications.requestPermission();
    if (granted == false) {
      // Denied: keep the persisted flag and the switch off.
      await store.setMeta(familyNotificationsMetaKey, '0');
      _familyNotificationsEnabled = false;
      notifyListeners();
      throw StateError('没有通知权限，请在系统设置中允许通知');
    }
    await store.setMeta(familyNotificationsMetaKey, '1');
    _familyNotificationsEnabled = true;
    notifyListeners();
    // Obtain the Huawei push token in the background (HMS may not exist on
    // non-Huawei phones); local notifications still work meanwhile.
    if (isCloudSignedIn) unawaited(_ensurePushRegistered());
  }

  // ----------------------------------------------------------- Huawei push
  /// Requests this device's Huawei push token (if not already known) and
  /// registers it on the server so family updates can reach the phone even
  /// when the app is closed. Never throws; failures simply leave the local
  /// notification path active and are retried on the next sync.
  Future<void>? _pushEnsuring;

  Future<void> _ensurePushRegistered() {
    // Coalesce concurrent callers (init + sync + switch toggle).
    return _pushEnsuring ??= _doEnsurePushRegistered().whenComplete(() {
      _pushEnsuring = null;
    });
  }

  Future<void> _doEnsurePushRegistered() async {
    if (!_familyNotificationsEnabled || !isCloudSignedIn) return;
    if (!HuaWeiPushService.isAndroid) return;
    final c = cloud;
    if (c == null || !c.isEnabled) return;
    final token = await HuaWeiPushService.getToken();
    if (token == null || token.isEmpty) return;
    await _registerPushTokenValue(token);
  }

  Future<void> _registerPushTokenValue(String token) async {
    final c = cloud;
    if (c == null || !c.isEnabled || !isCloudSignedIn) return;
    final previous = _pushToken;
    await store.setMeta(_pushTokenMetaKey, token);
    _pushToken = token;
    try {
      await c.registerPushToken(token);
      _pushTokenRegistered = true;
      await store.setMeta(_pushTokenRegisteredMetaKey, '1');
      await store.setMeta(_pushUnregisterPendingKey, '0');
      // HMS rotated the token: remove the stale one for this account.
      if (previous != null && previous.isNotEmpty && previous != token) {
        try {
          await c.unregisterPushToken(previous);
        } catch (_) {}
      }
    } catch (e) {
      // Table not created yet / offline: foreground local notifications
      // remain the fallback, and the next sync retries this registration.
      _pushTokenRegistered = false;
      await store.setMeta(_pushTokenRegisteredMetaKey, '0');
      debugPrint('HuaWeiPush register failed: $e');
    }
  }

  /// Called by the HMS token stream when the SDK refreshes the token.
  void _onPushTokenUpdated(String token) {
    if (!_familyNotificationsEnabled || !isCloudSignedIn) return;
    unawaited(_registerPushTokenValue(token));
  }

  Future<void> _unregisterPushTokenBestEffort() async {
    final token = _pushToken;
    final c = cloud;
    if (token == null || token.isEmpty) return;
    if (c == null || !c.isEnabled || !isCloudSignedIn) return;
    try {
      await c.unregisterPushToken(token);
      _pushTokenRegistered = false;
      await store.setMeta(_pushTokenRegisteredMetaKey, '0');
      await store.setMeta(_pushUnregisterPendingKey, '0');
    } catch (e) {
      // Offline: remember to remove the server token on the next sync so a
      // phone that switched notifications off stops receiving pushes.
      await store.setMeta(_pushUnregisterPendingKey, '1');
      debugPrint('HuaWeiPush unregister failed: $e');
    }
  }

  /// Detects other members' updates for the family ledgers just pulled and
  /// shows at most one aggregated local notification per successful sync.
  /// `before` holds the snapshots taken before pulling; `pulled` are the
  /// family ledger ids that took part in this sync round.
  Future<void> _notifyFamilyUpdates(
    Map<String, FamilySnapshot> before,
    List<String> pulled,
  ) async {
    try {
      if (!_familyNotificationsEnabled ||
          !FamilyNotifications.isSupported ||
          _pushTokenRegistered ||
          pulled.isEmpty) {
        return;
      }
      final changes = <FamilyChange>[];
      for (final ledgerId in pulled) {
        final prior = before[ledgerId];
        if (prior == null) continue;
        final snapshot = await store.entriesForLedger(
          ledgerId,
          includeDeleted: true,
        );
        var afterMembers = const <FamilyMember>[];
        final familyId = _findLedger(ledgerId)?.familyId;
        if (familyId != null) afterMembers = await store.membersOf(familyId);
        final firstSync = _notifBaselineLedgers.add(ledgerId);
        final justJoined = _notifJustJoinedLedgers.remove(ledgerId);
        if (justJoined || (firstSync && prior.hasNoEntries)) {
          // First sync of a ledger without any local history (new device or
          // just joined): only record a baseline, so the pulled history never
          // produces a burst of notifications. A ledger that already had
          // local entries is compared normally, so updates missed while the
          // app was closed are still reported on the next sync.
          continue;
        }
        final summary = FamilyChangeDetector.detect(
          before: prior,
          after: FamilySnapshot.from(
            entries: snapshot,
            members: afterMembers,
          ),
          selfUserId: _userId,
        );
        if (summary.isNotEmpty) {
          changes.addAll(summary.changes);
        }
      }
      if (changes.isEmpty) return;
      await FamilyNotifications.show(
        title: FamilyUpdateSummary.title,
        body: FamilyUpdateSummary(changes).body,
      );
    } catch (e) {
      debugPrint('FamilyNotifications: 检查家庭变更失败: $e');
    }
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
      //    First push families created locally while signed out (or whose
      //    previous upload failed), so this account becomes their cloud owner.
      await _pushPendingFamilies();
      final remoteLedgers = await c.pullLedgers();
      for (final rl in remoteLedgers) {
        if (_findLedger(rl.id) == null) {
          await store.applyRemoteLedger(rl);
        }
      }
      await _reloadLedgers();
      _activeLedger ??= _ledgers.isNotEmpty ? _ledgers.first : null;

      // Snapshot the locally stored family state before pulling anything so
      // remote changes can be attributed to other members afterwards. A
      // snapshot failure here must never break the sync itself.
      final familyLedgers = _ledgers
          .where((l) => l.isFamily && l.familyId != null)
          .toList(growable: false);
      final beforeSnapshots = <String, FamilySnapshot>{};
      if (_familyNotificationsEnabled && FamilyNotifications.isSupported) {
        for (final ledger in familyLedgers) {
          try {
            final familyId = ledger.familyId!;
            beforeSnapshots[ledger.id] = FamilySnapshot.from(
              entries: await store.entriesForLedger(
                ledger.id,
                includeDeleted: true,
              ),
              members: await store.membersOf(familyId),
            );
          } catch (e) {
            debugPrint('FamilyNotifications: 读取同步前快照失败: $e');
          }
        }
      }

      // 0b. Retry the Huawei push token registration (first enable while
      //     offline, or the device_tokens table was created later). A saved
      //     token is re-uploaded inline; asking HMS for a token can take a
      //     while and must not delay the entry sync, so it runs unawaited.
      if (_familyNotificationsEnabled) {
        final saved = _pushToken;
        if (saved != null && !_pushTokenRegistered) {
          try {
            await _registerPushTokenValue(saved);
          } catch (e) {
            debugPrint('HuaWeiPush register retry: $e');
          }
        } else if (saved == null) {
          unawaited(_ensurePushRegistered());
        }
      } else if (await store.getMeta(_pushUnregisterPendingKey) == '1') {
        await _unregisterPushTokenBestEffort();
      }

      // 1. push local dirty entries
      final dirty = await store.dirtyEntries();
      final pushedFamilyEntryIds = <String>[];
      for (final e in dirty) {
        await c.upsertEntry(e);
        await store.markSynced(e.id);
        if (_findLedger(e.ledgerId)?.isFamily ?? false) {
          pushedFamilyEntryIds.add(e.id);
        }
      }
      // 1a. Ask the server to push these changes to the OTHER family members
      //     (Huawei Push Kit). Best effort: a missing Edge Function or a
      //     non-Huawei receiver must never make the entry sync fail.
      if (pushedFamilyEntryIds.isNotEmpty) {
        try {
          await c.notifyFamilyEntryChanges(pushedFamilyEntryIds);
        } catch (e) {
          debugPrint('HuaWeiPush notify failed: $e');
        }
      }
      // 1b. Family targets and avatars are optional extras: when the cloud
      // database has not been upgraded yet (table missing) the rest of the
      // sync must keep working. Keep a hint in syncError for the user.
      var featureError = false;
      try {
        await _syncFamilyBudgets(c, familyLedgers);
      } catch (e) {
        featureError = true;
        _syncError = '家庭目标同步失败：请先在云端执行更新后的 supabase/schema.sql：$e';
        debugPrint(_syncError);
      }
      // retry a pending avatar upload (changed while offline / signed out)
      try {
        await _pushDirtyAvatar(c);
      } catch (e) {
        debugPrint('Avatar upload retry: $e');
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
      await _reloadBudgets();
      try {
        await _pullAvatars(c);
      } catch (e) {
        // Profiles table may not exist yet on an older database.
        debugPrint('Avatars: $e');
        if (!featureError) {
          _syncError = '头像同步失败：请先在云端执行更新后的 supabase/schema.sql：$e';
        }
      }
      if (_familyNotificationsEnabled && FamilyNotifications.isSupported) {
        await _notifyFamilyUpdates(
          beforeSnapshots,
          [
            for (final l in familyLedgers)
              if (beforeSnapshots.containsKey(l.id)) l.id,
          ],
        );
      }
      _lastSyncedAt = DateTime.now();
      // Best-effort capacity bar refresh; its failure never fails a sync.
      unawaited(refreshDatabaseUsage());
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
