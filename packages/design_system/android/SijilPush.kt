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
    // Accessed only on SijilRuntime.io, in order with inbox refreshes.
    private var resuming = true
    fun onResume(c: Context) {
        resuming = true
        schedule(c)
    }
    private fun prefs(c: Context) = c.getSharedPreferences("sijil_private", Context.MODE_PRIVATE)
    private fun allowed(c: Context) =
        (Build.VERSION.SDK_INT < 33 || c.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) == PackageManager.PERMISSION_GRANTED)
            && c.getSystemService(NotificationManager::class.java)?.areNotificationsEnabled() == true

    fun enabled(c: Context) = prefs(c).getBoolean("push_enabled", prefs(c).getBoolean("live_enabled", true)) && allowed(c)

    fun setEnabled(c: Context, active: Boolean) {
        if (active) check(allowed(c))
        synchronized(SijilRuntime) {
            val change = prefs(c).edit().putBoolean("push_enabled", active).remove("registered_v9")
            if (!active) {
                change.remove("binding")
                c.getSystemService(NotificationManager::class.java)?.cancelAll()
            }
            check(change.commit())
        }
        schedule(c, true)
    }

    private val registering = java.util.concurrent.atomic.AtomicBoolean()
    private val registrationLock = Any()
    private fun fresh(c:Context):Boolean {
        val p=prefs(c)
        val age=System.currentTimeMillis()-p.getLong("registered_v9",0L)
        return p.contains("binding") && age in 0L..(12L*3600000L)
    }

    // Register promptly on login and upgrade; the persisted one-off job
    // covers offline launches and process death. Do not wait on Flutter I/O.

    fun schedule(c: Context, force: Boolean = false) {
        val scheduler = c.getSystemService(JobScheduler::class.java) ?: return
        if (scheduler.getPendingJob(8001) != null) scheduler.cancel(8001)
        val p = prefs(c)
        if (!p.contains("session")) return
        if (force) p.edit().remove("registered_v9").apply()
        val active = enabled(c)
        if (!force && !active && !p.contains("binding")) return
        if (active && fresh(c)) return
        if (active && SijilRuntime.visible && registering.compareAndSet(false,true)) {
            val app=c.applicationContext
            Thread {
                try { runCatching { register(app) } }
                finally { registering.set(false) }
            }.start()
        }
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
        if (action == "renew") query.put("refreshToken", session.getString("refreshToken"))
        return post(session, query, short)
    }

    // One in-flight refresh across background notifications and queued work.
    private val renewal = Any()
    private fun renewSnapshot(c: Context, saved: String): String? = synchronized(renewal) {
        val session = JSONObject(saved)
        if (SijilRuntime.visible || session.isNull("refreshToken") || SijilRuntime.load(c) != saved) return null
        val response = call(saved, "renew", JSONObject(), true)
        val auth = session.getJSONObject("auth")
        if (response.optString("username") != auth.getString("username")) return null
        auth.put("token", response.getString("token"))
        session.put("refreshToken", response.getString("refreshToken"))
        session.toString()
    }

    fun renewWork(c: Context, saved: String): String? = synchronized(renewal) {
        val next = renewSnapshot(c, saved) ?: return null
        synchronized(SijilRuntime) {
            if (SijilRuntime.load(c) != saved) return null
            SijilRuntime.save(c, next)
        }
        next
    }

    fun submitWork(saved: String, query: JSONObject): JSONObject {
        val session = JSONObject(saved)
        val auth = session.getJSONObject("auth")
        query.put("username",auth.getString("username")).put("token",auth.getString("token"))
        return post(session, query, false)
    }

    private fun post(session: JSONObject, query: JSONObject, short: Boolean): JSONObject {
        val base = session.getString("url")
        require(base.startsWith("https://"))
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

    fun register(c: Context): Boolean = synchronized(registrationLock) {
        var saved = SijilRuntime.load(c) ?: return true
        val active = enabled(c)
        if (active && fresh(c)) return true
        val sdk = FirebaseMessaging.getInstance()
        sdk.isAutoInitEnabled = active
        val args = JSONObject()
        if (active) args.put("token",Tasks.await(sdk.token,15,TimeUnit.SECONDS))
        if (SijilRuntime.load(c) != saved || active != enabled(c)) return false
        val action=if (active) "pushRegister" else "pushDisable"
        var response=call(saved,action,args)
        if (response.optString("error").startsWith("انتهت الجلسة")) {
            // A visible UI owns renewal. Retry under its next snapshot.
            saved=renewWork(c,saved) ?: return false
            response=call(saved,action,args)
        }
        if (response.has("error")) return false
        synchronized(SijilRuntime) {
            if (SijilRuntime.load(c) != saved || active != enabled(c)) return false
            val change = prefs(c).edit()
            if (active) {
                change.putString("binding", response.getString("binding"))
                    .putLong("registered_v9", System.currentTimeMillis())
            } else change.remove("binding").remove("registered_v9")
            return change.commit()
        }
    }

    // Authenticated Realtime/poll refreshes can beat (or replace) a delayed push.
    // Serialize both routes with logout and share the same delivery history.
    fun observeInbox(c: Context, data: Map<*, *>) {
        val project = data["project"] as? String ?: return
        val username = data["username"] as? String ?: return
        val rows = data["notices"] as? List<*> ?: return
        val items = rows.mapNotNull { raw ->
            val row = raw as? Map<*, *> ?: return@mapNotNull null
            if(row["kind"]=="call"||row["kind"]=="callEnd")return@mapNotNull null
            val seq = (row["seq"] as? Number)?.toLong()?.takeIf { it > 0 } ?: return@mapNotNull null
            val title = row["title"] as? String ?: return@mapNotNull null
            val body = row["body"] as? String ?: return@mapNotNull null
            InboxNotice(seq, row["read"] != false, Details(title, body, if(row["kind"]=="chat")"$project:${row["staff"]==true}" else "",(row["chatSeq"] as? Number)?.toLong()?:0L))
        }
        synchronized(SijilRuntime) {
            val p = prefs(c)
            val key = "inbox_seen_v8_$project"
            val previous = p.getLong(key, -1L).takeIf { it >= 0 }

            val session = JSONObject(SijilRuntime.load(c) ?: return)
            if (session.getJSONObject("auth").optString("username") != username ||
                session.optString("project") != project) return
            val allowed = enabled(c)
            p.edit().putLong("last_room_sync",System.currentTimeMillis()).apply()
            if(allowed&&data["rings"] is List<*>){
                val rings=(data["rings"] as List<*>).filterIsInstance<Map<*,*>>()
                val old=p.getString("ring_meeting",null)
                if(old!=null&&p.getString("ring_project",null)==project&&(data["endedCalls"] as? List<*>)?.contains(old)==true)
                    CallAlerts.dismiss(c,old)
                for(row in rings)if(row["project"]==project && row["kind"]=="call" && row["meeting"] is String){
                    CallAlerts.show(c,JSONObject(row))
                    break
                }
            }
            if (!resuming && previous != null && items.none { it.seq > previous }) return
            val tags = c.getSystemService(NotificationManager::class.java)
                ?.activeNotifications?.mapNotNull { it.tag }?.toSet().orEmpty()
            val state = observeNotices(
                previous, items, p.getString("delivered", "").orEmpty(), resuming, tags
            ) { id, details ->
                allowed && (if(details.room.isNotEmpty())RoomSound.chat(c,id,details) else SijilRuntime.notify(c, details.title, details.body, id))
            }
            resuming = false
            p.edit().putLong(key, state.through).putString("delivered", state.recent).apply()
        }
    }

    // Recheck just this invitation. Ignore transport errors, honour the local expiry.
    fun validateRing(c:Context,id:String) {
        val p=prefs(c)
        val saved=SijilRuntime.load(c)?:return
        val binding=p.getString("binding",null)?:return
        val seq=p.getLong("ring_seq",0)
        if(seq<=0||!CallAlerts.current(c,id))return
        val res=call(saved,"pushNotice",JSONObject().put("privateCapable",true).put("seq",seq).put("binding",binding),true)
        synchronized(SijilRuntime){
            if(res.has("notice") && res.isNull("notice") && SijilRuntime.load(c)==saved &&
                p.getString("binding",null)==binding && CallAlerts.current(c,id)) CallAlerts.dismiss(c,id)
        }
    }

    fun receive(c: Context, data: Map<String, String>, previewFirst: Boolean):Boolean {
        var retry=false
        val p = prefs(c)
        val manager = c.getSystemService(NotificationManager::class.java) ?: return false
        object : NoticeDelivery(SijilRuntime) {
            override fun transientFailure() { retry=true }
            override fun sessionFor(binding: String): String? {
                if (!enabled(c) || binding != p.getString("binding", null)) return null
                return SijilRuntime.load(c)
            }
            override fun delivered() = p.getString("delivered", "").orEmpty()
            override fun remember(keys: String) {
                p.edit().putString("delivered", keys).apply()
            }
            private var incoming:JSONObject?=null
            override fun show(id: Int, details: Details?): Boolean {
                if (previewFirst && details==null) return false
                incoming?.let {
                    val posted=CallAlerts.show(c,it)
                    if(!posted) retry=true
                    return posted
                }
                if(details!=null && details.room.isNotEmpty())return RoomSound.chat(c,id,details)
                return SijilRuntime.notify(
                c, details?.title ?: "إشعار جديد من سِجلّ",
                details?.body ?: "افتح التطبيق للاطلاع على التفاصيل", id
                )
            }
            override fun renew(saved: String) = renewSnapshot(c, saved)
            override fun saveSession(value: String) = SijilRuntime.save(c, value)
            override fun fetch(saved: String, binding: String, seq: Long): Details? {
                val args = JSONObject().put("binding", binding).put("seq", seq).put("roomContext",true).put("privateCapable",true)
                val response = call(saved, "pushNotice", args, true)
                if (response.optString("error").startsWith("انتهت الجلسة")) throw Expired()
                check(!response.has("error") && response.has("notice"))
                if (response.isNull("notice")) return null
                val notice = response.getJSONObject("notice")
                if(!notice.isNull("meeting") && notice.optString("kind") in setOf("call","callEnd"))incoming=notice.put("seq",seq)
                return Details(notice.getString("title"), notice.getString("body"),if(notice.optString("kind")=="chat")notice.optString("project")+":"+(if(!notice.isNull("direct"))"dm-"+notice.getString("direct") else notice.optBoolean("staff").toString()) else "",notice.optLong("chatSeq"))
            }
            override fun isActive(id: Int) = manager.activeNotifications.any { it.id == id && it.tag == null }
            override fun replace(id: Int, details: Details) {
                SijilRuntime.notify(c, details.title, details.body, id, update = true)
            }
            override fun cancel(id: Int) = manager.cancel(id)
        }.receive(data, previewFirst)
        return retry
    }
}

class SijilMessaging : FirebaseMessagingService() {
    override fun onNewToken(token: String) {
        runCatching { SijilPush.schedule(applicationContext, true) }
    }
    override fun onMessageReceived(message: RemoteMessage) {
        val c=applicationContext
        val data=message.data
        val binding=data["binding"] ?: return
        val seq=data["seq"]?.toLongOrNull()?.takeIf { it>0 } ?: return
        val p=RoomSound.prefs(c)
        if(binding!=p.getString("binding",null) || !SijilPush.enabled(c))return
        p.edit().putLong("last_data_push",System.currentTimeMillis()).apply()
        if (message.notification != null) {
            runCatching { SijilPush.receive(c,data,false) }
            return
        }
        // Android 12+ can protect the network lookup using the high-priority
        // FCM expedited-job exemption. Older versions try in the service first.
        if (Build.VERSION.SDK_INT < 31 && !runCatching { SijilPush.receive(c,data,true) }.getOrDefault(true)) return
        runCatching { NoticeWorker.enqueue(c,binding,seq) }
            .onFailure { runCatching { SijilPush.receive(c,data,true) } }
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
