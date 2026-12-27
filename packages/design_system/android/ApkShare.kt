package iq.sijil.common

import android.content.ClipData
import android.content.ClipDescription
import android.content.Intent
import android.net.Uri

// Put both representations on a single item. Receivers may read either
// the original extras or ClipData. This does not touch the system clipboard.
fun apkShareIntent(uri: Uri, caption: String): Intent {
    require(uri.scheme == "content" && caption.isNotBlank())
    val mime = "application/vnd.android.package-archive"
    return Intent(Intent.ACTION_SEND).apply {
        type = mime
        putExtra(Intent.EXTRA_STREAM, uri)
        putExtra(Intent.EXTRA_TEXT, caption)
        clipData = ClipData(
            uri.lastPathSegment,
            arrayOf(mime, ClipDescription.MIMETYPE_TEXT_PLAIN),
            ClipData.Item(caption, null, uri)
        )
        addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
    }
}
