package iq.sijil.common

import java.io.File
import java.io.FileOutputStream
import java.io.IOException
import java.net.HttpURLConnection
import java.net.URL
import java.security.MessageDigest
import java.util.Locale

private const val repo = "rad03i2/abo_huseen"
private const val root = "https://github.com/$repo/releases"
internal const val maxApk = 200L * 1024 * 1024
internal class UpdateError(val reason: String) : Exception(reason)

internal fun updateName(pkg: String): String = when (pkg) {
    "iq.sijil.manager" -> "sijil-manager.apk"
    "iq.sijil.worker" -> "sijil-worker.apk"
    else -> throw UpdateError("package")
}

internal fun browserUpdate(pkg: String) = "$root/latest/download/${updateName(pkg)}"

internal fun updateSources(pkg: String, link: String, target: Long, asset: Long): List<String> {
    val tag = Regex("""v[0-9]+\.[0-9]+\.[0-9]+-build$target""")
    val version = link.substringBeforeLast('/').substringAfterLast('/')
    if (target <= 0 || !tag.matches(version) ||
        link != "$root/download/$version/${updateName(pkg)}") throw UpdateError("source")
    return listOfNotNull(link, if (asset > 0) "https://api.github.com/repos/$repo/releases/assets/$asset" else null)
}

internal fun File.matchesApk(bytes: Long, sha: String): Boolean {
    if (!isFile || length() != bytes) return false
    val hash = MessageDigest.getInstance("SHA-256")
    inputStream().use { input ->
        val buffer = ByteArray(65536)
        while (true) {
            val n = input.read(buffer)
            if (n < 0) break
            hash.update(buffer, 0, n)
        }
    }
    return hash.digest().joinToString("") { "%02x".format(Locale.ROOT, it) }.equals(sha, true)
}

// Android and the JVM tests use the same HTTP handling and on-disk checks.
internal class UpdateTransfer(
    private val open: (URL) -> HttpURLConnection = { it.openConnection() as HttpURLConnection }
) {
    private fun connect(source: String, start: Long): HttpURLConnection {
        var url = URL(source)
        repeat(6) {
            if (url.protocol != "https" || url.userInfo != null || url.port !in listOf(-1,443) ||
                url.host !in setOf("github.com", "api.github.com", "release-assets.githubusercontent.com",
                    "objects.githubusercontent.com", "github-releases.githubusercontent.com"))
                throw UpdateError("source")
            val c = open(url)
            try {
                c.instanceFollowRedirects = false
                c.useCaches = false
                c.connectTimeout = 12000
                c.readTimeout = 25000
                c.setRequestProperty("User-Agent", "Sijil-Android")
                c.setRequestProperty("Accept", "application/octet-stream")
                c.setRequestProperty("Accept-Encoding", "identity")
                if (start > 0) c.setRequestProperty("Range", "bytes=$start-")
                when (c.responseCode) {
                    200, 206 -> return c
                    301, 302, 303, 307, 308 -> url = URL(url, c.getHeaderField("Location") ?: throw IOException())
                    416 -> throw UpdateError("range")
                    else -> throw IOException("HTTP ${c.responseCode}")
                }
            } catch (e: Exception) {
                c.disconnect()
                throw e
            }
            c.disconnect()
        }
        throw UpdateError("source")
    }

    private fun copy(source: String, part: File, size: Long, progress: (Long,Long) -> Unit) {
        var offset = part.length()
        val conn = connect(source, offset)
        try {
            if (conn.responseCode == 206) {
                if (conn.getHeaderField("Content-Range") != "bytes $offset-${size-1}/$size")
                    throw UpdateError("range")
            } else offset = 0L // A full response replaces, never appends to, the prefix.
            if (part.parentFile!!.usableSpace < size - part.length() + 2L*1024*1024)
                throw UpdateError("space")
            conn.inputStream.use { input ->
                FileOutputStream(part, offset > 0).use { out ->
                    val buffer = ByteArray(65536)
                    progress(offset, size)
                    var last = System.nanoTime()
                    while (true) {
                        val n = input.read(buffer)
                        if (n == -1) break
                        offset += n
                        if (offset > size) throw UpdateError("integrity")
                        out.write(buffer, 0, n)
                        val now = System.nanoTime()
                        if (now - last > 150000000 || offset == size) {
                            progress(offset, size)
                            last = now
                        }
                    }
                    if (offset != size) throw IOException("Short response")
                }
            }
        } finally { conn.disconnect() }
    }

    fun download(sources: List<String>, part: File, size: Long, sha: String,
                 progress: (Long,Long) -> Unit) {
        if (size !in 1..maxApk || !sha.matches(Regex("[0-9a-fA-F]{64}"))) throw UpdateError("metadata")
        if (part.matchesApk(size, sha)) return
        if (part.length() >= size) part.delete()
        var failure = "network"
        repeat(3) { attempt ->
            try {
                copy(sources[attempt % sources.size], part, size, progress)
                if (!part.matchesApk(size, sha)) throw UpdateError("integrity")
                return
            } catch (e: UpdateError) {
                if (e.reason != "integrity" && e.reason != "range") throw e
                part.delete()
                failure = "integrity"
            } catch (_: IOException) {
                if (part.parentFile!!.usableSpace < size - part.length()) throw UpdateError("space")
                // Preserve the prefix, but obtain a fresh redirect URL on every attempt.
                if (part.length() >= size) {
                    if (part.matchesApk(size, sha)) return
                    part.delete()
                }
            }
            if (attempt < 2) Thread.sleep(300L * (attempt + 1))
        }
        throw UpdateError(failure)
    }
}
