package iq.sijil.common

import android.app.Activity
import android.content.pm.PackageManager
import android.media.MediaPlayer
import android.media.MediaRecorder
import android.provider.ContactsContract.CommonDataKinds.Phone
import android.util.Base64
import io.flutter.plugin.common.MethodChannel.Result
import java.io.File

// All data is local until the user confirms a selection or sends a recording.
internal class ConversationTools(private val activity: Activity) {
    private var permission: Result? = null
    private var recorder: MediaRecorder? = null
    private var player: MediaPlayer? = null
    private val voice = File(activity.cacheDir, "record.m4a")
    private val clip = File(activity.cacheDir, "preview.m4a")

    fun request(code: Int, reply: Result) {
        if (permission != null) return reply.error("busy", null, null)
        if (code == 835 && activity.packageName != "iq.sijil.manager")
            return reply.error("role", null, null)
        val name = if (code == 838) android.Manifest.permission.CAMERA else if (code == 835) android.Manifest.permission.READ_CONTACTS else android.Manifest.permission.RECORD_AUDIO
        permission = reply
        if (activity.checkSelfPermission(name) == PackageManager.PERMISSION_GRANTED) granted(code, true)
        else try { activity.requestPermissions(arrayOf(name), code) }
        catch (_: Exception) { granted(code, false) }
    }
    fun granted(code: Int, ok: Boolean) {
        val reply = permission ?: return
        permission = null
        if (!ok) return reply.error("permission", null, null)
        if (code == 837 || code == 838) return reply.success(true)
        if (code == 835) {
            Thread {
                val rows = runCatching {
                    val list = mutableListOf<Map<String, String>>()
                    activity.contentResolver.query(Phone.CONTENT_URI,
                        arrayOf(Phone.DISPLAY_NAME, Phone.NUMBER), null, null, Phone.DISPLAY_NAME + " ASC")?.use {
                        while (it.moveToNext()) {
                            val number = it.getString(1) ?: continue
                            list.add(mapOf("name" to (it.getString(0) ?: ""), "number" to number))
                        }
                    }
                    list.distinct()
                }.getOrNull()
                activity.runOnUiThread {
                    if (rows == null) reply.error("contacts", null, null) else reply.success(rows)
                }
            }.start()
            return
        }
        try {
            stopPlayback()
            check(recorder == null && SijilRuntime.visible)
            @Suppress("DEPRECATION") val r = MediaRecorder()
            recorder = r
            r.setAudioSource(MediaRecorder.AudioSource.MIC)
            r.setOutputFormat(MediaRecorder.OutputFormat.MPEG_4)
            r.setAudioEncoder(MediaRecorder.AudioEncoder.AAC)
            r.setAudioSamplingRate(44100)
            r.setAudioEncodingBitRate(48000)
            r.setMaxDuration(65000)
            r.setMaxFileSize(650000)
            r.setOutputFile(voice.absolutePath)
            r.prepare()
            r.start(); RoomSound.recording=true
            reply.success(true)
        } catch (_: Exception) {
            stopRecord(false)
            reply.error("mic", null, null)
        }
    }
    fun amplitude():Int=runCatching{recorder?.maxAmplitude?:0}.getOrDefault(0)
    fun stopRecord(keep: Boolean): String? {
        RoomSound.recording=false
        val r = recorder ?: return null
        recorder = null
        return try {
            r.stop()
            if (keep && voice.length() in 512L..650000L)
                Base64.encodeToString(voice.readBytes(), Base64.NO_WRAP) else null
        } catch (_: Exception) { null }
        finally { runCatching { r.release() }; voice.delete() }
    }
    fun play(data: ByteArray): Int {
        stopPlayback()
        require(data.size in 1..660000)
        clip.writeBytes(data)
        val p = MediaPlayer()
        player = p
        try {
            p.setDataSource(clip.absolutePath)
            p.setOnCompletionListener { if (player === it) stopPlayback() }
            p.setOnErrorListener { current,_,_ -> if (current === player) stopPlayback(); true }
            p.prepare()
            val duration = p.duration
            require(duration in 1..66000)
            p.start()
            return duration
        } catch (e: Exception) { stopPlayback(); throw e }
    }
    fun adjust(op:String,value:Number){
        val p=checkNotNull(player)
        when(op){
            "seek"->p.seekTo(value.toInt().coerceIn(0,p.duration))
            "pause"->if(value.toInt()==1)p.pause() else p.start()
            "speed"->{val active=p.isPlaying;p.playbackParams=p.playbackParams.setSpeed(value.toFloat().coerceIn(1f,2f));if(!active)p.pause()}
        }
    }
    fun position():Int = runCatching { player?.currentPosition ?: -1 }.getOrDefault(-1)
    fun stopPlayback() {
        val old=player
        player = null
        runCatching { old?.release() }
        clip.delete()
    }
    fun close() {
        stopRecord(false)
        stopPlayback()
        voice.delete()
    }
}
