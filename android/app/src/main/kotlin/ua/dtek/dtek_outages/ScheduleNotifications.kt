package ua.dtek.dtek_outages

import android.Manifest
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import java.time.Instant
import java.time.format.DateTimeFormatter

internal class ScheduleNotifications(private val context: Context) {
    private val manager = context.getSystemService(NotificationManager::class.java)
    private val timeFormat = DateTimeFormatter.ofPattern("HH:mm").withZone(kyivZone)

    fun scheduleChanged(address: Address) {
        show("schedule_changes", "Зміни графіка", address.id, "Графік змінився", address.label)
    }

    fun reminder(address: Address, change: ScheduleChange, now: Long): Boolean {
        val next = change.next
        val minutes = (next.start - now + 59_999) / 60_000
        val title = when (next.state) {
            LightState.light -> if (change.before == LightState.possible) {
                "Скоро завершиться період можливого відключення"
            } else "Скоро увімкнуть світло"
            LightState.outage -> "Скоро вимкнуть світло"
            else -> "Можливе відключення"
        }
        val time = timeFormat.format(Instant.ofEpochMilli(next.start))
        return show(
            "outage_reminders",
            "Нагадування про відключення",
            "${address.id}:${next.state}:${next.start}",
            title,
            "${address.label} · О $time (через $minutes хв)",
        )
    }

    private fun show(channel: String, channelName: String, tag: String, title: String, text: String): Boolean {
        if (!manager.areNotificationsEnabled()) return false
        if (Build.VERSION.SDK_INT >= 33 &&
            context.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED
        ) return false

        val notification = if (Build.VERSION.SDK_INT >= 26) {
            manager.createNotificationChannel(NotificationChannel(channel, channelName, NotificationManager.IMPORTANCE_HIGH))
            if (manager.getNotificationChannel(channel)?.importance == NotificationManager.IMPORTANCE_NONE) return false
            Notification.Builder(context, channel)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(context)
                .setDefaults(Notification.DEFAULT_ALL)
                .setPriority(Notification.PRIORITY_HIGH)
        }
        val openApp = PendingIntent.getActivity(
            context, 0, Intent(context, MainActivity::class.java)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP),
            PendingIntent.FLAG_IMMUTABLE,
        )
        manager.notify(tag, 1, notification
            .setSmallIcon(R.drawable.ic_outage_notification)
            .setColor(0xFFFFD500.toInt())
            .setContentTitle(title)
            .setContentText(text)
            .setStyle(Notification.BigTextStyle().bigText(text))
            .setContentIntent(openApp)
            .setAutoCancel(true)
            .build())
        return true
    }
}
