package com.spor.mobile

import android.appwidget.AppWidgetManager
import android.content.Context
import android.content.SharedPreferences
import android.widget.RemoteViews
import es.antonborri.home_widget.HomeWidgetLaunchIntent
import es.antonborri.home_widget.HomeWidgetProvider

/**
 * Home-screen widget with the next departures of the widget station.
 * The Flutter side (HomeWidgetService) writes the text; this only draws it.
 */
class DepartureWidgetProvider : HomeWidgetProvider() {
    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray,
        widgetData: SharedPreferences,
    ) {
        for (id in appWidgetIds) {
            val views = RemoteViews(context.packageName, R.layout.departure_widget).apply {
                setTextViewText(
                    R.id.widget_station,
                    widgetData.getString("station", null) ?: context.getString(R.string.widget_name),
                )
                setTextViewText(
                    R.id.widget_rows,
                    widgetData.getString("rows", null) ?: context.getString(R.string.widget_empty),
                )
                setTextViewText(R.id.widget_updated, widgetData.getString("updated", ""))
                // Tapping the widget opens the app.
                setOnClickPendingIntent(
                    R.id.widget_root,
                    HomeWidgetLaunchIntent.getActivity(context, MainActivity::class.java),
                )
            }
            appWidgetManager.updateAppWidget(id, views)
        }
    }
}
