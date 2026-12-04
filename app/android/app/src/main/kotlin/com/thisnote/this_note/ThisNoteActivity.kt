package com.thisnote.this_note

import android.content.ComponentName
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class ThisNoteActivity : FlutterActivity() {
    private var pendingShare: String? = null
    private var channel: MethodChannel? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        channel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "thisnote/share",
        )
        channel?.setMethodCallHandler { call, result ->
            when (call.method) {
                "getInitialShare" -> {
                    result.success(pendingShare)
                    pendingShare = null
                }
                else -> result.notImplemented()
            }
        }
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "thisnote/task",
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                // 在根页面按返回只把任务退到后台：Activity 活着，
                // 重新点开直接回到原页面，不会从开屏重新冷启动。
                "moveTaskToBack" -> result.success(moveTaskToBack(true))
                else -> result.notImplemented()
            }
        }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "thisnote/brand")
            .setMethodCallHandler { call, result ->
                if (call.method != "setDark") {
                    result.notImplemented()
                } else {
                    val dark = call.arguments as? Boolean
                    if (dark == null) {
                        result.error("invalid_theme", "Expected a dark-mode boolean", null)
                    } else {
                        setLauncherIcon(dark)
                        result.success(null)
                    }
                }
            }
        readShare(intent, initial = true)
    }

    private fun setLauncherIcon(dark: Boolean) {
        val lightEntry = ComponentName(packageName, "$packageName.MainActivity")
        val darkEntry = ComponentName(packageName, "$packageName.DarkLauncher")
        val default = PackageManager.COMPONENT_ENABLED_STATE_DEFAULT
        val requested = if (dark) {
            listOf(
                darkEntry to PackageManager.COMPONENT_ENABLED_STATE_ENABLED,
                lightEntry to PackageManager.COMPONENT_ENABLED_STATE_DISABLED,
            )
        } else {
            listOf(lightEntry to default, darkEntry to default)
        }
        val changes = requested.filter { (entry, state) ->
            packageManager.getComponentEnabledSetting(entry) != state
        }
        if (changes.isEmpty()) return

        val flags = PackageManager.DONT_KILL_APP
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            packageManager.setComponentEnabledSettings(
                changes.map { (entry, state) ->
                    PackageManager.ComponentEnabledSetting(entry, state, flags)
                },
            )
        } else {
            // Enable the requested entry before disabling the old one.
            for ((entry, state) in changes) {
                packageManager.setComponentEnabledSetting(entry, state, flags)
            }
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        readShare(intent, initial = false)
    }

    private fun readShare(intent: Intent?, initial: Boolean) {
        if (intent?.action != Intent.ACTION_SEND) return
        if (intent.type?.startsWith("text/") != true) return
        val text = intent.getStringExtra(Intent.EXTRA_TEXT)?.trim()
        if (text.isNullOrEmpty()) return
        pendingShare = text
        if (!initial) {
            channel?.invokeMethod("sharedText", text)
            pendingShare = null
        }
    }
}
