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

// A direct chat URL is handed only to an installed WhatsApp package.
fun loginTextIntent(number: String, text: String, customScheme: Boolean = false): Intent {
    require(number.matches(Regex("[1-9][0-9]{7,14}")) && text.isNotBlank())
    val uri = if (customScheme) {
        Uri.Builder().scheme("whatsapp").authority("send").appendQueryParameter("phone", number)
    } else {
        Uri.Builder().scheme("https").authority("wa.me").appendPath(number)
    }.appendQueryParameter("text", text).build()
    return Intent(Intent.ACTION_VIEW, uri)
}

fun addressWhatsApp(intent: Intent, number: String, pkg: String): Intent {
    require(pkg in listOf("com.whatsapp", "com.whatsapp.w4b"))
    return Intent(intent).setPackage(pkg).apply {
        if (number.isNotEmpty()) {
            require(number.matches(Regex("[1-9][0-9]{7,14}")))
            putExtra("jid", "$number@s.whatsapp.net")
        }
    }
}
