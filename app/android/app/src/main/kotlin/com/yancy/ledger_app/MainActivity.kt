package com.yancy.ledger_app

import android.app.ActivityManager
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.content.pm.ShortcutInfo
import android.content.pm.ShortcutManager
import android.graphics.drawable.Icon
import android.os.Build
import android.os.Bundle
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/**
 * Hosts the Flutter view and exposes a tiny platform channel for the
 * user-customisable app name:
 *  - setRecentsTitle: update the title shown in the Android recents card
 *    (the manifest launcher label itself cannot be changed at runtime);
 *  - pinShortcut: ask the launcher to pin a home-screen shortcut labelled
 *    with the custom name (Android 8+).
 */
class MainActivity : FlutterActivity() {
    private val channelName = "com.yancy.ledger_app/app_name"
    private val prefsName = "ledger_app_name"

    override fun onCreate(savedInstanceState: Bundle?) {
        val saved = getSharedPreferences(prefsName, Context.MODE_PRIVATE)
            .getString("name", null)
        if (!saved.isNullOrBlank()) {
            title = saved
            applyTaskDescription(saved)
        }
        super.onCreate(savedInstanceState)
    }

    private fun applyTaskDescription(name: String) {
        try {
            setTaskDescription(ActivityManager.TaskDescription(name))
        } catch (e: Exception) {
            // Only cosmetic (recents card).
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "setRecentsTitle" -> {
                        val name = call.arguments as? String
                        if (name.isNullOrBlank()) {
                            result.success(false)
                        } else {
                            try {
                                title = name
                                applyTaskDescription(name)
                                getSharedPreferences(prefsName, Context.MODE_PRIVATE)
                                    .edit().putString("name", name).apply()
                                result.success(true)
                            } catch (e: Exception) {
                                result.success(false)
                            }
                        }
                    }
                    "pinShortcut" -> {
                        val name = call.arguments as? String
                        if (name.isNullOrBlank() || Build.VERSION.SDK_INT < Build.VERSION_CODES.O) {
                            result.success(false)
                        } else {
                            result.success(pinShortcut(name))
                        }
                    }
                    "switchLauncherAlias" -> {
                        val name = call.arguments as? String
                        if (name.isNullOrBlank() || Build.VERSION.SDK_INT < Build.VERSION_CODES.O) {
                            result.success(false)
                        } else {
                            result.success(switchLauncherAlias(name))
                        }
                    }
                    else -> result.notImplemented()
                }
            }
    }

    /**
     * 在「爱记账」与「Aileen」两个 activity-alias 之间切换桌面图标名。
     * 启用选中的 alias、禁用另一个，让 launcher 只显示一个入口。
     */
    private fun switchLauncherAlias(name: String): Boolean {
        return try {
            val pm = packageManager
            val ledgerAlias = ComponentName(this, "com.yancy.ledger_app.NameLedger")
            val aileenAlias = ComponentName(this, "com.yancy.ledger_app.NameAileen")
            val enableLedger = name == "爱记账"
            pm.setComponentEnabledSetting(
                ledgerAlias,
                if (enableLedger) PackageManager.COMPONENT_ENABLED_STATE_ENABLED
                else PackageManager.COMPONENT_ENABLED_STATE_DISABLED,
                PackageManager.DONT_KILL_APP
            )
            pm.setComponentEnabledSetting(
                aileenAlias,
                if (enableLedger) PackageManager.COMPONENT_ENABLED_STATE_DISABLED
                else PackageManager.COMPONENT_ENABLED_STATE_ENABLED,
                PackageManager.DONT_KILL_APP
            )
            true
        } catch (e: Exception) {
            false
        }
    }

    /** Asks the launcher to pin a home-screen shortcut labelled [label]. */
    private fun pinShortcut(label: String): Boolean {
        return try {
            if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return false
            val manager = getSystemService(Context.SHORTCUT_SERVICE) as ShortcutManager
            if (!manager.isRequestPinShortcutSupported) return false
            val intent = Intent(this, MainActivity::class.java).apply {
                action = Intent.ACTION_MAIN
                addCategory(Intent.CATEGORY_LAUNCHER)
                flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP
            }
            val icon = Icon.createWithResource(this, R.mipmap.ic_launcher)
            val shortcut = ShortcutInfo.Builder(this, "custom_name_${label.hashCode()}")
                .setLongLabel(label)
                .setShortLabel(label)
                .setIcon(icon)
                .setIntent(intent)
                .build()
            val callback = android.app.PendingIntent.getBroadcast(
                this,
                0,
                Intent(this, MainActivity::class.java).setAction("com.yancy.ledger_app.SHORTCUT_PINNED"),
                android.app.PendingIntent.FLAG_IMMUTABLE or android.app.PendingIntent.FLAG_UPDATE_CURRENT,
            )
            manager.requestPinShortcut(shortcut, callback.intentSender)
        } catch (e: Exception) {
            false
        }
    }
}
