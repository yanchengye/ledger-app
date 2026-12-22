import 'dart:async';
import 'dart:io' show Platform;
import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:ledger_core/ledger_core.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart' show databaseFactory, getDatabasesPath;
import 'package:sqflite_common_ffi/sqflite_ffi.dart'
    show databaseFactoryFfi, sqfliteFfiInit;

import 'services/family_notifications.dart';
import 'state/app_state.dart';
import 'sync/cloud_sync.dart';
import 'sync/supabase_cloud_sync.dart';
import 'theme/app_theme.dart';
import 'ui/pages/add_entry_page.dart';
import 'ui/pages/family_page.dart';
import 'ui/pages/home_page.dart';
import 'ui/pages/mine_page.dart';
import 'ui/pages/stats_page.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Local notifications for family updates. Best-effort: initialize() never
  // throws and requests no permission; the switch on the Mine page does that.
  try {
    await FamilyNotifications.initialize();
  } catch (e) {
    debugPrint('本地通知初始化失败，已跳过: $e');
  }
  // sqflite's bundled plugin only covers Android/iOS/macOS. On Windows/Linux
  // use its FFI implementation (bundled sqlite3 library via native assets).
  if (Platform.isWindows || Platform.isLinux) {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  }
  final dbPath = p.join(await getDatabasesPath(), 'ledger.db');
  final store = await LedgerStore.open(databaseFactory, dbPath);

  CloudSync? cloud;
  if (SupabaseCloudSync.isConfigured()) {
    try {
      cloud = await SupabaseCloudSync.create();
    } catch (e) {
      debugPrint('Supabase 初始化失败，进入本地模式: $e');
    }
  }

  final state = AppState(store: store, cloud: cloud);
  await state.init();

  runApp(LedgerApp(state: state));
}

class LedgerApp extends StatelessWidget {
  const LedgerApp({super.key, required this.state});

  final AppState state;

  @override
  Widget build(BuildContext context) {
    return AppScope(
      state: state,
      child: MaterialApp(
        title: '爱记账',
        debugShowCheckedModeBanner: false,
        theme: AppTheme.light(),
        locale: const Locale('zh', 'CN'),
        supportedLocales: const [Locale('zh', 'CN'), Locale('en')],
        localizationsDelegates: const [
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        home: const AppShell(),
      ),
    );
  }
}

class AppShell extends StatefulWidget {
  const AppShell({super.key});

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> with WidgetsBindingObserver {
  int _tab = 0;
  Timer? _heartbeat;

  static const _tabs = [
    (Icons.home_rounded, Icons.home_outlined, '首页'),
    (Icons.pie_chart, Icons.pie_chart_outline, '统计'),
    (Icons.group_rounded, Icons.group_outlined, '家庭'),
    (Icons.person, Icons.person_outline, '我的'),
  ];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // Best-effort heartbeat so a Supabase free project is not paused for
    // inactivity after 7 days. No user data is touched.
    _heartbeat = Timer.periodic(const Duration(days: 2), (_) {
      final cloud = AppScope.read(context).cloud;
      if (cloud is SupabaseCloudSync) unawaited(cloud.heartbeat());
    });
  }

  @override
  void dispose() {
    _heartbeat?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      final app = AppScope.read(context);
      if (app.isCloudSignedIn) unawaited(app.syncNow());
    }
  }

  Future<void> _openAdd() async {
    final app = AppScope.read(context);
    if (app.activeLedger == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('还没有账本，请先创建账本')),
      );
      return;
    }
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute(builder: (_) => const AddEntryPage()),
    );
    if (!mounted || saved != true) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(const SnackBar(content: Text('已记一笔')));
  }

  @override
  Widget build(BuildContext context) {
    final pages = [
      const HomePage(),
      const StatsPage(),
      const FamilyPage(),
      const MinePage(),
    ];

    return Scaffold(
      extendBody: true,
      backgroundColor: const Color(0xFFF3E9DF),
      body: AppBackground(
        child: SafeArea(
          bottom: false,
          child: IndexedStack(
            index: _tab,
            children: [for (final page in pages) page],
          ),
        ),
      ),
      floatingActionButton: null,
      bottomNavigationBar: _GlassTabBar(
        index: _tab,
        tabs: _tabs,
        onSelect: (i) => setState(() => _tab = i),
        onAdd: _openAdd,
      ),
    );
  }
}

class _GlassTabBar extends StatelessWidget {
  const _GlassTabBar({
    required this.index,
    required this.tabs,
    required this.onSelect,
    required this.onAdd,
  });

  final int index;
  final List<(IconData, IconData, String)> tabs;
  final ValueChanged<int> onSelect;
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      minimum: const EdgeInsets.fromLTRB(14, 0, 14, 14),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(31),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 24, sigmaY: 24),
          child: Container(
            height: 62,
            decoration: BoxDecoration(
              color: const Color(0xA6FFFFFF),
              borderRadius: BorderRadius.circular(31),
              border: Border.all(color: const Color(0xDBFFFFFF)),
              boxShadow: const [
                BoxShadow(
                  color: Color(0x26503C28),
                  blurRadius: 34,
                  offset: Offset(0, 14),
                ),
              ],
            ),
            child: Row(
              children: [
                _tabItem(0),
                _tabItem(1),
                Expanded(
                  child: Center(
                    child: GestureDetector(
                      onTap: onAdd,
                      child: Container(
                        width: 48,
                        height: 48,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          gradient: const LinearGradient(
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                            colors: [Color(0xFF4CC8BD), Color(0xFF0E9A97)],
                          ),
                          border: Border.all(
                            color: const Color(0x9FFFFFFF),
                            width: 3,
                          ),
                          boxShadow: const [
                            BoxShadow(
                              color: Color(0x99129693),
                              blurRadius: 18,
                              offset: Offset(0, 9),
                            ),
                          ],
                        ),
                        child: const Icon(Icons.add, color: Colors.white, size: 24),
                      ),
                    ),
                  ),
                ),
                _tabItem(2),
                _tabItem(3),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _tabItem(int i) {
    final t = tabs[i];
    final active = index == i;
    final color = active ? AppColors.primary : const Color(0xFF8B8279);
    return Expanded(
      child: InkWell(
        onTap: () => onSelect(i),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(active ? t.$1 : t.$2, size: 21, color: color),
            const SizedBox(height: 3),
            Text(t.$3,
                style: TextStyle(
                  fontSize: 10,
                  color: color,
                  fontWeight: active ? FontWeight.w600 : FontWeight.w500,
                  height: 1,
                )),
          ],
        ),
      ),
    );
  }
}
