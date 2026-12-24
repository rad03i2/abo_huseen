package iq.sijil.common

import android.content.Context
import android.content.pm.PackageInfo
import android.content.pm.PackageManager
import android.os.Build
import java.io.File

internal object SijilUpdater {
    @Suppress("DEPRECATION")
    private fun code(info: PackageInfo) =
        if (Build.VERSION.SDK_INT >= 28) info.longVersionCode else info.versionCode.toLong()

    @Suppress("DEPRECATION")
    private fun signers(info: PackageInfo) =
        if (Build.VERSION.SDK_INT >= 28) info.signingInfo?.apkContentsSigners?.toSet()
        else info.signatures?.toSet()

    @Suppress("DEPRECATION")
    fun verify(c: Context, file: File, target: Long) {
        val flags = if (Build.VERSION.SDK_INT >= 28) PackageManager.GET_SIGNING_CERTIFICATES
                    else PackageManager.GET_SIGNATURES
        val pm = c.packageManager
        val apk = pm.getPackageArchiveInfo(file.path, flags) ?: throw UpdateError("archive")
        val current = pm.getPackageInfo(c.packageName, flags)
        if (apk.packageName != current.packageName) throw UpdateError("package")
        if (code(apk) != target || target <= code(current)) throw UpdateError("version")
        val next = signers(apk)
        if (next.isNullOrEmpty() || next != signers(current)) throw UpdateError("signature")
    }

    @Synchronized
    fun download(c: Context, link: String, expected: String, target: Long, bytes: Long,
                 asset: Long, progress: (String,Long,Long) -> Unit) {
        val sources = updateSources(c.packageName, link, target, asset)
        if (!expected.matches(Regex("sha256:[a-fA-F0-9]{64}")) || bytes !in 1..maxApk)
            throw UpdateError("metadata")
        val sha = expected.substringAfter(':')
        val file = File(c.cacheDir, "sijil-update.apk")
        // Never resume a partial APK for a different release, even at the same size.
        val part = File(c.cacheDir, "sijil-$sha.partial.apk")
        c.cacheDir.listFiles()?.filter {
            it.name.startsWith("sijil-") && it.name.endsWith(".partial.apk") && it != part
        }?.forEach { it.delete() }
        val candidate = if (file.matchesApk(bytes, sha)) file else {
            if (file.exists() && !file.delete()) throw UpdateError("storage")
            UpdateTransfer().download(sources, part, bytes, sha) { done, total ->
                progress("download", done, total)
            }
            part
        }
        progress("verify", bytes, bytes)
        try {
            verify(c, candidate, target)
        } catch (e: Exception) {
            candidate.delete()
            throw e
        }
        if (candidate != file && !candidate.renameTo(file)) throw UpdateError("storage")
    }
}
