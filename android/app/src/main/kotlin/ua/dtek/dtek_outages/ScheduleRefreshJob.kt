package ua.dtek.dtek_outages

import android.app.job.JobInfo
import android.app.job.JobParameters
import android.app.job.JobScheduler
import android.app.job.JobService
import android.content.ComponentName
import android.content.Context
import android.os.Handler
import android.os.Looper
import android.util.Log
import io.flutter.FlutterInjector
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.dart.DartExecutor
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

internal const val SCHEDULE_CHANNEL = "ua.dtek.dtek_outages/schedules"

internal fun publishSchedule(context: Context, call: MethodCall, result: MethodChannel.Result) {
    try {
        ScheduleClock(context).publish(call.arguments as Map<*, *>)
        result.success(null)
    } catch (error: Exception) {
        Log.w("Schedules", "Unable to publish schedule", error)
        result.error("publish_failed", error.message, null)
    }
}

class ScheduleRefreshJob : JobService() {
    private val main = Handler(Looper.getMainLooper())
    private var engine: FlutterEngine? = null

    override fun onStartJob(params: JobParameters): Boolean {
        return try {
            val flutter = FlutterEngine(applicationContext)
            engine = flutter
            MethodChannel(flutter.dartExecutor.binaryMessenger, SCHEDULE_CHANNEL)
                .setMethodCallHandler { call, result ->
                    when (call.method) {
                        "publish" -> publishSchedule(applicationContext, call, result)
                        "finished" -> {
                            result.success(null)
                            main.post {
                                if (engine === flutter) {
                                    releaseEngine()
                                    jobFinished(params, false)
                                }
                            }
                        }
                        else -> result.notImplemented()
                    }
                }
            val bundle = FlutterInjector.instance().flutterLoader().findAppBundlePath()
            flutter.dartExecutor.executeDartEntrypoint(
                DartExecutor.DartEntrypoint(bundle, "refreshSchedules"),
            )
            true
        } catch (error: RuntimeException) {
            Log.w("ScheduleRefreshJob", "Unable to start refresh", error)
            releaseEngine()
            false
        }
    }

    override fun onStopJob(params: JobParameters): Boolean {
        releaseEngine()
        return false
    }

    override fun onDestroy() {
        releaseEngine()
        super.onDestroy()
    }

    private fun releaseEngine() {
        val current = engine ?: return
        engine = null
        current.destroy()
    }

    companion object {
        const val ID = 16015

        fun enqueue(context: Context) {
            val scheduler = context.getSystemService(JobScheduler::class.java)
            if (scheduler.getPendingJob(ID) != null) return
            val job = JobInfo.Builder(ID, ComponentName(context, ScheduleRefreshJob::class.java))
                .setRequiredNetworkType(JobInfo.NETWORK_TYPE_ANY)
                .build()
            if (scheduler.schedule(job) != JobScheduler.RESULT_SUCCESS) {
                Log.w("ScheduleRefreshJob", "Android declined the refresh job")
            }
        }
    }
}
