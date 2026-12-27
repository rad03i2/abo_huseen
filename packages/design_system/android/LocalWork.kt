package iq.sijil.common

import android.app.job.*
import android.content.ComponentName
import android.content.Context
import android.os.PersistableBundle
import android.util.AtomicFile
import android.util.Base64
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.security.MessageDigest
import java.security.SecureRandom
import javax.crypto.spec.SecretKeySpec
import java.util.concurrent.atomic.AtomicBoolean
import javax.crypto.Cipher
import javax.crypto.spec.GCMParameterSpec

// Separate from the push credential so a refresh cannot replace unsent work.
internal object LocalWork {
    private const val jobId = 8016
    private fun address(owner: String) = MessageDigest.getInstance("SHA-256")
        .digest(owner.toByteArray()).joinToString("") { "%02x".format(it) }
    private fun file(c: Context, name: String): AtomicFile {
        require(name.matches(Regex("[0-9a-f]{64}")))
        return AtomicFile(File(c.noBackupFilesDir, "work-$name.bin"))
    }

    @Synchronized fun load(c: Context, owner: String): String? = read(c, address(owner))
    @Synchronized fun read(c: Context, name: String): String? {
        val src = file(c, name)
        if (!src.baseFile.exists() && !File(src.baseFile.path + ".bak").exists()) return null
        val bytes = src.readFully()
        // Only the small, one-use file key passes through Android Keystore.
        // The API 28 emulator failed a large direct Keystore round trip.
        // Layout: wrap IV (12), wrapped AES-256 key (32+16), data IV (12), data+tag.
        require(bytes.size >= 88)
        val wrap = Cipher.getInstance("AES/GCM/NoPadding")
        wrap.init(Cipher.DECRYPT_MODE, SijilRuntime.workKey(),
            GCMParameterSpec(128, bytes.copyOfRange(0, 12)))
        val raw = wrap.doFinal(bytes.copyOfRange(12, 60))
        try {
            require(raw.size == 32)
            val cipher = Cipher.getInstance("AES/GCM/NoPadding")
            cipher.init(Cipher.DECRYPT_MODE, SecretKeySpec(raw, "AES"),
                GCMParameterSpec(128, bytes.copyOfRange(60, 72)))
            cipher.updateAAD(name.toByteArray(Charsets.UTF_8))
            return String(cipher.doFinal(bytes.copyOfRange(72, bytes.size)), Charsets.UTF_8)
        } finally { raw.fill(0) }
    }
    @Synchronized fun clear(c: Context, owner: String) {
        file(c, address(owner)).delete()
        cancel(c)
    }
    fun cancel(c: Context) { c.getSystemService(JobScheduler::class.java)?.cancel(jobId) }
    @Synchronized fun save(c: Context, owner: String, text: String, pending: Boolean) {
        val name = address(owner)
        val dst = file(c, name)
        val raw = ByteArray(32).also { SecureRandom().nextBytes(it) }
        try {
            val wrap = Cipher.getInstance("AES/GCM/NoPadding")
            wrap.init(Cipher.ENCRYPT_MODE, SijilRuntime.workKey())
            val sealed = wrap.doFinal(raw)
            check(wrap.iv.size == 12 && sealed.size == 48)
            val cipher = Cipher.getInstance("AES/GCM/NoPadding")
            val iv = ByteArray(12).also { SecureRandom().nextBytes(it) }
            cipher.init(Cipher.ENCRYPT_MODE, SecretKeySpec(raw, "AES"), GCMParameterSpec(128, iv))
            cipher.updateAAD(name.toByteArray(Charsets.UTF_8))
            val encrypted = cipher.doFinal(text.toByteArray(Charsets.UTF_8))
            val out = dst.startWrite()
            try {
                out.write(wrap.iv)
                out.write(sealed)
                out.write(iv)
                out.write(encrypted)
                dst.finishWrite(out)
            } catch (e: Exception) {
                dst.failWrite(out)
                throw e
            }
        } finally { raw.fill(0) }
        // Keep the foreground journal authoritative even if the OS defers a job.
        runCatching {
            val scheduler = checkNotNull(c.getSystemService(JobScheduler::class.java))
            if (!pending) scheduler.cancel(jobId)
            else if (scheduler.getPendingJob(jobId)?.extras?.getString("file") != name) {
                val extras = PersistableBundle().apply { putString("file", name) }
                scheduler.schedule(JobInfo.Builder(jobId, ComponentName(c, WorkSync::class.java))
                    .setRequiredNetworkType(JobInfo.NETWORK_TYPE_ANY).setPersisted(true)
                    .setExtras(extras).setMinimumLatency(8000L)
                    .setBackoffCriteria(30000, JobInfo.BACKOFF_POLICY_EXPONENTIAL).build())
            }
        }
    }
}

// The background job only submits. It never rewrites a foreground snapshot.
// The app reconciles by replaying the same idempotency keys on the next resume.
class WorkSync : JobService() {
    private var cancelled = AtomicBoolean()
    override fun onStartJob(params: JobParameters): Boolean {
        val stop = AtomicBoolean()
        cancelled = stop
        Thread {
            val retry = runCatching { replay(params.extras.getString("file")!!, stop) }.getOrDefault(true)
            if (!stop.get()) jobFinished(params, retry)
        }.start()
        return true
    }
    override fun onStopJob(params: JobParameters): Boolean {
        cancelled.set(true)
        return true
    }
    private fun replay(name: String, stop: AtomicBoolean): Boolean {
        if (SijilRuntime.visible) return true
        val raw = LocalWork.read(this, name) ?: return false
        val work = JSONObject(raw)
        val owner = JSONArray(work.getString("owner"))
        var source = SijilRuntime.load(this) ?: return false
        val session = JSONObject(source)
        val auth = session.getJSONObject("auth")
        val payload = Base64.decode(auth.getString("token").split('.')[1], Base64.URL_SAFE or Base64.NO_WRAP)
        val subject = JSONObject(String(payload, Charsets.UTF_8)).getString("sub")
        if (owner.getString(0) != session.getString("url") ||
            owner.getBoolean(1) != session.getBoolean("manager") ||
            owner.getString(2) != auth.getString("username") || owner.getString(3) != subject ||
            work.optString("issue").isNotEmpty()) return false
        val queue = work.getJSONArray("queue")
        for (index in 0 until queue.length()) {
            if (stop.get() || SijilRuntime.visible || SijilRuntime.load(this) != source) return true
            val q = queue.getJSONObject(index)
            q.remove("_sent")
            var result = SijilPush.submitWork(source, q)
            if (result.optString("error").startsWith("انتهت الجلسة")) {
                source = SijilPush.renewWork(this, source) ?: return true
                if (stop.get() || SijilRuntime.visible || SijilRuntime.load(this) != source) return true
                result = SijilPush.submitWork(source, q)
            }
            if (result.has("error")) return false
            if (!result.has("version") || !q.has("version")) continue
            for (i in (index+1) until queue.length()) {
                val next = queue.getJSONObject(i)
                if (!next.optBoolean("_sent") && next.optLong("version",-1)==q.getLong("version"))
                    next.put("version", result.getLong("version"))
            }
        }
        return false
    }
}
