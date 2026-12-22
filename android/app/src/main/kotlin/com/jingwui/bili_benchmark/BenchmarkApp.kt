package com.jingwui.bili_benchmark

import android.Manifest
import android.app.Activity
import android.app.Application
import android.content.pm.PackageManager
import android.os.Build
import android.os.Bundle
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.FlutterEngineCache
import io.flutter.embedding.engine.dart.DartExecutor
import io.flutter.plugin.common.MethodChannel
import java.lang.ref.WeakReference

/**
 * 持有进程级缓存 FlutterEngine。
 *
 * Activity 被销毁（切后台、从最近任务划掉）时引擎与 Dart isolate 不销毁，
 * 配合 [AsrForegroundService] 让本地字幕提取在后台继续，重新打开 App 直接接管原状态。
 */
class BenchmarkApp : Application() {
    companion object {
        const val MAIN_ENGINE_ID = "up_insight_main_engine"
        const val ASR_BACKGROUND_CHANNEL = "com.jingwui.bili_benchmark/asr_background"
        private const val NOTIFICATION_PERMISSION_REQUEST = 9301
    }

    private var currentActivity: WeakReference<Activity>? = null

    override fun onCreate() {
        super.onCreate()
        registerActivityLifecycleCallbacks(object : ActivityLifecycleCallbacks {
            override fun onActivityCreated(activity: Activity, savedInstanceState: Bundle?) {}
            override fun onActivityStarted(activity: Activity) {}
            override fun onActivityResumed(activity: Activity) {
                currentActivity = WeakReference(activity)
            }
            override fun onActivityPaused(activity: Activity) {}
            override fun onActivityStopped(activity: Activity) {}
            override fun onActivitySaveInstanceState(activity: Activity, outState: Bundle) {}
            override fun onActivityDestroyed(activity: Activity) {
                if (currentActivity?.get() === activity) currentActivity = null
            }
        })

        val cache = FlutterEngineCache.getInstance()
        if (cache.get(MAIN_ENGINE_ID) == null) {
            val engine = FlutterEngine(this)
            cache.put(MAIN_ENGINE_ID, engine)
            registerAsrBackgroundChannel(engine)
            engine.dartExecutor.executeDartEntrypoint(
                DartExecutor.DartEntrypoint.createDefault()
            )
        }
    }

    private fun registerAsrBackgroundChannel(engine: FlutterEngine) {
        MethodChannel(engine.dartExecutor.binaryMessenger, ASR_BACKGROUND_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "start" -> {
                        requestNotificationPermissionIfNeeded()
                        AsrForegroundService.start(
                            this,
                            call.argument<String>("title").orEmpty(),
                            call.argument<String>("detail").orEmpty(),
                            call.argument<Number>("percent")?.toInt(),
                        )
                        result.success(true)
                    }
                    "update" -> {
                        AsrForegroundService.update(
                            this,
                            call.argument<String>("title").orEmpty(),
                            call.argument<String>("detail").orEmpty(),
                            call.argument<Number>("percent")?.toInt(),
                        )
                        result.success(true)
                    }
                    "stop" -> {
                        AsrForegroundService.stop(this)
                        result.success(true)
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun requestNotificationPermissionIfNeeded() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) return
        if (checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) ==
            PackageManager.PERMISSION_GRANTED
        ) {
            return
        }
        val activity = currentActivity?.get() ?: return
        try {
            activity.requestPermissions(
                arrayOf(Manifest.permission.POST_NOTIFICATIONS),
                NOTIFICATION_PERMISSION_REQUEST,
            )
        } catch (_: Exception) {
        }
    }
}