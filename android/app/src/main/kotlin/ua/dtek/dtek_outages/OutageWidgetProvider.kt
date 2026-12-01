package ua.dtek.dtek_outages

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.graphics.Color
import android.os.Build
import android.os.Bundle
import android.util.SizeF
import android.util.TypedValue
import android.view.View
import android.widget.RemoteViews
import java.time.Instant
import java.time.format.DateTimeFormatter

class OutageWidgetProvider : AppWidgetProvider() {
    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) {
        val store = ScheduleStore(context)
        val addresses = store.addresses()
        val now = System.currentTimeMillis()
        for (id in ids) render(context, manager, id, store, addresses, now)
        ScheduleClock(context).ensurePoll(addresses)
    }

    override fun onAppWidgetOptionsChanged(context: Context, manager: AppWidgetManager, id: Int, options: Bundle) {
        val store = ScheduleStore(context)
        render(context, manager, id, store, store.addresses(), System.currentTimeMillis(), options)
    }

    override fun onDeleted(context: Context, ids: IntArray) {
        val store = ScheduleStore(context)
        for (id in ids) store.forgetWidget(id)
        ScheduleClock(context).updateDisplay()
    }

    override fun onRestored(context: Context, oldIds: IntArray, newIds: IntArray) {
        val store = ScheduleStore(context)
        for ((old, new) in oldIds.zip(newIds)) {
            if (old == new) continue
            store.selection(old)?.let { store.select(new, it) }
            store.forgetWidget(old)
        }
    }

    companion object {
        private val clockFormat = DateTimeFormatter.ofPattern("HH:mm").withZone(kyivZone)

        internal fun updateAll(context: Context, addresses: List<Address>, now: Long) {
            val manager = AppWidgetManager.getInstance(context)
            val store = ScheduleStore(context)
            for (id in widgetIds(context, manager)) render(context, manager, id, store, addresses, now)
        }

        internal fun selectedAddresses(context: Context, addresses: List<Address>): Set<String> {
            val manager = AppWidgetManager.getInstance(context)
            val store = ScheduleStore(context)
            return widgetIds(context, manager).asSequence().mapNotNull { selected(store, it, addresses)?.id }.toSet()
        }

        private fun widgetIds(context: Context, manager: AppWidgetManager) =
            manager.getAppWidgetIds(ComponentName(context, OutageWidgetProvider::class.java))

        private fun selected(store: ScheduleStore, id: Int, addresses: List<Address>): Address? {
            val chosen = store.selection(id)
            if (chosen != null) return addresses.firstOrNull { it.id == chosen }
            // Widgets already installed before address selection was introduced follow the pinned address.
            return addresses.firstOrNull { it.pinned }
        }

        private fun render(
            context: Context,
            manager: AppWidgetManager,
            id: Int,
            store: ScheduleStore,
            addresses: List<Address>,
            now: Long,
            options: Bundle = manager.getAppWidgetOptions(id),
        ) {
            val address = selected(store, id, addresses)
            val snapshot = address?.let { store.snapshot(it.id) }
            val segments = snapshot?.segments.orEmpty()
            val current = segments.firstOrNull { it.contains(now) }
            val transitions = snapshot?.changes().orEmpty().map { it.next }.filter { it.start > now }
            val firstKnown = if (current == null || current.state == LightState.unknown) {
                segments.firstOrNull { it.start > now && it.state != LightState.unknown }
            } else null
            val next = firstKnown ?: transitions.firstOrNull()
            val following = transitions.firstOrNull { next != null && it.start > next.start }

            val status = when (current?.state) {
                LightState.light -> "Світло зараз є"
                LightState.outage -> "Світла зараз немає"
                LightState.possible -> "Можливе відключення"
                LightState.unknown -> "Стан на цей час не визначений"
                null -> if (address == null) "Оберіть адресу" else "Немає актуального графіка"
            }
            val color = when (current?.state) {
                LightState.light -> 0xFF78CD91.toInt()
                LightState.outage -> 0xFFF57D7D.toInt()
                LightState.possible -> 0xFFF5BE69.toInt()
                else -> Color.LTGRAY
            }
            val nextText = next?.let { describe(it, now) } ?: when {
                address == null || snapshot == null -> "—"
                else -> "Наступна зміна не визначена"
            }

            val openApp = PendingIntent.getActivity(
                context, 0, Intent(context, MainActivity::class.java)
                    .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP),
                PendingIntent.FLAG_IMMUTABLE,
            )
            val settings = PendingIntent.getActivity(
                context, id, Intent(context, OutageWidgetConfigActivity::class.java)
                    .putExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, id),
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )
            fun layout(compact: Boolean) = RemoteViews(context.packageName, R.layout.outage_widget).apply {
                setTextViewText(R.id.widget_address, address?.label ?: "ДТЕК")
                setTextViewText(R.id.widget_status, status)
                setTextColor(R.id.widget_status, color)
                setTextViewText(R.id.widget_next_time, nextText)
                setTextViewText(R.id.widget_following_time, following?.let { describe(it, now) }.orEmpty())
                setViewVisibility(R.id.widget_current_label, if (compact) View.GONE else View.VISIBLE)
                setViewVisibility(R.id.widget_next_label, if (compact) View.GONE else View.VISIBLE)
                setViewVisibility(R.id.widget_following_time, if (!compact && following != null) View.VISIBLE else View.GONE)
                setTextViewTextSize(R.id.widget_status, TypedValue.COMPLEX_UNIT_SP, if (compact) 12f else 14f)
                setTextViewTextSize(R.id.widget_next_time, TypedValue.COMPLEX_UNIT_SP, if (compact) 11f else 12f)
                setOnClickPendingIntent(R.id.widget_root, if (address == null) settings else openApp)
                setOnClickPendingIntent(R.id.widget_settings, settings)
            }

            val expandedHeight = 116f * context.resources.configuration.fontScale
            val views = if (Build.VERSION.SDK_INT >= 31) {
                RemoteViews(mapOf(
                    SizeF(155f, 75f) to layout(compact = true),
                    SizeF(200f, expandedHeight) to layout(compact = false),
                ))
            } else {
                val portrait = layout(
                    compact = options.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH, 250) < 200 ||
                        options.getInt(AppWidgetManager.OPTION_APPWIDGET_MAX_HEIGHT, 150) < expandedHeight,
                )
                val landscape = layout(
                    compact = options.getInt(AppWidgetManager.OPTION_APPWIDGET_MAX_WIDTH, 250) < 200 ||
                        options.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_HEIGHT, 150) < expandedHeight,
                )
                RemoteViews(landscape, portrait)
            }
            manager.updateAppWidget(id, views)
        }

        private fun describe(segment: Segment, now: Long): String {
            val date = kyivDate(segment.start)
            val today = kyivDate(now)
            val time = clockFormat.format(Instant.ofEpochMilli(segment.start))
            val day = when (date) {
                today -> ""
                today.plusDays(1) -> " завтра"
                else -> " ${date.format(DateTimeFormatter.ofPattern("dd.MM"))}"
            }
            return "${segment.state.changeLabel}$day о $time"
        }
    }
}
