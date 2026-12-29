package com.remah.remah

import android.appwidget.AppWidgetManager
import android.content.ComponentName
import android.content.Context
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private val widgetChannel = "com.remah.remah/widget"

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, widgetChannel)
            .setMethodCallHandler { call, result ->
                if (call.method == "updateWidget") {
                    val prefs = getSharedPreferences(
                        VertigoWidgetProvider.PREFS_NAME,
                        Context.MODE_PRIVATE
                    )
                    prefs.edit().apply {
                        putInt("remainingKcal", (call.argument<Int>("remainingKcal") ?: 2000))
                        putInt("foodKcal", (call.argument<Int>("foodKcal") ?: 0))
                        putInt("exerciseKcal", (call.argument<Int>("exerciseKcal") ?: 0))
                        putInt("goalKcal", (call.argument<Int>("goalKcal") ?: 2000))
                        putInt("carbsG", (call.argument<Int>("carbsG") ?: 0))
                        putInt("proteinG", (call.argument<Int>("proteinG") ?: 0))
                        putInt("fatG", (call.argument<Int>("fatG") ?: 0))
                        putInt("waterGlasses", (call.argument<Int>("waterGlasses") ?: 0))
                        putInt("waterGoal", (call.argument<Int>("waterGoal") ?: 8))
                        apply()
                    }
                    val mgr = AppWidgetManager.getInstance(this)
                    val ids = mgr.getAppWidgetIds(
                        ComponentName(this, VertigoWidgetProvider::class.java)
                    )
                    for (id in ids) {
                        VertigoWidgetProvider.updateAppWidget(this, mgr, id)
                    }
                    result.success(true)
                } else {
                    result.notImplemented()
                }
            }
    }
}
