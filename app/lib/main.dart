import 'dart:async';
import 'dart:io' show Platform;
import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'state/app_state.dart';
import 'startup.dart';
import 'sync/supabase_cloud_sync.dart';
import 'theme/app_theme.dart';
import 'ui/pages/add_entry_page.dart';
import 'ui/pages/family_page.dart';
import 'ui/pages/home_page.dart';
import 'ui/pages/mine_page.dart';
import 'ui/pages/stats_page.dart';

Future<void> main() async {
  // The native window is already on screen with a warm launch background
  // (see android/app/src/main/res/drawable*/launch_background.xml and the
  // Windows runner). Paint the first Flutter frame *before* the slow async
  // initialization so the user sees the branded splash page instead of an
  // empty/black native window.
  WidgetsFlutterBinding.ensureInitialized();
  _applyImmersiveSystemBars();
  runApp(const SplashHost());
}

/// Makes the Android system bars (status + gesture/3-button navigation)
/// transparent and lets the app draw underneath them, so the warm background
/// extends behind the glass tab bar instead of showing a black navigation bar
/// on phones. Also switches the system bar icons to dark (the app is always
/// light) and disables the Android 10+ contrast scrim that otherwise paints a
/// translucent black band over the gesture bar.
///
/// Harmless no-op on desktop platforms (SystemChrome just posts a message
/// nobody listens to).
void _applyImmersiveSystemBars() {
  if (Platform.isAndroid) {
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  }
  _setImmersiveOverlayStyle();
}

void _setImmersiveOverlayStyle() {
  SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
    statusBarColor: Color(0x00000000),
    statusBarIconBrightness: Brightness.dark,
    statusBarBrightness: Brightness.light,
    systemStatusBarContrastEnforced: false,
    systemNavigationBarColor: Color(0x00000000),
    systemNavigationBarDividerColor: Color(0x00000000),
    systemNavigationBarIconBrightness: Brightness.dark,
    systemNavigationBarContrastEnforced: false,
  ));
}

/// System overlay style for pages. Wrapping the app in an [AnnotatedRegion]
/// keeps the transparent/light-bar style active even if a dialog, keyboard
/// or a route transition re-applies some other style.
const SystemUiOverlayStyle kImmersiveSystemUiStyle = SystemUiOverlayStyle(
  statusBarColor: Color(0x00000000),
  statusBarIconBrightness: Brightness.dark,
  statusBarBrightness: Brightness.light,
  systemStatusBarContrastEnforced: false,
  systemNavigationBarColor: Color(0x00000000),
  systemNavigationBarDividerColor: Color(0x00000000),
  systemNavigationBarIconBrightness: Brightness.dark,
  systemNavigationBarContrastEnforced: false,
);

/// Shows [LedgerSplash] while the app boots, then swaps to [LedgerApp] once
/// the database, session and initial data are ready.
///
/// The splash is a real Flutter route (not a fake delay): [main] starts the
/// initialization after `runApp`, the splash keeps at least [_minSplash] on
/// screen for brand continuity, and [SplashHost] cross-fades into the app.
class SplashHost extends StatefulWidget {
  const SplashHost({super.key});

  @override
  State<SplashHost> createState() => _SplashHostState();
}

class _SplashHostState extends State<SplashHost> {
  /// Brand splash minimum display time so the logo does not flash by.
  static const Duration _minSplash = Duration(milliseconds: 900);

  bool _ready = false;
  AppState? _state;
  String? _error;
  bool _disposed = false;

  @override
  void initState() {
    super.initState();
    _bootstrap();
  }

  Future<void> _bootstrap() async {
    final started = DateTime.now();
    try {
      final state = await initializeApp();
      final elapsed = DateTime.now().difference(started);
      final remaining = _minSplash - elapsed;
      if (remaining > Duration.zero) {
        await Future<void>.delayed(remaining);
      }
      if (_disposed || !mounted) {
        state.dispose();
        return;
      }
      setState(() {
        _state = state;
        _ready = true;
      });
    } catch (e) {
      if (_disposed || !mounted) return;
      setState(() => _error = '$e');
    }
  }

  @override
  void dispose() {
    _disposed = true;
    // Once handed over, AppState belongs to LedgerApp and must stay alive.
    if (!_ready) _state?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = _state;
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 420),
      switchInCurve: Curves.easeOut,
      switchOutCurve: Curves.easeIn,
      child: state != null && _ready
          ? LedgerApp(
              key: const ValueKey('ledger-app'),
              state: state,
            )
          : AnnotatedRegion<SystemUiOverlayStyle>(
              value: kImmersiveSystemUiStyle,
              child: MaterialApp(
                key: const ValueKey('ledger-splash-app'),
                title: '爱记账',
                debugShowCheckedModeBanner: false,
                theme: AppTheme.light(),
                home: LedgerSplash(error: _error),
              ),
            ),
    );
  }
}

