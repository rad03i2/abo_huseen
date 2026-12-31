package iq.sijil.common

import android.app.Activity
import android.media.AudioManager
import android.os.Handler
import android.os.Looper
import android.view.WindowManager
import org.webrtc.*
import java.util.UUID

// One connection per peer. Flutter relays signaling, never microphone samples.
internal class GroupAudio(private val activity: Activity) {
    companion object {
        private var shared: PeerConnectionFactory? = null
        @Synchronized private fun engine(a: Activity): PeerConnectionFactory {
            shared?.let { return it }
            PeerConnectionFactory.initialize(PeerConnectionFactory.InitializationOptions.builder(a.applicationContext)
                .setEnableInternalTracer(false).createInitializationOptions())
            return PeerConnectionFactory.builder()
                .setVideoEncoderFactory(SoftwareVideoEncoderFactory())
                .setVideoDecoderFactory(SoftwareVideoDecoderFactory())
                .createPeerConnectionFactory().also { shared = it }
        }
    }
    private var camera: CameraVideoCapturer? = null
    private var frames: SurfaceTextureHelper? = null
    private var videoSource: VideoSource? = null
    private var localVideo: VideoTrack? = null
    private val renderers = mutableMapOf<String, SurfaceViewRenderer>()
    private val videos = mutableMapOf<String,VideoTrack>()
    private var egl: EglBase? = null
    private val levels = mutableMapOf<String,Double>()
    private fun context() = (egl ?: EglBase.create().also { egl=it }).eglBaseContext

    fun attach(id:String, renderer: SurfaceViewRenderer){
        if (self.isEmpty() || (id!=self && id !in peers)) return
        renderer.init(context(),null)
        renderer.setMirror(id==self)
        renderer.setScalingType(RendererCommon.ScalingType.SCALE_ASPECT_FILL)
        renderers.put(id,renderer)?.let { videos[id]?.removeSink(it) }
        videos[id]?.addSink(renderer)
    }
    fun detach(id:String, renderer:SurfaceViewRenderer){
        if(renderers[id]===renderer){
            renderers.remove(id)
            runCatching { videos[id]?.removeSink(renderer) }
        }
        runCatching { renderer.release() }
        releaseContext()
    }
    private fun releaseContext(){
        if(renderers.isNotEmpty() || self.isNotEmpty())return
        val old = egl
        egl=null
        runCatching { old?.release() }
    }
    private fun video(id:String, track:VideoTrack?){
        val old=videos.remove(id)
        renderers[id]?.let { renderer -> runCatching { old?.removeSink(renderer) } }
        if(track!=null){
            videos[id]=track
            renderers[id]?.let { runCatching { track.addSink(it) } }
        }
    }
    fun camera(on:Boolean) {
        if(!on) {
            runCatching { localVideo?.setEnabled(false) }
            val capture=camera
            camera=null
            runCatching { capture?.stopCapture() }
            runCatching { capture?.dispose() }
            val previous=frames
            frames=null
            runCatching { previous?.dispose() }
            return
        }
        check(self.isNotEmpty() && SijilRuntime.visible)
        if(camera!=null)return
        val cameras:CameraEnumerator=if(Camera2Enumerator.isSupported(activity)) Camera2Enumerator(activity) else Camera1Enumerator(true)
        val name=cameras.deviceNames.firstOrNull{cameras.isFrontFacing(it)} ?: cameras.deviceNames.first()
        val capture=checkNotNull(cameras.createCapturer(name,null))
        camera=capture
        try {
            frames=checkNotNull(SurfaceTextureHelper.create("MeetingCamera",context()))
            capture.initialize(frames,activity.applicationContext,videoSource!!.capturerObserver)
            capture.startCapture(480,360,15)
            localVideo!!.setEnabled(true)
        } catch(e:Throwable){camera(false);throw e}
    }
    fun meters():Map<String,Double>{
        peers.values.forEach { it.sample() }
        return levels.toMap()
    }
    private val handler = Handler(Looper.getMainLooper())
    private val peers = mutableMapOf<String, Remote>()
    private val outgoing = mutableListOf<Map<String,String>>()
    private val audio get() = activity.getSystemService(AudioManager::class.java)!!
    private var source: AudioSource? = null
    private var track: AudioTrack? = null
    private var self = ""
    private var oldMode = 0
    private var oldSpeaker = false
    private var servers = listOf<PeerConnection.IceServer>()

