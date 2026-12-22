import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

/// Thin wrapper around flutter_local_notifications for local-only family
/// ledger updates ("家庭成员通知").
///
/// * [initialize] is best-effort and called once from `main()`; failures are
///   swallowed so they can never block startup.
/// * No permission is requested here. The Android 13+ runtime permission is
///   requested by `AppState.setFamilyNotificationsEnabled(true)` only after
///   the user explicitly turns the switch on.
/// * [show] never throws; notification failures must not break sync.
class FamilyNotifications {
  FamilyNotifications._();

  /// Stable id so a newer sync summary replaces the previous one instead of
  /// stacking up notifications in the shade.
  static const int _notificationId = 7001;

  static const String _channelId = 'family_updates';
  static const String _channelName = '家庭账本动态';
  static const String _channelDescription = '家庭成员加入或记账时提醒';

  /// Fixed GUID identifying the Windows toast activation callback.
  static const String _windowsGuid = 'c1f0c9e2-8a4f-4a8f-9a9e-3f3b6a4d2e71';

  static final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();

  static bool _initialized = false;
  static Future<bool>? _initializing;

  /// Whether local notifications are available on this platform build.
  /// Only Android and Windows are wired up; elsewhere [show] is a no-op.
  static bool get isSupported {
    if (kIsWeb) return false;
    return Platform.isAndroid || Platform.isWindows;
  }

  /// Initializes the plugin. Safe to call multiple times and concurrently:
  /// concurrent callers share the same in-flight initialization. A failed
  /// attempt is not cached, so enabling the switch can retry later. Never
  /// throws.
  static Future<bool> initialize() async {
    if (_initialized) return true;
    final running = _initializing;
    if (running != null) return running;
    final future = _doInitialize();
    _initializing = future;
    try {
      return await future;
    } finally {
      if (identical(_initializing, future)) _initializing = null;
    }
  }

  static Future<bool> _doInitialize() async {
    if (!isSupported) {
      debugPrint('FamilyNotifications: 当前平台不支持本地通知，已跳过初始化');
      return false;
    }
    try {
      const android = AndroidInitializationSettings('@mipmap/ic_launcher');
      const windows = WindowsInitializationSettings(
        appName: '爱记账',
        appUserModelId: 'Yancy.LedgerApp',
        guid: _windowsGuid,
      );
      const settings = InitializationSettings(
        android: android,
        windows: windows,
      );
      final ok = await _plugin.initialize(settings: settings);
      _initialized = ok ?? false;
      if (!_initialized) {
        debugPrint('FamilyNotifications: 通知插件初始化返回失败');
      }
    } catch (e) {
      // e.g. MissingPluginException in tests or unsupported builds.
      _initialized = false;
      debugPrint('FamilyNotifications: 通知插件初始化失败: $e');
    }
    return _initialized;
  }

  /// Asks Android for the runtime notification permission (Android 13+;
  /// a no-op returning the system state on older versions). Must only be
  /// called in response to an explicit user action. Returns null when the
  /// platform has no such permission prompt (Windows) or the check failed.
  static Future<bool?> requestPermission() async {
    if (!isSupported || !Platform.isAndroid) return null;
    try {
      final android = _plugin.resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>();
      return await android?.requestNotificationsPermission();
    } catch (e) {
      debugPrint('FamilyNotifications: 请求通知权限失败: $e');
      return null;
    }
  }

  /// Shows (or replaces) the aggregated family update notification.
  /// Returns true when the platform accepted it; errors are swallowed.
  static Future<bool> show({required String title, required String body}) async {
    if (!isSupported) return false;
    if (!_initialized) {
      final ok = await initialize();
      if (!ok) return false;
    }
    try {
      final androidDetails = AndroidNotificationDetails(
        _channelId,
        _channelName,
        channelDescription: _channelDescription,
        importance: Importance.high,
        priority: Priority.high,
        styleInformation: BigTextStyleInformation(body),
      );
      const windowsDetails = WindowsNotificationDetails();
      final details = NotificationDetails(
        android: androidDetails,
        windows: windowsDetails,
      );
      await _plugin.show(
        id: _notificationId,
        title: title,
        body: body,
        notificationDetails: details,
      );
      return true;
    } catch (e) {
      debugPrint('FamilyNotifications: 显示通知失败: $e');
      return false;
    }
  }
}
