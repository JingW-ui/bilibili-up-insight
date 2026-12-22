package com.jingwui.bili_benchmark

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.IBinder
import android.os.PowerManager

/**
 * 字幕提取前台服务：展示常驻进度通知并持有 PARTIAL_WAKE_LOCK。
 *
 * 转写计算仍由缓存 FlutterEngine 中的 Dart isolate 执行；服务的作用是提高进程优先级，
 * 让用户切到其他 App、锁屏或从最近任务划掉界面后，CPU 与转写任务继续运行。
 */
class AsrForegroundService : Service() {
    companion object {
        const val CHANNEL_ID = "up_insight_asr_extraction"
        const val NOTIFICATION_ID = 4201
        private const val ACTION_START = "com.jingwui.bili_benchmark.action.ASR_START"

        @Volatile private var running = false
        @Volatile private var currentTitle = ""
        @Volatile private var currentDetail = ""
        @Volatile private var currentPercent: Int? = null

        fun start(context: Context, title: String, detail: String, percent: Int?) {
            currentTitle = title
            currentDetail = detail
            currentPercent = percent
            val intent = Intent(context, AsrForegroundService::class.java).apply {
                action = ACTION_START
            }
            try {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                    context.startForegroundService(intent)
                } else {
                    context.startService(intent)
                }
            } catch (_: Exception) {
            }
        }

        fun update(context: Context, title: String, detail: String, percent: Int?) {
            currentTitle = title
            currentDetail = detail
            currentPercent = percent
            if (!running) return
            try {
                val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
                nm.notify(NOTIFICATION_ID, buildNotification(context, title, detail, percent))
            } catch (_: Exception) {
            }
        }

        fun stop(context: Context) {
            running = false
            try {
                context.stopService(Intent(context, AsrForegroundService::class.java))
            } catch (_: Exception) {
            }
        }

        private fun buildNotification(
            context: Context,
            title: String,
            detail: String,
            percent: Int?,
        ): Notification {
            val openIntent = Intent(context, MainActivity::class.java).apply {
                flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
            }
            var piFlags = PendingIntent.FLAG_UPDATE_CURRENT
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                piFlags = piFlags or PendingIntent.FLAG_IMMUTABLE
            }
            val contentIntent = PendingIntent.getActivity(context, 0, openIntent, piFlags)
            val bigText = if (detail.isBlank()) title else "$title\n$detail"
            val pct = percent?.coerceIn(0, 100)
            val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                Notification.Builder(context, CHANNEL_ID)
            } else {
                @Suppress("DEPRECATION")
                Notification.Builder(context)
            }
            builder
                .setSmallIcon(R.drawable.ic_stat_asr)
                .setContentTitle("正在提取字幕")
                .setContentText(detail.ifBlank { title })
                .setStyle(Notification.BigTextStyle().bigText(bigText))
                .setContentIntent(contentIntent)
                .setOngoing(true)
                .setOnlyAlertOnce(true)
                .setShowWhen(false)
                .setCategory(Notification.CATEGORY_PROGRESS)
                .setProgress(100, pct ?: 0, pct == null)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                builder.setForegroundServiceBehavior(Notification.FOREGROUND_SERVICE_IMMEDIATE)
            }
            return builder.build()
        }
    }

    private var wakeLock: PowerManager.WakeLock? = null

    override fun onCreate() {
        super.onCreate()
        ensureChannel()
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        ensureChannel()
        running = true
        val notification = buildNotification(
            this,
            currentTitle,
            currentDetail,
            currentPercent,
        )
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                startForeground(
                    NOTIFICATION_ID,
                    notification,
                    ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC,
                )
            } else {
                startForeground(NOTIFICATION_ID, notification)
            }
        } catch (_: Exception) {
            try {
                startForeground(NOTIFICATION_ID, notification)
            } catch (_: Exception) {
            }
        }
        acquireWakeLock()
        return START_NOT_STICKY
    }

    override fun onDestroy() {
        running = false
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
                stopForeground(STOP_FOREGROUND_REMOVE)
            } else {
                @Suppress("DEPRECATION")
                stopForeground(true)
            }
        } catch (_: Exception) {
        }
        releaseWakeLock()
        super.onDestroy()
    }

    override fun onBind(intent: Intent?): IBinder? = null

    private fun acquireWakeLock() {
        try {
            if (wakeLock?.isHeld == true) return
            val pm = getSystemService(Context.POWER_SERVICE) as PowerManager
            val lock = pm.newWakeLock(
                PowerManager.PARTIAL_WAKE_LOCK,
                "UPInsight:AsrExtraction",
            )
            lock.setReferenceCounted(false)
            // 6 小时兜底，正常转写远短于该时长，结束时主动释放。
            lock.acquire(6L * 60L * 60L * 1000L)
            wakeLock = lock
        } catch (_: Exception) {
        }
    }

    private fun releaseWakeLock() {
        try {
            if (wakeLock?.isHeld == true) wakeLock?.release()
        } catch (_: Exception) {
        }
        wakeLock = null
    }

    private fun ensureChannel() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        if (nm.getNotificationChannel(CHANNEL_ID) != null) return
        val channel = NotificationChannel(
            CHANNEL_ID,
            "字幕提取",
            NotificationManager.IMPORTANCE_LOW,
        ).apply {
            description = "本地语音转字幕的后台进度"
            setShowBadge(false)
            enableVibration(false)
            setSound(null, null)
        }
        nm.createNotificationChannel(channel)
    }
}