    @Suppress("DEPRECATION")
    fun start(args: Map<*,*>) {
        close()
        check(!activity.isFinishing && !activity.isDestroyed)
        val list = mutableListOf(PeerConnection.IceServer.builder("stun:stun.l.google.com:19302").createIceServer())
        val turn = args["relay"] as? Map<*,*>
        if (turn != null) list.add(PeerConnection.IceServer.builder(turn["url"] as String)
            .setUsername(turn["username"] as String).setPassword(turn["password"] as String).createIceServer())
        servers = list
        // Check the release bootstrap before loading JNI to avoid a native abort.
        Class.forName("org.jni_zero.JniZero", false, activity.classLoader)
        val factory = engine(activity)
        oldMode = audio.mode
        oldSpeaker = audio.isSpeakerphoneOn
        self = args["endpoint"] as String
        try {
            audio.mode = AudioManager.MODE_IN_COMMUNICATION
            route(true)
            activity.window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
            source = factory.createAudioSource(MediaConstraints())
            track = factory.createAudioTrack("sijil-audio", source!!)
            if((args["self"] as? Map<*,*>)?.get("silenced")==true)track?.setEnabled(false)
            videoSource = factory.createVideoSource(false)
            localVideo = factory.createVideoTrack("sijil-camera",videoSource!!).also { it.setEnabled(false) }
            video(self,localVideo)
        } catch(e: Throwable) { close(); throw e }
    }
    @Suppress("DEPRECATION")
    private fun route(speaker:Boolean){
        // A disconnected Bluetooth device or a vendor rejecting routing
        // should leave the default output selected, not terminate the call.
        try { selectRoute(speaker) } catch (_:RuntimeException) { }
    }
    @Suppress("DEPRECATION")
    private fun selectRoute(speaker:Boolean){
        if(android.os.Build.VERSION.SDK_INT>=31){
            val current=audio.communicationDevice?.type
            if(current!=null&&current!=1&&current!=2)return
            val target=audio.availableCommunicationDevices.firstOrNull { it.type==(if(speaker)2 else 1) }
            if(target!=null&&audio.setCommunicationDevice(target))return
        }
        if(!audio.isWiredHeadsetOn&&!audio.isBluetoothScoOn)audio.isSpeakerphoneOn = speaker
    }
    fun controls(muted: Boolean, speaker: Boolean) {
        check(self.isNotEmpty())
        track?.setEnabled(!muted)
        route(speaker)
    }
    fun exchange(args: Map<*,*>): Map<String,Any> {
        check(self.isNotEmpty() && self == args["endpoint"])
        val ids = (args["peers"] as List<*>).map { (it as Map<*,*>)["endpoint"] as String }.toSet()
        require(ids.size <= 7)
        for (id in peers.keys.toList()) if (id !in ids) peers.remove(id)?.dispose()
        for (id in ids) if (id !in peers) {
            val remote = Remote(id)
            peers[id] = remote
            remote.guard { remote.start() }
        }
        for (peer in args["peers"] as List<*>) {
            val row=peer as Map<*,*>
            peers[row["endpoint"]]?.let { remote -> remote.guard { remote.allowSound(row["silenced"]!=true) } }
        }
        if((args["self"] as? Map<*,*>)?.get("silenced")==true)track?.setEnabled(false)
        for (input in args["incoming"] as List<*>) {
            val msg = input as Map<*,*>
            val data = msg["packet"] as Map<*,*>
            peers[msg["source"]]?.let { remote ->
                remote.guard { remote.receive(data["type"] as String,data["value"] as String) }
            }
        }
        val packets = outgoing.take(60)
        outgoing.subList(0, packets.size).clear()
        return mapOf("packets" to packets, "connected" to peers.values.count { it.connected },
            "failed" to peers.values.count { it.disposed })
    }
    @Suppress("DEPRECATION")
    fun close() {
        if (self.isEmpty()) return
        camera(false)
        video(self,null)
        levels.clear()
        self = ""
        val old = peers.values.toList()
        peers.clear()
        old.forEach { runCatching { it.dispose() } }
        outgoing.clear()
        runCatching { localVideo?.dispose() }
        localVideo=null
        runCatching { videoSource?.dispose() }
        videoSource=null
        releaseContext()
        runCatching { track?.dispose() }
        track = null
        runCatching { source?.dispose() }
        source = null
        activity.window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        if(android.os.Build.VERSION.SDK_INT>=31)runCatching{audio.clearCommunicationDevice()}
        runCatching { audio.isSpeakerphoneOn = oldSpeaker; audio.mode = oldMode }
    }
    private inner class Remote(val id:String) : PeerConnection.Observer {
        lateinit var pc: PeerConnection
        var connected = false
        var ready = false
        var settingRemote = false
        var disposed = false
            private set
        private var measuring = false
        private var lastSample = 0L
        val pending = mutableListOf<IceCandidate>()
        // Native callbacks can arrive after a renderer or the entire meeting
        // went away. Only the current remote may touch its native handles.
        fun guard(task:()->Unit) {
            if (disposed || peers[id] !== this) return
            try { task() } catch (_:Exception) { dispose() }
            catch (_:AssertionError) { dispose() }
        }
        fun dispatch(task:()->Unit) {
            handler.post { guard(task) }
        }
        fun start() {
            val config = PeerConnection.RTCConfiguration(servers)
            config.sdpSemantics = PeerConnection.SdpSemantics.UNIFIED_PLAN
            pc = checkNotNull(engine(activity).createPeerConnection(config, this))
            pc.addTrack(track!!, listOf("speech"))
            pc.addTrack(localVideo!!, listOf("speech"))
            if(self < id) pc.createOffer(callback(::local),MediaConstraints())
        }
        var audioIn:AudioTrack?=null
        var permitted=true
        fun allowSound(enabled:Boolean){
            if (permitted==enabled) return
            permitted=enabled
            audioIn?.setEnabled(enabled)
        }
        override fun onAddTrack(receiver:RtpReceiver, streams:Array<out MediaStream>){
            val t=runCatching { receiver.track() }.getOrNull() ?: return
            dispatch {
                if(t is VideoTrack)video(id,t)
                if(t is AudioTrack){audioIn=t;t.setEnabled(permitted)}
            }
        }
        fun sample(){
            if (!connected || disposed) { levels.remove(id); return }
            val now=android.os.SystemClock.elapsedRealtime()
            if (measuring || now-lastSample<300L) return
            measuring=true
            lastSample=now
            // Meters are optional. Never build an unbounded backlog when a
            // device is slow, and never propagate an error into a JNI callback.
            runCatching {
                pc.getStats { report ->
                    var mine=0.0
                    var theirs=0.0
                    runCatching {
                        for(stat in report.statsMap.values){
                            val raw=(stat.members["audioLevel"] as? Number)?.toDouble() ?: continue
                            if(!raw.isFinite())continue
                            val v=raw.coerceIn(0.0,1.0)
                            if(stat.type=="media-source")mine=v
                            if(stat.type=="inbound-rtp")theirs=v
                        }
                    }
                    dispatch {
                        measuring=false
                        if(connected){levels[self]=mine;levels[id]=if(permitted)theirs else 0.0}
                    }
                }
            }.onFailure { measuring=false }
        }
        fun dispose() {
            if(disposed)return
            disposed=true
            connected=false
            pending.clear()
            outgoing.removeAll { it["to"]==id }
            video(id,null)
            audioIn=null
            levels.remove(id)
            if(::pc.isInitialized)runCatching { pc.dispose() }
        }
        fun callback(created:(SessionDescription)->Unit={},set:()->Unit={}) = object : SdpObserver {
            override fun onCreateSuccess(desc: SessionDescription) = dispatch { created(desc) }
            override fun onSetSuccess() = dispatch(set)
            override fun onCreateFailure(reason:String) = dispatch { dispose() }
            override fun onSetFailure(reason:String) = dispatch { dispose() }
        }
        fun send(type:String,value:String) {
            if(outgoing.size<180)outgoing.add(mapOf("to" to id,"type" to type,"value" to value,"key" to UUID.randomUUID().toString()))
        }
        fun local(desc:SessionDescription) {
            pc.setLocalDescription(callback(set={send(desc.type.canonicalForm(),desc.description)}),desc)
        }
        fun receive(type:String,value:String) {
            if(type=="ice"){
                val ice=value.split("|",limit=3).let { if(it.size==3)IceCandidate(it[0],it[1].toIntOrNull()?.takeIf { index -> index>=0 } ?: return,it[2]) else IceCandidate("0",0,value) }
                if(ready)pc.addIceCandidate(ice) else if(pending.size<128)pending.add(ice)
                return
            }
            if(type!=(if(self<id)"answer" else "offer") || ready || settingRemote)return
            settingRemote=true
            val desc=SessionDescription(SessionDescription.Type.fromCanonicalForm(type),value)
            pc.setRemoteDescription(callback(set={
                ready=true
                pending.forEach { pc.addIceCandidate(it) }
                pending.clear()
                if(type=="offer")pc.createAnswer(callback(::local),MediaConstraints())
            }),desc)
        }
        override fun onIceCandidate(c:IceCandidate) = dispatch {send("ice",if(c.sdpMLineIndex==0)c.sdp else "${c.sdpMid}|${c.sdpMLineIndex}|${c.sdp}")}
        override fun onIceConnectionChange(s:PeerConnection.IceConnectionState) = dispatch {
            connected = s==PeerConnection.IceConnectionState.CONNECTED || s==PeerConnection.IceConnectionState.COMPLETED
            if(s==PeerConnection.IceConnectionState.FAILED)dispose()
        }
        override fun onIceConnectionReceivingChange(r:Boolean) {}
        override fun onIceGatheringChange(s:PeerConnection.IceGatheringState) {}
        override fun onIceCandidatesRemoved(c:Array<out IceCandidate>) {}
        override fun onSignalingChange(s:PeerConnection.SignalingState) {}
        override fun onAddStream(s:MediaStream) {}
        override fun onRemoveStream(s:MediaStream) {}
        override fun onDataChannel(d:DataChannel) {}
        override fun onRenegotiationNeeded() {}
    }
}
