package iq.sijil.common

import android.content.ClipData
import android.content.Intent
import android.net.Uri

// Sharing a binary never carries credentials, links or clipboard data.
fun apkShareIntent(uri: Uri): Intent {
    require(uri.scheme == "content")
    val mime = "application/vnd.android.package-archive"
    return Intent(Intent.ACTION_SEND).apply {
        type = mime
        putExtra(Intent.EXTRA_STREAM, uri)
        clipData = ClipData(uri.lastPathSegment, arrayOf(mime), ClipData.Item(uri))
        addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
    }
}
