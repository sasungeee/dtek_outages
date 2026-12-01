package ua.dtek.dtek_outages

import android.app.AlarmManager
import android.app.PendingIntent
import android.app.job.JobScheduler
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.Build
import android.util.Log

internal class ScheduleClock(private val context: Context) {
    private val store = ScheduleStore(context)
    private val alarms = context.getSystemService(AlarmManager::class.java)
    private val notifications = ScheduleNotifications(context)

    fun publish(payload: Map<*, *>) {
        val id = payload["addressId"] as String
        val startedAt = (payload["startedAt"] as Number).toLong()
        val addresses = store.addresses()
        val address = addresses.firstOrNull { it.id == id } ?: return
        val old = store.snapshot(id)
        if (old != null && old.startedAt > startedAt) return
        val current = store.save(id, payload)
        if (old != null && current.hasChangedSince(old)) notifications.scheduleChanged(address)
        updateDisplay(addresses)
    }

    fun addressesChanged() {
        val addresses = store.addresses()
        store.removeObsoleteData(addresses, System.currentTimeMillis())
        updateDisplay(addresses)
        ensurePoll(addresses)
    }

    fun updateDisplay(addresses: List<Address> = store.addresses()) {
        val now = System.currentTimeMillis()
        OutageWidgetProvider.updateAll(context, addresses, now)

        var nextReminder: Long? = null
        var nextWidgetChange: Long? = null

        val widgetAddresses = OutageWidgetProvider.selectedAddresses(context, addresses)
        for (address in addresses) {
            val snapshot = store.snapshot(address.id) ?: continue
            if (address.id in widgetAddresses) {
                for (segment in snapshot.segments) {
                    val boundary = when {
                        segment.start > now -> segment.start
                        segment.end > now -> segment.end
                        else -> continue
                    }
                    nextWidgetChange = minOf(nextWidgetChange ?: boundary, boundary)
                }
            }

            for (change in snapshot.changes()) {
                val next = change.next
                if (next.start <= now) continue
                if (change.before == LightState.outage && next.state == LightState.possible) continue
                val remindAt = next.start - REMINDER_LEAD
                if (remindAt > now) {
                    nextReminder = minOf(nextReminder ?: remindAt, remindAt)
                    continue
                }
                val key = "reminder:${address.id}:${next.state}:${next.start}"
                if (!store.preferences.contains(key) && notifications.reminder(address, change, now)) {
                    store.preferences.edit().putBoolean(key, true).apply()
                }
            }
        }

        if (widgetAddresses.isNotEmpty()) {
            val midnight = kyivDate(now).plusDays(1).atStartOfDay(kyivZone).toInstant().toEpochMilli()
            nextWidgetChange = minOf(nextWidgetChange ?: midnight, midnight)
        }
        scheduleDisplayAlarm(WIDGET, nextWidgetChange)
        scheduleDisplayAlarm(REMINDER, nextReminder)
    }

    fun ensurePoll(addresses: List<Address> = store.addresses(), reset: Boolean = false) {
        val existing = pendingIntent(POLL, PendingIntent.FLAG_NO_CREATE)
        if (addresses.isEmpty()) {
            existing?.cancel()
            context.getSystemService(JobScheduler::class.java).cancel(ScheduleRefreshJob.ID)
            return
        }
        if (existing != null && !reset) return
        val now = System.currentTimeMillis()
        val next = now - Math.floorMod(now - REMINDER_LEAD, POLL_INTERVAL) + POLL_INTERVAL
        val intent = pendingIntent(POLL, PendingIntent.FLAG_UPDATE_CURRENT) ?: return
        alarms.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, next, intent)
    }

    private fun scheduleDisplayAlarm(action: String, time: Long?) {
        if (time == null) {
            pendingIntent(action, PendingIntent.FLAG_NO_CREATE)?.let(alarms::cancel)
            return
        }
        val intent = pendingIntent(action, PendingIntent.FLAG_UPDATE_CURRENT) ?: return
        if (Build.VERSION.SDK_INT < 31 || alarms.canScheduleExactAlarms()) {
            try {
                alarms.setExactAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, time, intent)
                return
            } catch (error: SecurityException) {
                Log.w("ScheduleClock", "Exact alarms are unavailable", error)
            }
        }
        alarms.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, time, intent)
    }

    private fun pendingIntent(action: String, flags: Int): PendingIntent? = PendingIntent.getBroadcast(
        context, 0, Intent(context, ScheduleAlarmReceiver::class.java).setAction(action),
        PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_ONE_SHOT or flags,
    )

    companion object {
        const val POLL = "ua.dtek.dtek_outages.POLL"
        const val WIDGET = "ua.dtek.dtek_outages.WIDGET"
        const val REMINDER = "ua.dtek.dtek_outages.REMINDER"
        private const val REMINDER_LEAD = 15 * 60_000L
        private const val POLL_INTERVAL = 30 * 60_000L
    }
}

class ScheduleAlarmReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val clock = ScheduleClock(context)
        when (intent.action) {
            ScheduleClock.POLL -> {
                val store = ScheduleStore(context)
                val addresses = store.addresses()
                clock.ensurePoll(addresses, reset = true)
                store.removeObsoleteData(addresses, System.currentTimeMillis())
                clock.updateDisplay(addresses)
                if (addresses.isNotEmpty()) ScheduleRefreshJob.enqueue(context)
            }
            ScheduleClock.WIDGET, ScheduleClock.REMINDER -> clock.updateDisplay()
            else -> {
                clock.ensurePoll(reset = true)
                clock.updateDisplay()
            }
        }
    }
}
