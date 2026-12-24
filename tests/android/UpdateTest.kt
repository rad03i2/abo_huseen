package iq.sijil.common

import java.io.*
import java.net.HttpURLConnection
import java.net.URL
import java.nio.file.Files
import java.security.MessageDigest

private class Reply(url: URL, val code: Int, val bytes: ByteArray,
                    val location: String? = null, val range: String? = null) : HttpURLConnection(url) {
    override fun connect() {}
    override fun disconnect() {}
    override fun usingProxy() = false
    override fun getResponseCode() = code
    override fun getHeaderField(name: String) = when (name) {
        "Location" -> location
        "Content-Range" -> range
        else -> null
    }
    override fun getInputStream() = bytes.inputStream()
}

fun main() {
    val folder = Files.createTempDirectory("sijil-transfer").toFile()
    val file = File(folder, "test.apk")
    val bytes = "synthetic update".toByteArray()
    val size = bytes.size.toLong()
    val hash = MessageDigest.getInstance("SHA-256").digest(bytes).joinToString("") { "%02x".format(it) }
    val base = "https://github.com/rad03i2/abo_huseen/releases/download/v1.4.4-build11/"
    val url = base + "sijil-worker.apk"
    val cdn = "https://release-assets.githubusercontent.com/example"
    val paths = updateSources("iq.sijil.worker", url, 11, 42)
    check(paths.size == 2 && paths.first() == url)
    check(runCatching { updateSources("iq.sijil.manager", url, 11, 42) }.isFailure)
    check(runCatching { updateSources("iq.sijil.worker", url, 12, 42) }.isFailure)
    val calls = mutableListOf<Reply>()
    fun transfer(next: (URL) -> Reply) = UpdateTransfer { u -> next(u).also { calls.add(it) } }
        .download(paths, file, size, hash) { _, _ -> }
    try {
        // The old updater deleted the first 5 bytes on interruption.
        transfer { u -> when(calls.size) {
            0 -> Reply(u,302,byteArrayOf(),cdn)
            1 -> Reply(u,200,bytes.take(5).toByteArray())
            else -> Reply(u,206,bytes.drop(5).toByteArray(),range="bytes 5-${size-1}/$size")
        } }
        check(calls[2].getRequestProperty("Range") == "bytes=5-")
        check(calls[2].url.host == "api.github.com")
        check(file.readBytes().contentEquals(bytes))
        transfer { error("verified cache should be reused") }
        file.writeBytes(byteArrayOf(1,2,3))
        transfer { Reply(it,200,bytes) } // server ignores Range
        check(file.readBytes().contentEquals(bytes))
        file.delete()
        check(runCatching { transfer { Reply(it,200,ByteArray(bytes.size)) } }.isFailure)
        check(!file.exists())
        for (malicious in listOf("http://github.com/bad", "https://github.com.evil.test/a")) {
            calls.clear()
            check(runCatching { transfer { Reply(it,302,byteArrayOf(),malicious) } }.isFailure)
            check(calls.none { it.url.toString() == malicious })
        }
        file.writeBytes(bytes.take(3).toByteArray())
        check(runCatching { transfer { Reply(it,206,bytes,range="bytes 1-15/16") } }.isFailure)
        check(file.length() < size)
        file.delete()
        check(runCatching { transfer { Reply(it,200,bytes + 0) } }.isFailure)
        check(!file.exists())
        check(runCatching { transfer { Reply(it,200,bytes.take(3).toByteArray()) } }.isFailure)
        check(file.length() in 1 until size)
        println("Updater transfer, retry, cache, redirect and integrity checks passed")
    } finally { folder.deleteRecursively() }
}
