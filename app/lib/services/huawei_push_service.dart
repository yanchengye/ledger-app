import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:huawei_push/huawei_push.dart' as hms;

/// Huawei Push Kit (HMS) wrapper used to obtain a push token on Huawei /
/// Honor phones. The PHP/Node code on the server side (Supabase Edge Function
/// in `supabase/functions/push-send`) uses these tokens to deliver
/// notifications even when the app is not running.
///
/// Only Android has Push Kit; on Windows or in tests every method is a no-op.
class HuaWeiPushService {
  HuaWeiPushService._();

  static bool _listening = false;
  static StreamSubscription<String>? _tokenSub;
  static StreamSubscription<dynamic>? _messageSub;

  /// Last token received from HMS in this process (may be updated later
  /// through [onTokenUpdated] when HMS rotates it).
  static String? currentToken;

  /// Notified whenever a fresh token arrives from HMS.
  static void Function(String token)? onTokenUpdated;

  static bool get isAndroid =>
      !kIsWeb && Platform.isAndroid;

  /// Subscribes to the HMS token stream and message stream lazily. Safe to
  /// call multiple times. Never throws.
  static Future<void> ensureListening() async {
    if (!isAndroid || _listening) return;
    _listening = true;
    try {
      _tokenSub = hms.Push.getTokenStream.listen((token) {
        if (token.isEmpty) return;
        currentToken = token;
        final cb = onTokenUpdated;
        if (cb != null) {
          try {
            cb(token);
          } catch (e) {
            debugPrint('HuaWeiPush token callback failed: $e');
          }
        }
      }, onError: (Object e) {
        debugPrint('HuaWeiPush token stream error: $e');
      });
      // Data messages that arrive while the app is running. Notification
      // messages are shown by the system itself; data messages can be shown
      // through the local notification plugin. For now log them (the server
      // sends notification-type messages, which the system displays).
      _messageSub = hms.Push.onMessageReceivedStream.listen((msg) {
        debugPrint('HuaWeiPush data message: ${msg.data}');
      }, onError: (Object e) {
        debugPrint('HuaWeiPush message stream error: $e');
      });
    } catch (e) {
      debugPrint('HuaWeiPush subscribe failed: $e');
    }
  }

  /// Requests (or returns the cached) push token. Waits up to [timeout] for
  /// the HMS token stream. Returns null when Push Kit is unavailable (no HMS
  /// Core / non-Huawei device / not configured / timeout). Never throws.
  static Future<String?> getToken({Duration timeout = const Duration(seconds: 12)}) async {
    if (!isAndroid) return null;
    if (currentToken != null && currentToken!.isNotEmpty) return currentToken;
    try {
      await ensureListening();
      // Make sure the SDK has finished its auto-init (reads
      // agconnect-services.json resources injected by the AGConnect gradle plugin).
      try {
        await hms.Push.turnOnPush();
        hms.Push.getToken('');
      } catch (e) {
        debugPrint('HuaWeiPush turnOnPush/getToken failed: $e');
        return null;
      }
      // Poll for a token emitted by the stream.
      final deadline = DateTime.now().add(timeout);
      while (DateTime.now().isBefore(deadline)) {
        if (currentToken != null && currentToken!.isNotEmpty) {
          return currentToken;
        }
        await Future<void>.delayed(const Duration(milliseconds: 300));
      }
    } catch (e) {
      debugPrint('HuaWeiPush getToken failed: $e');
    }
    return null;
  }

  static Future<void> reset() async {
    await _tokenSub?.cancel();
    await _messageSub?.cancel();
    _tokenSub = null;
    _messageSub = null;
    _listening = false;
  }
}
