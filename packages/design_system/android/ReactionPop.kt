package iq.sijil.common

import android.media.AudioAttributes
import android.media.AudioFormat
import android.media.AudioTrack
import kotlin.math.PI
import kotlin.math.exp
import kotlin.math.sin

// A single, soft rising bubble, generated locally for the reaction tray.
internal object ReactionPop {
    private const val rate = 24000
    private val pcm = ShortArray(2400) { i ->
        val t = i.toDouble() / rate
        val envelope = (1 - exp(-1100 * t)) * exp(-53 * t)
        (14000 * envelope * sin(2 * PI * (370 * t + 2900 * t * t))).toInt().toShort()
    }
    private val executor = java.util.concurrent.Executors.newSingleThreadExecutor()
    fun play(sent: Boolean = false) {
        executor.execute {
            if (!SijilRuntime.visible) return@execute
            runCatching {
                val t = AudioTrack.Builder()
                    .setAudioAttributes(AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_ASSISTANCE_SONIFICATION)
                        .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION).build())
                    .setAudioFormat(AudioFormat.Builder().setEncoding(AudioFormat.ENCODING_PCM_16BIT)
                        .setSampleRate(rate).setChannelMask(AudioFormat.CHANNEL_OUT_MONO).build())
                    .setTransferMode(AudioTrack.MODE_STATIC).setBufferSizeInBytes(pcm.size * 2).build()
                try {
                    if(sent) t.playbackRate = 30000
                    if (t.write(pcm, 0, pcm.size) == pcm.size && SijilRuntime.visible) {
                        t.play()
                        Thread.sleep(170)
                    }
                } finally { t.release() }
            }
        }
    }
}
