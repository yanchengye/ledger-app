import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Small bridge for the app's own display name on the platforms where Flutter
/// cannot set it directly (and for the Android home-screen shortcut).
class AppWindow {
  AppWindow._();

  static const MethodChannel _channel =
      MethodChannel('com.yancy.ledger_app/app_name');

  /// Sets the native window title (Windows; no-op elsewhere). Never throws.
  static Future<void> setTitle(String name) async {
    if (kIsWeb || name.trim().isEmpty) return;
    try {
      if (Platform.isWindows) {
        await _channel.invokeMethod<void>('setWindowTitle', name);
      } else if (Platform.isAndroid) {
        // The activity label shown in the recents card can follow the name.
        await _channel.invokeMethod<void>('setRecentsTitle', name);
      }
    } catch (e) {
      debugPrint('AppWindow.setTitle: $e');
    }
  }

  /// Android：切换桌面图标名（activity-alias）。[name] 需是「爱记账」或
  /// 「Aileen」之一；其它平台返回 false。真正改桌面图标下方文字，比固定
  /// 快捷方式更彻底。
  static Future<bool> switchLauncherAlias(String name) async {
    if (kIsWeb || !Platform.isAndroid) return false;
    try {
      final ok = await _channel.invokeMethod<bool>('switchLauncherAlias', name);
      return ok ?? false;
    } catch (e) {
      debugPrint('AppWindow.switchLauncherAlias: $e');
      return false;
    }
  }

  /// Android: asks the launcher to pin a home-screen shortcut labelled [name].
  /// Returns true when the launcher accepted the request. The package/icon is
  /// unchanged; this only adds a shortcut with the custom label.
  static Future<bool> pinShortcut(String name) async {
    if (kIsWeb || !Platform.isAndroid) return false;
    try {
      final ok = await _channel.invokeMethod<bool>('pinShortcut', name);
      return ok ?? false;
    } catch (e) {
      debugPrint('AppWindow.pinShortcut: $e');
      return false;
    }
  }

  /// Whether custom launcher labels are supported via pinned shortcuts.
  static bool get supportsShortcutPin =>
      !kIsWeb && Platform.isAndroid;
}
