package iq.sijil.common

import android.content.Context
import android.media.AudioAttributes
import android.os.Handler
import android.os.Looper
import android.speech.tts.TextToSpeech

/** Compare membership, not ICE connection counts. An ICE restart is not a new arrival. */
internal class MeetingCues(private val context: Context) {
    private val events=MeetingRoster()
    private var speech: TextToSpeech? = null
    private var ready=false
    private val queue=ArrayDeque<String>()
    private val main=Handler(Looper.getMainLooper())
    private var sequence=0
    private var generation=0L

    fun sync(data: Map<*,*>) {
        val self=data["self"] as? Map<*,*> ?: return
        val participants=listOf(self)+(data["peers"] as? List<*>)?.filterIsInstance<Map<*,*>>().orEmpty()
        val roster=participants.mapNotNull { row ->
            val id=row["endpoint"] as? String ?: return@mapNotNull null
            id to (row["name"] as? String).orEmpty().trim()
        }.toMap()
        val delta=events.update(self["endpoint"] as? String ?: return,roster)
        if(delta.left)RoomSound.play(context,"leave")
        if(delta.names.isNotEmpty()) {
            if(delta.left)main.postDelayed({if(CallAlerts.busy)runCatching { RoomSound.play(context,"join") }},420)
            else RoomSound.play(context,"join")
            if(data["direct"]!=true && RoomSound.canSpeak(context)){
                for (name in delta.names) if(name.isNotBlank())announce(name)
            }
        }
    }
    private fun announce(name:String){
        if(queue.size<16)queue.addLast("تم انضمام "+name.take(180))
        if(speech!=null){if(ready)flush();return}
        runCatching {
            val owner=generation
            speech=TextToSpeech(context){status->main.post {
                if (owner!=generation) return@post
                val engine=speech ?: return@post
                if(status!=TextToSpeech.SUCCESS)return@post
                runCatching {
                    val ar=engine.voices?.filter { it.locale.language=="ar" && !it.isNetworkConnectionRequired &&
                        !it.features.orEmpty().contains(TextToSpeech.Engine.KEY_FEATURE_NOT_INSTALLED) }
                        ?.maxByOrNull { it.quality + if(it.locale.country=="IQ")1000 else 0 } ?: return@runCatching
                    if(engine.setVoice(ar)!=TextToSpeech.SUCCESS)return@runCatching
                    engine.setAudioAttributes(AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_VOICE_COMMUNICATION)
                        .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH).build())
                    ready=true
                    flush()
                }
            }}
        }
    }
    private fun flush(){
        if(!CallAlerts.busy || !RoomSound.canSpeak(context)){queue.clear();return}
        val options=android.os.Bundle().apply {
            putFloat(TextToSpeech.Engine.KEY_PARAM_VOLUME,if(RoomSound.profile(context)=="soft")0.24f else 0.72f)
        }
        while(queue.isNotEmpty()){
            val text=queue.removeFirst()
            runCatching{speech?.speak(text,TextToSpeech.QUEUE_ADD,options,"arrival-"+(++sequence))}
        }
    }
    fun silence(){
        queue.clear()
        runCatching{speech?.stop()}
    }
    fun close(){
        generation++
        silence()
        main.removeCallbacksAndMessages(null)
        runCatching{speech?.shutdown()}
        speech=null
        ready=false
        events.clear()
    }
}
