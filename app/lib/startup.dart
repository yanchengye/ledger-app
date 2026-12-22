import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:ledger_core/ledger_core.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart' show databaseFactory, getDatabasesPath;
import 'package:sqflite_common_ffi/sqflite_ffi.dart'
    show databaseFactoryFfi, sqfliteFfiInit;

import 'services/family_notifications.dart';
import 'state/app_state.dart';
import 'sync/cloud_sync.dart';
import 'sync/supabase_cloud_sync.dart';

/// All slow startup work (notifications, SQLite, stored Supabase session and
/// the first data load) in one place. [main] paints the splash page first and
/// then awaits this, so the branded launch screen is visible during startup.
Future<AppState> initializeApp() async {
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
  return state;
}