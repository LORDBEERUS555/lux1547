package ca.luxsoftware.lux1547

import android.content.ComponentName
import android.content.pm.PackageManager
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity: FlutterFragmentActivity () {
    // This is a hack to prevent media_kit from hard-crashing the app
    override fun finishAfterTransition() {
        moveTaskToBack(true)
    }

    // Lux1547 v2: launcher identity channel. The app has two launcher
    // aliases (see the manifest): the normal Lux1547 entry and the
    // Weather disguise. Dart asks which one launched us and toggles
    // between them for the disguise setting.
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "lux1547/launcher")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "getEntryPoint" -> {
                        val launched = intent?.component?.className ?: ""
                        result.success(if (launched.contains("WeatherEntry")) "weather" else "lux")
                    }
                    "setDisguised" -> {
                        val disguised = call.argument<Boolean>("disguised") ?: false
                        setAliasEnabled("ca.luxsoftware.lux1547.WeatherEntry", disguised)
                        setAliasEnabled("ca.luxsoftware.lux1547.Lux1547Entry", !disguised)
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun setAliasEnabled(className: String, enabled: Boolean) {
        packageManager.setComponentEnabledSetting(
            ComponentName(packageName, className),
            if (enabled) PackageManager.COMPONENT_ENABLED_STATE_ENABLED
            else PackageManager.COMPONENT_ENABLED_STATE_DISABLED,
            PackageManager.DONT_KILL_APP
        )
    }
}
