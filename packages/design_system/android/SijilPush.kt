package iq.sijil.common

import android.Manifest
import android.app.NotificationManager
import android.app.job.JobInfo
import android.app.job.JobParameters
import android.app.job.JobScheduler
import android.app.job.JobService
import android.content.ComponentName
import android.content.Context
import android.content.pm.PackageManager
import android.os.Build
import com.google.android.gms.tasks.Tasks
import com.google.firebase.messaging.FirebaseMessaging
import com.google.firebase.messaging.FirebaseMessagingService
import com.google.firebase.messaging.RemoteMessage
import java.net.HttpURLConnection
import java.net.URL
import java.util.concurrent.TimeUnit
import org.json.JSONObject

internal object SijilPush {
    const val job = 8003
    private fun prefs(c: Context) = c.getSharedPreferences("sijil_private", Context.MODE_PRIVATE)
    private fun allowed(c: Context) =
        (Build.VERSION.SDK_INT < 33 || c.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) == PackageManager.PERMISSION_GRANTED)
            && c.getSystemService(NotificationManager::class.java)?.areNotificationsEnabled() == true

    fun enabled(c: Context) = prefs(c).getBoolean("push_enabled", prefs(c).getBoolean("live_enabled", true)) && allowed(c)

    fun setEnabled(c: Context, active: Boolean) {
        if (active) check(allowed(c))
        synchronized(SijilRuntime) {
            val change = prefs(c).edit().putBoolean("push_enabled", active).remove("registered")
            if (!active) {
                change.remove("binding")
                c.getSystemService(NotificationManager::class.java)?.cancelAll()
            }
            check(change.commit())
        }
        schedule(c, true)
    }

    // Only a one-off registration job, never an ongoing notification listener.
    fun schedule(c: Context, force: Boolean = false) {
        val scheduler = c.getSystemService(JobScheduler::class.java) ?: return
        if (scheduler.getPendingJob(8001) != null) scheduler.cancel(8001)
        val p = prefs(c)
        if (!p.contains("session")) return
        if (force) p.edit().remove("registered").apply()
        val active = enabled(c)
        if (!force && !active && !p.contains("binding")) return
        val age = System.currentTimeMillis() - p.getLong("registered", 0L)
        if (!force && active && p.contains("binding") && age in 0L..(24L*3600000L)) return
        if (!force && scheduler.getPendingJob(job) != null) return
        scheduler.schedule(JobInfo.Builder(job, ComponentName(c, PushRegistration::class.java))
            .setRequiredNetworkType(JobInfo.NETWORK_TYPE_ANY)
            .setPersisted(true)
            .setBackoffCriteria(30000L, JobInfo.BACKOFF_POLICY_EXPONENTIAL)
            .build())
    }

    private fun call(saved: String, action: String, args: JSONObject, short: Boolean = false): JSONObject {
        val session = JSONObject(saved)
        val base = session.getString("url")
        require(base.startsWith("https://"))
        val query = session.getJSONObject("auth").put("action", action).put("args", args)
        val connection = URL("$base/functions/v1/sijil").openConnection() as HttpURLConnection
        try {
            connection.requestMethod = "POST"
            connection.instanceFollowRedirects = false
            connection.connectTimeout = if (short) 2000 else 7000
            connection.readTimeout = if (short) 3000 else 9000
            connection.setRequestProperty("Content-Type", "application/json")
            connection.setRequestProperty("apikey", session.getString("key"))
            connection.doOutput = true
            connection.outputStream.use { it.write(query.toString().toByteArray(Charsets.UTF_8)) }
            check(connection.responseCode == 200)
            return JSONObject(connection.inputStream.bufferedReader().use { it.readText() })
        } finally { connection.disconnect() }
    }

    fun register(c: Context): Boolean {
        val saved = SijilRuntime.load(c) ?: return true
        val active = enabled(c)
        val sdk = FirebaseMessaging.getInstance()
        sdk.isAutoInitEnabled = active
        val response = if (active) {
            val token = Tasks.await(sdk.token, 15, TimeUnit.SECONDS)
            if (SijilRuntime.load(c) != saved || !enabled(c)) return false
            call(saved, "pushRegister", JSONObject().put("token", token))
        } else call(saved, "pushDisable", JSONObject())
        // The app owns session renewal. A new save will schedule registration.
        if (response.has("error")) return response.optString("error").startsWith("انتهت الجلسة")
        synchronized(SijilRuntime) {
            if (SijilRuntime.load(c) != saved || active != enabled(c)) return false
            val change = prefs(c).edit()
            if (active) {
                change.putString("binding", response.getString("binding"))
                    .putLong("registered", System.currentTimeMillis())
            } else change.remove("binding").remove("registered")
            return change.commit()
        }
    }

    // The server sends only a binding and sequence. Never trust remote text
    // or a remote URL. Re-check the local account after the bounded fetch.
    fun receive(c: Context, data: Map<String, String>) {
        val binding = data["binding"] ?: return
        val seq = data["seq"]?.toLongOrNull()?.takeIf { it > 0 } ?: return
        val key = "$binding/$seq"
        val p = prefs(c)
        fun valid() = enabled(c) && binding == p.getString("binding", null)
            && p.getString("delivered", "").orEmpty().split(',').none { it == key }
        if (!valid()) return
        val saved = SijilRuntime.load(c) ?: return
        val response = runCatching {
            call(saved, "pushNotice", JSONObject().put("binding", binding).put("seq", seq), true)
        }.getOrNull()
        if (response?.has("notice") == true && response.isNull("notice")) return
        val notice = response?.optJSONObject("notice")
        synchronized(SijilRuntime) {
            if (!valid() || SijilRuntime.load(c) == null) return
            val title = notice?.optString("title") ?: "إشعار جديد من سِجلّ"
            val body = notice?.optString("body") ?: "افتح التطبيق للاطلاع على التفاصيل"
            SijilRuntime.notify(c, title, body, (seq % 1000000000L).toInt() + 10000)
            val recent = p.getString("delivered", "").orEmpty().split(',').takeLast(127)
            p.edit().putString("delivered", (recent + key).joinToString(",")).commit()
        }
    }
}

class SijilMessaging : FirebaseMessagingService() {
    override fun onNewToken(token: String) {
        runCatching { SijilPush.schedule(applicationContext, true) }
    }
    override fun onMessageReceived(message: RemoteMessage) {
        runCatching { SijilPush.receive(applicationContext, message.data) }
    }
}

class PushRegistration : JobService() {
    @Volatile private var running: Thread? = null
    override fun onStartJob(params: JobParameters): Boolean {
        val task = Thread {
            val finished = runCatching { SijilPush.register(applicationContext) }.getOrDefault(false)
            if (running === Thread.currentThread()) jobFinished(params, !finished)
        }
        running = task
        task.start()
        return true
    }
    override fun onStopJob(params: JobParameters): Boolean {
        running?.interrupt()
        running = null
        return true
    }
}
