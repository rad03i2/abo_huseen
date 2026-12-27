package iq.sijil.common

import android.content.*
import android.database.MatrixCursor
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.net.Uri
import android.os.ParcelFileDescriptor
import android.os.SystemClock
import android.provider.OpenableColumns
import java.io.ByteArrayOutputStream
import java.io.FileNotFoundException
import java.util.UUID

// Only the URI explicitly granted to the chosen target can read the current PNG.
class InviteProvider : ContentProvider() {
    companion object {
        private data class Item(val path: String, val png: ByteArray, val until: Long)
        @Volatile private var item: Item? = null
        fun grant(context: Context, png: ByteArray): Uri {
            val path = "/${UUID.randomUUID()}/sijil-qr.png"
            item = Item(path, png, SystemClock.elapsedRealtime() + 300000L)
            return Uri.parse("content://${context.packageName}.invites$path")
        }
        fun png(link: String): ByteArray {
            val size = WorkerQr.side
            val bitmap = Bitmap.createBitmap(WorkerQr.pixels(link), size, size, Bitmap.Config.ARGB_8888)
            val out = ByteArrayOutputStream()
            check(bitmap.compress(Bitmap.CompressFormat.PNG, 100, out))
            bitmap.recycle()
            return out.toByteArray()
        }
        fun decode(context: Context, uri: Uri): String {
            require(uri.scheme == "content")
            val resolver = context.contentResolver
            val opts = BitmapFactory.Options().apply { inJustDecodeBounds = true }
            resolver.openInputStream(uri)!!.use { BitmapFactory.decodeStream(it, null, opts) }
            require(opts.outWidth in 1..30000 && opts.outHeight in 1..30000)
            opts.inSampleSize = 1
            while (maxOf(opts.outWidth, opts.outHeight) / opts.inSampleSize > 2048) opts.inSampleSize *= 2
            opts.inJustDecodeBounds = false
            val b = resolver.openInputStream(uri)!!.use { BitmapFactory.decodeStream(it, null, opts) }!!
            val w = b.width
            val h = b.height
            val pixels = IntArray(w * h)
            b.getPixels(pixels, 0, w, 0, 0, w, h)
            b.recycle()
            return WorkerQr.decode(w, h, pixels)
        }
    }
    private fun data(uri: Uri) = item?.takeIf {
        it.path == uri.path && SystemClock.elapsedRealtime() < it.until
    }?.png ?: throw FileNotFoundException()
    override fun onCreate() = true
    override fun getType(uri: Uri) = "image/png"
    override fun insert(uri: Uri, v: ContentValues?) = null
    override fun update(uri: Uri, v: ContentValues?, s: String?, a: Array<String>?) = 0
    override fun delete(uri: Uri, s: String?, a: Array<String>?) = 0
    override fun query(uri: Uri, p: Array<String>?, s: String?, a: Array<String>?, o: String?) =
        MatrixCursor(arrayOf(OpenableColumns.DISPLAY_NAME, OpenableColumns.SIZE)).apply {
            addRow(arrayOf<Any>("sijil-qr.png", data(uri).size))
        }
    override fun openFile(uri: Uri, mode: String): ParcelFileDescriptor {
        if (mode != "r") throw FileNotFoundException()
        return openPipeHelper(uri, getType(uri), null, data(uri)) { fd, _, _, _, bytes ->
            runCatching { ParcelFileDescriptor.AutoCloseOutputStream(fd).use { it.write(bytes) } }
        }
    }
}