/// Full-screen brand splash shown while the app is starting.
///
/// Matches the native launch screen (warm cream + red rounded app icon) so the
/// hand-off from the Android/Windows window to Flutter is seamless. The bottom
/// label and progress dots fade in after a short beat; when startup fails the
/// page shows a clear message instead of hanging forever.
class LedgerSplash extends StatefulWidget {
  const LedgerSplash({super.key, this.error});

  /// Startup failure message; when set, the splash shows an error state.
  final String? error;

  @override
  State<LedgerSplash> createState() => _LedgerSplashState();
}

class _LedgerSplashState extends State<LedgerSplash>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _fadeIn;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 700),
    );
    _fadeIn = CurvedAnimation(parent: _controller, curve: Curves.easeOut);
    _controller.forward();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final error = widget.error;
    return Scaffold(
      backgroundColor: const Color(0xFFFBF3EA),
      body: Stack(
        fit: StackFit.expand,
        children: [
          // Soft warm glow behind the logo, echoing the app's AppBackground.
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Color(0xFFFDF6EE), Color(0xFFF9EDE2), Color(0xFFF4E6DD)],
              ),
            ),
          ),
          SafeArea(
            child: Column(
              children: [
                const Spacer(flex: 5),
                Container(
                  width: 132,
                  height: 132,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(34),
                    boxShadow: const [
                      BoxShadow(
                        color: Color(0x33241210),
                        blurRadius: 30,
                        offset: Offset(0, 14),
                      ),
                    ],
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(34),
                    child: Image.asset(
                      'assets/brand/app_logo.png',
                      key: const ValueKey('splash-logo'),
                      fit: BoxFit.cover,
                      filterQuality: FilterQuality.medium,
                    ),
                  ),
                ),
                const SizedBox(height: 22),
                const Text(
                  '爱记账',
                  style: TextStyle(
                    fontSize: 30,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 4,
                    color: Color(0xFF1D1D1F),
                    decoration: TextDecoration.none,
                  ),
                ),
                const SizedBox(height: 8),
                const Text(
                  '3 秒记一笔 · 把日子记清楚',
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w500,
                    letterSpacing: 1.2,
                    color: Color(0xFF8A7A6B),
                    decoration: TextDecoration.none,
                  ),
                ),
                const Spacer(flex: 6),
                SizedBox(
                  height: 46,
                  child: Center(
                    child: error != null
                        ? Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 32),
                            child: Text(
                              '启动失败：$error',
                              textAlign: TextAlign.center,
                              maxLines: 3,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 12.5,
                                color: Color(0xFFB3452F),
                                height: 1.5,
                                decoration: TextDecoration.none,
                              ),
                            ),
                          )
                        : FadeTransition(
                            opacity: _fadeIn,
                            child: const _SplashLoading(),
                          ),
                  ),
                ),
                const SizedBox(height: 24),
                const Text(
                  '个人账本 · 家庭共享',
                  style: TextStyle(
                    fontSize: 11.5,
                    letterSpacing: 1.5,
                    color: Color(0xFFB5A596),
                    decoration: TextDecoration.none,
                  ),
                ),
                const SizedBox(height: 26),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Three softly pulsing dots under the tagline while startup is in progress.
class _SplashLoading extends StatefulWidget {
  const _SplashLoading();

  @override
  State<_SplashLoading> createState() => _SplashLoadingState();
}

class _SplashLoadingState extends State<_SplashLoading>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1200),
    )..repeat();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var i = 0; i < 3; i++) ...[
              if (i > 0) const SizedBox(width: 8),
              Opacity(
                opacity: _dotOpacity(i),
                child: Container(
                  width: 7,
                  height: 7,
                  decoration: BoxDecoration(
                    color: const Color(0xFFE5483C),
                    shape: BoxShape.circle,
                  ),
                ),
              ),
            ],
          ],
        );
      },
    );
  }

  double _dotOpacity(int index) {
    final t = (_controller.value + index * 0.2) % 1.0;
    // Smooth 0.25..1 pulse using a cosine wave.
    return 0.25 + 0.75 * (0.5 - 0.5 * math.cos(2 * math.pi * t));
  }
}

/// Root widget after startup: provides [AppState] and the MaterialApp shell.
class LedgerApp extends StatelessWidget {
  const LedgerApp({super.key, required this.state});

  final AppState state;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: state,
      builder: (context, _) => AnnotatedRegion<SystemUiOverlayStyle>(
        value: kImmersiveSystemUiStyle,
        child: AppScope(
          state: state,
          child: MaterialApp(
            // Follows the user's custom app name (「我的 → 应用名称」).
            title: state.appName,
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
        ),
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
