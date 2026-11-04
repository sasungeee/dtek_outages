package ua.dtek.dtek_outages

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.content.Context
import android.content.Intent
import android.content.SharedPreferences
import android.graphics.Color
import android.widget.RemoteViews
import es.antonborri.home_widget.HomeWidgetProvider
import org.json.JSONArray
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

class OutageWidgetProvider : HomeWidgetProvider() {
    private data class Segment(
        val start: Long,
        val end: Long,
        val state: String,
    )

    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray,
        widgetData: SharedPreferences,
    ) {
        val segments = readSegments(widgetData.getString("widget_segments_json", "[]"))
        val todayAvailable = widgetData.getString("widget_today_available", "false") == "true"
        val tomorrowAvailable = widgetData.getString("widget_tomorrow_available", "false") == "true"
        val now = System.currentTimeMillis()

        val current = segments.firstOrNull {
            now >= it.start && now < it.end && it.state != "unknown"
        }
        val currentUnknown = segments.any {
            now >= it.start && now < it.end && it.state == "unknown"
        }

        // Keep only real state changes. Adjacent hourly slots with the same
        // state must not look like separate switching events.
        val transitions = mutableListOf<Segment>()
        var previousState = current?.state
        for (segment in segments) {
            if (segment.start <= now || segment.state == "unknown") continue
            if (previousState == null || segment.state != previousState) {
                transitions += segment
                previousState = segment.state
            }
        }

        fun describeTransition(segment: Segment?): String {
            if (segment == null) return "Подальша зміна не визначена"
            val action = when (segment.state) {
                "light" -> "Увімкнення"
                "outage" -> "Вимкнення"
                "possible" -> "Можливе відключення"
                else -> "Зміна"
            }
            return "$action ${formatDateTime(segment.start)}"
        }

        val stateText: String
        val stateColor: Int
        when (current?.state) {
            "light" -> {
                stateText = "Світло зараз є"
                stateColor = Color.rgb(120, 205, 145)
            }
            "outage" -> {
                stateText = "Світла зараз немає"
                stateColor = Color.rgb(245, 125, 125)
            }
            "possible" -> {
                stateText = "Можливе відключення"
                stateColor = Color.rgb(245, 190, 105)
            }
            else -> {
                stateColor = Color.LTGRAY
                stateText = when {
                    currentUnknown -> "Стан на цей час не визначений"
                    todayAvailable -> "Не знайдено поточний інтервал"
                    tomorrowAvailable -> "Графік на сьогодні ще не опубліковано"
                    else -> "Немає актуального графіка"
                }
            }
        }

        val nextText = when {
            current != null -> describeTransition(transitions.getOrNull(0))
            transitions.isNotEmpty() -> "Найближче: ${describeTransition(transitions[0])}"
            segments.isEmpty() -> "Оновіть адресу у програмі"
            else -> "Наступна зміна не визначена"
        }
        val followingText = when {
            current != null -> transitions.getOrNull(1)?.let { describeTransition(it) } ?: ""
            transitions.size > 1 -> describeTransition(transitions[1])
            else -> ""
        }

        for (widgetId in appWidgetIds) {
            val views = RemoteViews(context.packageName, R.layout.outage_widget).apply {
                setTextViewText(R.id.widget_status, stateText)
                setTextViewText(R.id.widget_next_time, nextText)
                setTextViewText(R.id.widget_following_time, followingText)
                setTextColor(R.id.widget_status, stateColor)


                val launchIntent = context.packageManager.getLaunchIntentForPackage(context.packageName)
                if (launchIntent != null) {
                    launchIntent.flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP
                    val pendingIntent = PendingIntent.getActivity(
                        context,
                        4001,
                        launchIntent,
                        PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
                    )
                    setOnClickPendingIntent(R.id.widget_root, pendingIntent)
                }
            }
            appWidgetManager.updateAppWidget(widgetId, views)
        }
    }

    private fun readSegments(raw: String?): List<Segment> {
        if (raw.isNullOrBlank()) return emptyList()
        return try {
            val array = JSONArray(raw)
            buildList {
                for (index in 0 until array.length()) {
                    val item = array.getJSONObject(index)
                    val start = item.getLong("start")
                    val end = item.getLong("end")
                    if (end > start) {
                        add(
                            Segment(
                                start = start,
                                end = end,
                                state = item.optString("state", "unknown").lowercase(Locale.ROOT),
                            ),
                        )
                    }
                }
            }.sortedBy { it.start }
        } catch (_: Exception) {
            emptyList()
        }
    }

    private fun formatDateTime(timestamp: Long): String {
        val date = Date(timestamp)
        val today = SimpleDateFormat("yyyyMMdd", Locale.ROOT).format(Date())
        val eventDay = SimpleDateFormat("yyyyMMdd", Locale.ROOT).format(date)
        val time = SimpleDateFormat("HH:mm", Locale("uk", "UA")).format(date)
        return if (today == eventDay) "о $time" else "завтра о $time"
    }

}
