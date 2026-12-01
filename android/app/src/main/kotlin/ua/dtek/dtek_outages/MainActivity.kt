package ua.dtek.dtek_outages

import android.Manifest
import android.app.AlarmManager
import android.app.NotificationManager
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.provider.Settings
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, SCHEDULE_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "publish" -> publishSchedule(this, call, result)
                    "addressesChanged" -> {
                        ScheduleClock(this).addressesChanged()
                        result.success(null)
                        requestSchedulePermissions()
                    }
                    else -> result.notImplemented()
                }
            }
    }

    override fun onResume() {
        super.onResume()
        val clock = ScheduleClock(this)
        clock.ensurePoll()
        clock.updateDisplay()
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == NOTIFICATION_PERMISSION && grantResults.firstOrNull() == PackageManager.PERMISSION_GRANTED) {
            ScheduleClock(this).updateDisplay()
            requestSchedulePermissions()
        }
    }

    private fun requestSchedulePermissions() {
        val store = ScheduleStore(this)
        if (store.addresses().isEmpty()) return
        val preferences = store.preferences

        if (Build.VERSION.SDK_INT >= 33 &&
            checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED
        ) {
            if (!preferences.getBoolean("asked_notifications", false)) {
                preferences.edit().putBoolean("asked_notifications", true).apply()
                requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), NOTIFICATION_PERMISSION)
            }
            return
        }

        if (Build.VERSION.SDK_INT >= 31 &&
            getSystemService(NotificationManager::class.java).areNotificationsEnabled() &&
            !getSystemService(AlarmManager::class.java).canScheduleExactAlarms() &&
            !preferences.getBoolean("asked_exact_alarms", false)
        ) {
            preferences.edit().putBoolean("asked_exact_alarms", true).apply()
            startActivity(Intent(Settings.ACTION_REQUEST_SCHEDULE_EXACT_ALARM, Uri.parse("package:$packageName")))
        }
    }

    companion object {
        private const val NOTIFICATION_PERMISSION = 1501
    }
}
