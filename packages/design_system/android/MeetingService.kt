package iq.sijil.common

import android.app.*
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.*

// Only a call accepted or started from the visible activity can own this
// service. Never start a microphone in response to a push or a boot event.
class MeetingService : Service() {
    companion object {
        private const val id = 8072
        private const val channel = "sijil_active_call_v1"
        private var lastSync = 0L
        private var lost: Runnable? = null
        private var generation=0L
        private var running=0L
        @JvmStatic fun begin(host: Activity, onLost: Runnable) {
            check(SijilRuntime.visible && lost == null)
            val start = Intent(host, MeetingService::class.java).putExtra("owner",++generation)
            if (Build.VERSION.SDK_INT >= 26) host.startForegroundService(start)
            else host.startService(start)
            lost = onLost
            heartbeat()
        }
        fun heartbeat() {
            check(lost != null)
            lastSync = SystemClock.elapsedRealtime()
        }
        @JvmStatic fun end(c: Context) {
            lost = null
            // If the service has not yet promoted itself, let its pending
            // onStartCommand do so before stopping. Immediate cancellation
            // must not trigger a foreground-service launch timeout.
            if (running==generation && running!=0L) c.stopService(Intent(c, MeetingService::class.java))
        }
    }

    private var owner=0L
    private val handler = Handler(Looper.getMainLooper())
    private var wake: PowerManager.WakeLock? = null
    private val checkCall = object : Runnable {
        override fun run() {
            if (owner!=generation) return
            if (lost == null || SystemClock.elapsedRealtime()-lastSync >= 40000L) {
                stopSelf()
                return
            }
            // Renew a bounded CPU lock only for a live signaling session.
            runCatching { wake?.acquire(60000L) }
            handler.postDelayed(this, 15000L)
        }
    }

    @Suppress("DEPRECATION")
    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val requested=intent?.getLongExtra("owner",0L) ?: 0L
        if (requested!=generation) return START_NOT_STICKY
        owner=requested
        running=requested
        try {
            val nm = getSystemService(NotificationManager::class.java)!!
            val builder = if (Build.VERSION.SDK_INT >= 26) {
                nm.createNotificationChannel(NotificationChannel(channel,"مكالمة جارية",NotificationManager.IMPORTANCE_LOW).apply {
                    setSound(null, null)
                    setShowBadge(false)
                })
                Notification.Builder(this,channel)
            } else Notification.Builder(this).setPriority(Notification.PRIORITY_LOW)
            packageManager.getLaunchIntentForPackage(packageName)?.let { open ->
                open.addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP)
                builder.setContentIntent(PendingIntent.getActivity(this,id,open,
                    PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE))
            }
            if (Build.VERSION.SDK_INT >= 31) builder.setForegroundServiceBehavior(Notification.FOREGROUND_SERVICE_IMMEDIATE)
            val notification = builder.setSmallIcon(SijilRuntime.statusIcon(this))
                .setCategory(Notification.CATEGORY_CALL).setOngoing(true).setOnlyAlertOnce(true)
                .setVisibility(Notification.VISIBILITY_PRIVATE)
                .setContentTitle("مكالمة سِجلّ جارية").setContentText("اضغط للعودة إلى التطبيق")
                .setUsesChronometer(true).build()
            if (Build.VERSION.SDK_INT >= 30)
                startForeground(id,notification,ServiceInfo.FOREGROUND_SERVICE_TYPE_MICROPHONE)
            else startForeground(id,notification)
            if (lost == null) stopSelf() else {
                if (wake == null) wake = getSystemService(PowerManager::class.java)!!
                    .newWakeLock(PowerManager.PARTIAL_WAKE_LOCK,"sijil:voice").apply { setReferenceCounted(false) }
                handler.removeCallbacks(checkCall)
                checkCall.run()
            }
        } catch (_: Exception) {
            stopSelf()
        }
        return START_NOT_STICKY
    }

    override fun onDestroy() {
        handler.removeCallbacks(checkCall)
        runCatching { wake?.let { if (it.isHeld) it.release() } }
        if (owner==running) running=0L
        if (owner==generation) {
            val close = lost
            lost = null
            close?.run()
        }
        stopForeground(STOP_FOREGROUND_REMOVE)
        super.onDestroy()
    }
    override fun onBind(intent: Intent?) = null
}
