package com.remah.remah

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.Context
import android.content.Intent
import android.widget.RemoteViews

class VertigoWidgetProvider : AppWidgetProvider() {
    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray
    ) {
        for (appWidgetId in appWidgetIds) {
            updateAppWidget(context, appWidgetManager, appWidgetId)
        }
    }

    companion object {
        const val PREFS_NAME = "vertigo_widget_prefs"

        fun updateAppWidget(
            context: Context,
            appWidgetManager: AppWidgetManager,
            appWidgetId: Int
        ) {
            val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            val remaining = prefs.getInt("remainingKcal", 2000)
            val food = prefs.getInt("foodKcal", 0)
            val exercise = prefs.getInt("exerciseKcal", 0)
            val goal = prefs.getInt("goalKcal", 2000)
            val carbs = prefs.getInt("carbsG", 0)
            val protein = prefs.getInt("proteinG", 0)
            val fat = prefs.getInt("fatG", 0)
            val water = prefs.getInt("waterGlasses", 0)
            val waterGoal = prefs.getInt("waterGoal", 8)

            val views = RemoteViews(context.packageName, R.layout.vertigo_home_widget)
            views.setTextViewText(R.id.widget_goal, "Goal $goal kcal")
            views.setTextViewText(R.id.widget_remaining, remaining.toString())
            views.setTextViewText(R.id.widget_food, food.toString())
            views.setTextViewText(R.id.widget_exercise, exercise.toString())
            views.setTextViewText(R.id.widget_macros, "C ${carbs}g · P ${protein}g · F ${fat}g")
            views.setTextViewText(R.id.widget_water, "Water $water/$waterGoal")

            val launchIntent = Intent(context, MainActivity::class.java).apply {
                flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP
            }
            val pendingIntent = PendingIntent.getActivity(
                context,
                0,
                launchIntent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )
            views.setOnClickPendingIntent(R.id.widget_root, pendingIntent)

            appWidgetManager.updateAppWidget(appWidgetId, views)
        }
    }
}
