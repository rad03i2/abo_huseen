package iq.sijil.common

import com.google.zxing.*
import com.google.zxing.common.HybridBinarizer
import com.google.zxing.qrcode.QRCodeReader
import com.google.zxing.qrcode.QRCodeWriter
import com.google.zxing.qrcode.decoder.ErrorCorrectionLevel

object WorkerQr {
    const val side = 768
    fun pixels(link: String): IntArray {
        require(link.length in 1..256)
        val image = QRCodeWriter().encode(link, BarcodeFormat.QR_CODE, side, side,
            mapOf(EncodeHintType.MARGIN to 4, EncodeHintType.ERROR_CORRECTION to ErrorCorrectionLevel.Q))
        return IntArray(side * side) { i -> if (image[i % side, i / side]) 0xff07393a.toInt() else -1 }
    }
    fun decode(width: Int, height: Int, pixels: IntArray): String {
        val source = RGBLuminanceSource(width, height, pixels)
        val hints = mapOf(DecodeHintType.TRY_HARDER to true)
        fun read(s: LuminanceSource) = QRCodeReader().decode(BinaryBitmap(HybridBinarizer(s)), hints).text
        return try { read(source) } catch (_: ReaderException) { read(source.invert()) }
    }
}
