package ua.dtek.dtek_outages

import android.content.Context
import android.util.Log
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.time.Instant
import java.time.ZoneId

internal val kyivZone: ZoneId = ZoneId.of("Europe/Kyiv")
internal fun kyivDate(time: Long) = Instant.ofEpochMilli(time).atZone(kyivZone).toLocalDate()

internal data class Address(
    val id: String,
    val label: String,
    val pinned: Boolean,
)

internal enum class LightState {
    light, outage, possible, unknown;

    val changeLabel: String
        get() = when (this) {
            light -> "Увімкнення"
            outage -> "Вимкнення"
            possible -> "Можливе відключення"
            unknown -> "Стан невідомий"
        }
}

internal data class Segment(val start: Long, val end: Long, val state: LightState) {
    fun contains(time: Long) = time >= start && time < end
}

internal data class ScheduleChange(val before: LightState, val next: Segment)

internal data class ScheduleDay(val date: String, val segments: List<Segment>)

internal data class ScheduleSnapshot(val startedAt: Long, val days: List<ScheduleDay>) {
    val segments get() = days.flatMap { it.segments }

    fun hasChangedSince(previous: ScheduleSnapshot): Boolean {
        val oldDays = previous.days.associateBy { it.date }
        return days.any { day ->
            day.segments != oldDays[day.date]?.segments.orEmpty()
        }
    }

    fun changes(): List<ScheduleChange> = segments.zipWithNext().mapNotNull { (before, after) ->
        if (before.end == after.start &&
            before.state != after.state &&
            before.state != LightState.unknown &&
            after.state != LightState.unknown
        ) {
            ScheduleChange(before.state, after)
        } else null
    }
}

internal class ScheduleStore(private val context: Context) {
    val preferences = context.getSharedPreferences("outage_schedules", Context.MODE_PRIVATE)

    fun addresses(): List<Address> {
        // path_provider's Android application documents directory is app_flutter.
        val file = File(context.getDir("flutter", Context.MODE_PRIVATE), "saved_addresses_v1.json")
        if (!file.exists()) return emptyList()
        return runCatching {
            val data = JSONArray(file.readText())
            List(data.length()) { index ->
                val entry = data.getJSONObject(index)
                Address(
                    entry.getString("id"),
                    listOf("city", "street", "house").joinToString(", ") { entry.getString(it) },
                    entry.optBoolean("isPinned"),
                )
            }.sortedByDescending { it.pinned }
        }.getOrElse {
            Log.w("ScheduleStore", "Unable to read saved addresses", it)
            emptyList()
        }
    }

    fun selection(widgetId: Int): String? = preferences.getString("widget:$widgetId", null)

    fun select(widgetId: Int, addressId: String) {
        preferences.edit().putString("widget:$widgetId", addressId).apply()
    }

    fun forgetWidget(widgetId: Int) {
        preferences.edit().remove("widget:$widgetId").apply()
    }

    fun snapshot(addressId: String): ScheduleSnapshot? {
        val raw = preferences.getString("schedule:$addressId", null) ?: return null
        return runCatching { decode(JSONObject(raw)) }.getOrNull()
    }

    fun save(addressId: String, payload: Map<*, *>): ScheduleSnapshot {
        val data = JSONObject(payload)
        val snapshot = decode(data)
        preferences.edit().putString("schedule:$addressId", data.toString()).apply()
        return snapshot
    }

    fun removeObsoleteData(addresses: List<Address>, now: Long) {
        val liveIds = addresses.map { it.id }.toSet()
        val editor = preferences.edit()
        for (key in preferences.all.keys) {
            when {
                key.startsWith("schedule:") && key.substringAfter(':') !in liveIds -> editor.remove(key)
                key.startsWith("reminder:") && (key.substringAfterLast(':').toLongOrNull() ?: 0L) <= now ->
                    editor.remove(key)
            }
        }
        editor.apply()
    }

    private fun decode(data: JSONObject): ScheduleSnapshot {
        val days = data.getJSONArray("days")
        return ScheduleSnapshot(
            data.getLong("startedAt"),
            List(days.length()) { index ->
                val day = days.getJSONObject(index)
                val segments = day.getJSONArray("segments")
                ScheduleDay(day.getString("date"), List(segments.length()) { slot ->
                    val segment = segments.getJSONObject(slot)
                    Segment(
                        segment.getLong("start"),
                        segment.getLong("end"),
                        LightState.valueOf(segment.getString("state")),
                    )
                })
            },
        )
    }
}
