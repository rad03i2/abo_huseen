package iq.sijil.common

import android.media.MediaCodec
import android.media.MediaExtractor
import android.media.MediaFormat
import java.io.File
import java.nio.ByteOrder
import kotlin.math.abs
import kotlin.math.sqrt

// Decode AAC on a background thread. Only the peak per time bucket is retained.
internal object VoicePeaks {
    // Keep a batch of voice messages off the inbox and session storage queue.
    val decoder = java.util.concurrent.Executors.newSingleThreadExecutor()
    fun read(dir: File, data: ByteArray): Map<String, Any> {
        require(data.size in 1..660000)
        val file = File.createTempFile("sijil-wave-", ".m4a", dir)
        val extractor = MediaExtractor()
        try {
            file.writeBytes(data)
            extractor.setDataSource(file.path)
            file.delete()
            val index = (0 until extractor.trackCount).first {
                extractor.getTrackFormat(it).getString(MediaFormat.KEY_MIME) == MediaFormat.MIMETYPE_AUDIO_AAC
            }
            extractor.selectTrack(index)
            val format = extractor.getTrackFormat(index)
            val duration = format.getLong(MediaFormat.KEY_DURATION)
            require(duration in 1000..66000000L)
            var rate = format.getInteger(MediaFormat.KEY_SAMPLE_RATE)
            var channels = format.getInteger(MediaFormat.KEY_CHANNEL_COUNT)
            val peaks = IntArray(42)
            val codec = MediaCodec.createDecoderByType(MediaFormat.MIMETYPE_AUDIO_AAC)
            try {
                codec.configure(format, null, null, 0)
                codec.start()
                val info = MediaCodec.BufferInfo()
                var waiting = true
                var loops = 0
                val deadline = android.os.SystemClock.elapsedRealtime() + 12000
                while (++loops < 18000 && android.os.SystemClock.elapsedRealtime() < deadline) {
                    if (waiting) {
                        val i = codec.dequeueInputBuffer(2000)
                        if (i >= 0) {
                            val n = extractor.readSampleData(codec.getInputBuffer(i)!!, 0)
                            if (n < 0) {
                                codec.queueInputBuffer(i, 0, 0, 0, MediaCodec.BUFFER_FLAG_END_OF_STREAM)
                                waiting = false
                            } else {
                                codec.queueInputBuffer(i, 0, n, extractor.sampleTime, 0)
                                extractor.advance()
                            }
                        }
                    }
                    val out = codec.dequeueOutputBuffer(info, if (waiting) 1000L else 10000L)
                    if (out == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED) {
                        rate = codec.outputFormat.getInteger(MediaFormat.KEY_SAMPLE_RATE)
                        channels = codec.outputFormat.getInteger(MediaFormat.KEY_CHANNEL_COUNT)
                    } else if (out >= 0) {
                        try {
                            require(rate in 8000..192000 && channels in 1..8)
                            val samples = if (info.size > 0) codec.getOutputBuffer(out)?.order(ByteOrder.LITTLE_ENDIAN)?.asShortBuffer() else null
                            var sample = 0L
                            while (samples != null && samples.hasRemaining()) {
                                val t = info.presentationTimeUs + sample++ * 1000000L / (rate * channels)
                                val b = (t * peaks.size / duration).coerceIn(0L, peaks.lastIndex.toLong()).toInt()
                                peaks[b] = maxOf(peaks[b], abs(samples.get().toInt()))
                            }
                        } finally { codec.releaseOutputBuffer(out, false) }
                        if (info.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM != 0) {
                            val max = maxOf(1, peaks.maxOrNull() ?: 1)
                            return mapOf("duration" to (duration / 1000).toInt(),
                                "peaks" to peaks.map { sqrt(it.toDouble() / max) })
                        }
                    }
                }
                error("Audio decode timed out")
            } finally { runCatching { codec.stop() }; codec.release() }
        } finally { extractor.release(); file.delete() }
    }
}
