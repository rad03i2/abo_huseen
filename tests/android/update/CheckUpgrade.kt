package iq.sijil.common

import android.app.Instrumentation
import android.content.Intent
import android.net.Uri
import android.os.Parcel
import android.content.ContextWrapper
import android.content.pm.PackageInfo
import android.content.pm.PackageManager
import android.os.Bundle
import java.io.File

// Test-only APK, isolated from both apps. It has no network, installer or
// account permissions. Run the production verifier against the installed build.
class CheckUpgrade : Instrumentation() {
    private lateinit var args: Bundle
    override fun onCreate(arguments: Bundle) {
        args = arguments
        start()
    }

    @Suppress("DEPRECATION")
    override fun onStart() {
        val result = Bundle()
        try {
            val role = args.getString("role")!!
            val owner = "offline-test-$role"
            val value = "حركة تجريبية".repeat(8192)
            LocalWork.save(targetContext, owner, value, false)
            check(LocalWork.load(targetContext, owner) == value)
            check(LocalWork.load(targetContext, "another-$role") == null)
            val file = targetContext.noBackupFilesDir.listFiles()!!.single {
                it.name.startsWith("work-") && it.name.endsWith(".bin")
            }
            val sealed = file.readBytes()
            check(!String(sealed, Charsets.UTF_8).contains("حركة تجريبية"))
            LocalWork.save(targetContext, owner, value, false)
            check(!sealed.contentEquals(file.readBytes()))
            check(LocalWork.load(targetContext, owner) == value)
            val large = value.repeat(8)
            LocalWork.save(targetContext, owner, large, false)
            check(LocalWork.load(targetContext, owner) == large)
            LocalWork.clear(targetContext, owner)
            check(LocalWork.load(targetContext, owner) == null)
            result.putString("localWork", "encrypted-isolated-roundtrip")
            if (role == "manager") {
                // Exercise Android's IPC serialization without opening any real conversation.
                val uri = Uri.parse("content://iq.sijil.manager.updates/sijil-worker.apk")
                val parcel = Parcel.obtain()
                try {
                    val phone = "9647701234567"
                    val text = "اسم المستخدم test\nكلمة المرور fake!&+#\nhttps://example.invalid/open#test"
                    for (custom in listOf(false, true)) {
                        val chat = loginTextIntent(phone, text, custom)
                        check(chat.action == Intent.ACTION_VIEW)
                        check(chat.data!!.getQueryParameter("text") == text)
                        check(if (custom) chat.data!!.getQueryParameter("phone") == phone else chat.data!!.lastPathSegment == phone)
                        check(!chat.hasExtra(Intent.EXTRA_STREAM))
                    }
                    addressWhatsApp(apkShareIntent(uri), phone, "com.whatsapp").writeToParcel(parcel, 0)
                    parcel.setDataPosition(0)
                    val received = Intent.CREATOR.createFromParcel(parcel)
                    check(received.action == Intent.ACTION_SEND)
                    check(received.`package` == "com.whatsapp")
                    check(received.getStringExtra("jid") == "$phone@s.whatsapp.net")
                    check(received.type == "application/vnd.android.package-archive")
                    check(!received.hasExtra(Intent.EXTRA_TEXT))
                    check(received.getParcelableExtra<Uri>(Intent.EXTRA_STREAM) == uri)
                    val clip = checkNotNull(received.clipData)
                    check(clip.itemCount == 1)
                    check(clip.getItemAt(0).uri == uri)
                    check(clip.getItemAt(0).text == null)
                    check(received.flags and Intent.FLAG_GRANT_READ_URI_PERMISSION != 0)
                    check(received.flags and Intent.FLAG_GRANT_WRITE_URI_PERMISSION == 0)
                    result.putString("workerAttachment", "apk-only")
                } finally {
                    parcel.recycle()
                }
            }
            val pins=PinStore(targetContext)
            val sample=mapOf("user" to "isolated-test", "pin" to "3928")
            check(pins.run("set",sample)==true)
            check(pins.run("status",mapOf("user" to "other"))==false)
            check(pins.run("check",sample+("pin" to "0000"))==false)
            check(PinStore(targetContext).run("check",sample)==true)
            check(pins.run("delay",sample)==30)
            check(pins.run("setDelay",sample+mapOf("seconds" to 60, "pin" to "0000"))==false)
            check(pins.run("delay",sample)==30)
            check(pins.run("setDelay",sample+("seconds" to 60))==true)
            check(PinStore(targetContext).run("delay",sample)==60)
            check(pins.run("delay",mapOf("user" to "other"))==30)
            check(pins.run("disable",sample)==true)
            check(pins.run("delay",sample)==30)
            check(pins.run("status",sample)==false)
            result.putString("pin","verified")
            val version = args.getString("version")!!
            val sha = args.getString("sha")!!
            val bytes = args.getString("bytes")!!.toLong()
            val target = version.substringAfter("-build").toLong()
            val pkg = "iq.sijil.$role"
            val testContext = object : ContextWrapper(targetContext) {
                override fun getPackageName() = pkg
            }
            val name = updateName(pkg)
            val part = File(targetContext.cacheDir, "sijil-$sha.partial.apk")
            targetContext.assets.open(name).use { input ->
                part.outputStream().use { input.copyTo(it) }
            }
            check(part.matchesApk(bytes, sha))
            val pm = targetContext.packageManager
            val flags = PackageManager.GET_SIGNING_CERTIFICATES
            val oldRead = pm.getPackageArchiveInfo(part.path, flags)
            result.putString("modernFlagAlone", if (oldRead?.signingInfo == null) "missing" else "present")
            val installed = pm.getPackageInfo(pkg, flags)
            val other = pm.getPackageInfo(targetContext.packageName, flags)
            check(!other.signingInfo?.apkContentsSigners.isNullOrEmpty())
            for (invalid in listOf(PackageInfo(), other)) {
                check((runCatching { SijilUpdater.requireSameSigners(invalid, installed) }
                    .exceptionOrNull() as? UpdateError)?.reason == "signature")
            }
            result.putString("invalidSigners", "rejected")
            val link = "https://github.com/rad03i2/abo_huseen/releases/download/$version/$name"
            repeat(2) {
                SijilUpdater.download(testContext, link, "sha256:$sha", target, bytes, 0) { _,_,_ -> }
            }
            val candidate = File(testContext.cacheDir, "sijil-update.apk")
            check(candidate.matchesApk(bytes, sha))
            check((runCatching { SijilUpdater.verify(testContext, candidate, target+1) }
                .exceptionOrNull() as? UpdateError)?.reason == "version")
            candidate.delete()
            result.putString("check", "verified-$role")
            finish(-1, result)
        } catch (e: Throwable) {
            result.putString("check", "failed: ${e.javaClass.simpleName} ${e.message}")
            finish(0, result)
        }
    }
}

// The isolated instrumentation APK has no internet permission. Exercise the
// release vaults, never Firebase or a live database.
internal object SijilPush {
    const val job = 8003
    fun enabled(c: android.content.Context) = false
    fun schedule(c: android.content.Context) = Unit
    fun renewWork(c: android.content.Context, saved: String): String? = error("no network")
    fun submitWork(saved: String, query: org.json.JSONObject): org.json.JSONObject = error("no network")
}
