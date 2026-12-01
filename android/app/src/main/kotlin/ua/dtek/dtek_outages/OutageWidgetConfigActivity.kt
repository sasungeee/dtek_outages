package ua.dtek.dtek_outages

import android.app.Activity
import android.app.AlertDialog
import android.appwidget.AppWidgetManager
import android.content.ComponentName
import android.content.Intent
import android.os.Bundle

class OutageWidgetConfigActivity : Activity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val id = intent.getIntExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, AppWidgetManager.INVALID_APPWIDGET_ID)
        val result = Intent().putExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, id)
        setResult(RESULT_CANCELED, result)
        val manager = AppWidgetManager.getInstance(this)
        if (manager.getAppWidgetInfo(id)?.provider != ComponentName(this, OutageWidgetProvider::class.java)) {
            finish()
            return
        }

        val store = ScheduleStore(this)
        val addresses = store.addresses()
        val dialog = AlertDialog.Builder(this)
            .setTitle("Адреса віджета")
            .setNegativeButton("Скасувати") { _, _ -> finish() }
            .setOnCancelListener { finish() }
        if (addresses.isEmpty()) {
            dialog.setMessage("Спочатку збережіть адресу в програмі.")
                .setPositiveButton("Відкрити програму") { _, _ ->
                    startActivity(Intent(this, MainActivity::class.java))
                    finish()
                }
        } else {
            val selected = store.selection(id) ?: addresses.firstOrNull { it.pinned }?.id
            var checked = addresses.indexOfFirst { it.id == selected }
            dialog.setSingleChoiceItems(addresses.map { it.label }.toTypedArray(), checked) { current, index ->
                checked = index
                (current as AlertDialog).getButton(AlertDialog.BUTTON_POSITIVE).isEnabled = true
            }.setPositiveButton("Зберегти") { _, _ ->
                val address = addresses[checked]
                store.select(id, address.id)
                ScheduleClock(this).addressesChanged()
                if (store.snapshot(address.id) == null) ScheduleRefreshJob.enqueue(this)
                setResult(RESULT_OK, result)
                finish()
            }
        }
        val picker = dialog.show()
        if (addresses.isNotEmpty()) {
            picker.getButton(AlertDialog.BUTTON_POSITIVE).isEnabled =
                picker.listView.checkedItemPosition >= 0
        }
    }
}
