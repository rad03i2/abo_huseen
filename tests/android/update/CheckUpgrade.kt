package iq.sijil.common

import android.app.Instrumentation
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
