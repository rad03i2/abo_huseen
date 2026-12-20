package iq.sijil.common

import android.Manifest
import android.app.*
import android.app.job.*
import android.content.*
import android.content.pm.PackageManager
import android.database.MatrixCursor
import android.media.AudioAttributes
import android.media.SoundPool
import android.net.Uri
import android.os.Build
import android.os.ParcelFileDescriptor
import android.provider.OpenableColumns
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.Base64
import io.flutter.plugin.common.MethodChannel
import org.json.JSONObject
import java.io.File
import java.io.FileNotFoundException
import java.net.HttpURLConnection
import java.net.URL
import java.security.KeyStore
import java.security.MessageDigest
import java.util.Calendar
import java.util.TimeZone
import java.text.SimpleDateFormat
import java.util.Locale
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicBoolean
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.Response
import okhttp3.WebSocket
import okhttp3.WebSocketListener
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

internal object SijilRuntime {
    fun statusIcon(c:Context):Int = c.resources.getIdentifier("sijil_notification","drawable",c.packageName).takeIf { it != 0 } ?: android.R.drawable.ic_dialog_info
    const val jobId = 8001
    private const val channel = "sijil_updates_v2"
    private const val alias = "sijil_session_v2"
    @Volatile var visible = false
    private val polling = AtomicBoolean(false)
    // Keystore, durable preference writes and JSON observation never run on
    // Flutter's UI thread. A single queue preserves vault operation ordering.
    val io = Executors.newSingleThreadExecutor()
    private val liveRequested = AtomicBoolean(false)
    @Volatile private var liveForeground = false
    fun liveStarted(){liveForeground=true}
    fun liveEnded(){liveForeground=false;liveRequested.set(false)}
    fun liveEnabled(c:Context)=prefs(c).getBoolean("live_enabled",true)
    private fun stopLive(c:Context){
        // Never cancel a just-requested foreground service before it calls
        // startForeground. Its first tick sees the cleared/disabled session.
        if(liveForeground) runCatching{c.stopService(Intent(c,SijilLiveSync::class.java))}
    }
    private fun prefs(c: Context) = c.getSharedPreferences("sijil_private", Context.MODE_PRIVATE)
    private fun key(): SecretKey {
        val ks = KeyStore.getInstance("AndroidKeyStore").apply{load(null)}
        (ks.getKey(alias,null) as? SecretKey)?.let{return it}
        return KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES,"AndroidKeyStore").apply {
            init(KeyGenParameterSpec.Builder(alias,KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT)
                .setBlockModes(KeyProperties.BLOCK_MODE_GCM).setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE).build())
        }.generateKey()
    }
    @Synchronized fun load(c: Context): String? {
        val v=prefs(c).getString("session",null) ?: return null
        return try {
            val pieces=v.split(":")
            val cipher=Cipher.getInstance("AES/GCM/NoPadding")
            cipher.init(Cipher.DECRYPT_MODE,key(),GCMParameterSpec(128,Base64.decode(pieces[0],Base64.NO_WRAP)))
            String(cipher.doFinal(Base64.decode(pieces[1],Base64.NO_WRAP)),Charsets.UTF_8)
        }catch(_:Exception){clear(c);null}
    }
    @Synchronized fun save(c:Context, text:String) {
        val old=load(c)?.let{runCatching{JSONObject(it).getJSONObject("auth").optString("username")}.getOrNull()}
        val next=JSONObject(text)
        val name=next.getJSONObject("auth").optString("username")
        val cipher=Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.ENCRYPT_MODE,key())
        val stored=Base64.encodeToString(cipher.iv,Base64.NO_WRAP)+":"+Base64.encodeToString(cipher.doFinal(text.toByteArray(Charsets.UTF_8)),Base64.NO_WRAP)
        val editor=prefs(c).edit().putString("session",stored)
        if(old!=name){editor.remove("observed");prefs(c).all.keys.filter{it.startsWith("inbox_seen_")}.forEach{editor.remove(it)}}
        check(editor.commit())
        runCatching{schedule(c)};enableLive(c)
    }
    @Synchronized fun clear(c:Context) {
        prefs(c).edit().clear().commit()
        runCatching{KeyStore.getInstance("AndroidKeyStore").apply{load(null)}.deleteEntry(alias)}
        stopLive(c)
        runCatching{c.getSystemService(JobScheduler::class.java).cancel(jobId)}
        runCatching{c.getSystemService(NotificationManager::class.java).cancelAll()}
    }
    fun schedule(c:Context) {
        val j=c.getSystemService(JobScheduler::class.java)
        if(j.getPendingJob(jobId)==null)j.schedule(JobInfo.Builder(jobId,ComponentName(c,SijilSyncJob::class.java))
            .setRequiredNetworkType(JobInfo.NETWORK_TYPE_ANY).setPersisted(true).setPeriodic(15*60*1000L).build())
    }
    fun channel(c:Context) {
        if(Build.VERSION.SDK_INT>=26) {
            val sound=Uri.parse("android.resource://${c.packageName}/"+c.resources.getIdentifier("notification","raw",c.packageName))
            c.getSystemService(NotificationManager::class.java).createNotificationChannel(NotificationChannel(channel,"تحديثات سجل",NotificationManager.IMPORTANCE_HIGH).apply {
                description="اليوميات والدفعات والتغييرات في الحساب"
                enableVibration(true);vibrationPattern=longArrayOf(0,200,100,220)
                setSound(sound,AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_NOTIFICATION).build())
                lockscreenVisibility=Notification.VISIBILITY_PRIVATE
            })
        }
    }
    @Synchronized fun observe(c:Context, data:JSONObject) {
        val session=load(c)?.let{JSONObject(it)}?:return
        if(session.optBoolean("manager")||data.optString("username")!=session.getJSONObject("auth").optString("username"))return
        val w=data.optJSONArray("workers")?.optJSONObject(0)?:return
        val project=data.optJSONObject("project")?.optString("id")?:return
        val version=data.optLong("version",0)
        val rows=w.optJSONArray("history")?:org.json.JSONArray()
        var newest:JSONObject?=null
        for(i in 0 until rows.length()){
            val e=rows.optJSONObject(i)?:continue
            if(newest==null||e.optLong("version")>newest!!.optLong("version"))newest=e
        }
        val profile=JSONObject().put("name",w.optString("name")).put("profile",w.optJSONObject("profile")?:JSONObject())
        val events=w.optJSONArray("activity")?:org.json.JSONArray()
        val value=JSONObject().put("name",profile.toString()).put("balance",w.optLong("totalBalance",w.optLong("balance")))
            .put("latest",newest?.optString("id")?:"").put("latestVersion",newest?.optLong("version")?:0)
            .put("requests",data.optJSONArray("requests")?:org.json.JSONArray()).put("events",events).toString()
        val signature=MessageDigest.getInstance("SHA-256").digest(value.toByteArray(Charsets.UTF_8)).joinToString(""){"%02x".format(it)}
        val old=prefs(c).getString("observed",null)?.let{runCatching{JSONObject(it)}.getOrNull()}
        if(old!=null&&old.optString("project")==project&&version<old.optLong("version"))return
        prefs(c).edit().putString("observed",JSONObject().put("signature",signature).put("project",project).put("version",version).toString()).apply()
        if(old==null||old.optString("project")!=project||old.optString("signature")==signature)return
        if(version<=old.optLong("version"))return
        val title=when(newest?.optString("kind")){
            "payment"-> if(newest!!.optLong("version")>old.optLong("version"))(if(newest!!.optString("type")=="سلفة")"تم تسجيل سلفة في حسابك" else "وصلتك دفعة جديدة") else "تم تحديث حسابك"
            "attendance"-> if(newest!!.optLong("version")>old.optLong("version"))"تم تسجيل أو تحديث يوميتك" else "تم تحديث حسابك"
            else->"تم تحديث حسابك"
        }
        // Lock-screen text omits wages and other personal details.
        notify(c,title,"افتح تطبيق سجل للاطلاع على تفاصيل حسابك",version.toInt())
    }
    @Synchronized fun observeInbox(c:Context,data:JSONObject){
        val session=load(c)?.let{JSONObject(it)}?:return
        if(data.optString("username")!=session.getJSONObject("auth").optString("username"))return
        val project=data.optString("project");if(project.isEmpty()||project!=session.optString("project"))return
        val notices=data.optJSONArray("notices")?:return
        val key="inbox_seen_"+project
        val seen=prefs(c).getLong(key,0)
        var newest=seen
        val pending=mutableListOf<JSONObject>()
        for(i in 0 until notices.length()){
            val n=notices.optJSONObject(i)?:continue
            val seq=n.optLong("seq");newest=maxOf(newest,seq)
            if(seq>seen&&!n.optBoolean("read"))pending.add(n)
        }
        if(newest>seen)prefs(c).edit().putLong(key,newest).apply()
        // Limit a backlog alert burst; the complete inbox remains on the server.
        for(n in pending.take(4).reversed())notify(c,n.optString("title"),n.optString("body"),(n.optLong("seq")%1000000000L).toInt()+10000)
    }
    private fun notify(c:Context,title:String,body:String,id:Int) {
        if(Build.VERSION.SDK_INT>=33&&c.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS)!=PackageManager.PERMISSION_GRANTED)return
        channel(c)
        val launch=c.packageManager.getLaunchIntentForPackage(c.packageName)?:return
        val pending=PendingIntent.getActivity(c,0,launch,PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
        val b=if(Build.VERSION.SDK_INT>=26)Notification.Builder(c,channel)else Notification.Builder(c)
        b.setSmallIcon(statusIcon(c)).setContentTitle(title).setContentText(body).setStyle(Notification.BigTextStyle().bigText(body))
            .setContentIntent(pending).setAutoCancel(true).setVisibility(Notification.VISIBILITY_PRIVATE).setPriority(Notification.PRIORITY_HIGH)
        if(Build.VERSION.SDK_INT<26) b.setSound(Uri.parse("android.resource://${c.packageName}/"+c.resources.getIdentifier("notification","raw",c.packageName)))
        c.getSystemService(NotificationManager::class.java).notify(id,b.build())
    }
    fun setLive(c:Context,enabled:Boolean) {
        prefs(c).edit().putBoolean("live_enabled",enabled).apply()
        if(enabled)enableLive(c)else stopLive(c)
    }
    fun enableLive(c:Context) {
        if(!prefs(c).getBoolean("live_enabled",true))return
        val session=load(c)?.let{runCatching{JSONObject(it)}.getOrNull()}?:return
        
        if(Build.VERSION.SDK_INT>=33&&c.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS)!=PackageManager.PERMISSION_GRANTED)return
        // Android requires an explicit visible activity for starting a data-sync service.
        if(!visible)return
        if(!liveRequested.compareAndSet(false,true))return
        val app=c.applicationContext
        val intent=Intent(app,SijilLiveSync::class.java)
        runCatching{if(Build.VERSION.SDK_INT>=26)app.startForegroundService(intent)else app.startService(intent)}
            .onFailure{liveEnded()}
    }
    fun poll(c:Context) {
        if(visible||!polling.compareAndSet(false,true))return
        try { pollOnce(c) } finally { polling.set(false) }
    }
    private fun pollOnce(c:Context) {
        if(visible)return
        val initial=load(c)?:return
        val s=JSONObject(initial)
        
        val base=s.optString("url");if(!base.startsWith("https://")||s.optString("key").isEmpty())return
        fun call(q:JSONObject):JSONObject {
            val conn=URL("$base/functions/v1/sijil").openConnection() as HttpURLConnection
            try {
                conn.requestMethod="POST";conn.connectTimeout=8000;conn.readTimeout=18000;conn.instanceFollowRedirects=false
                conn.setRequestProperty("Content-Type","application/json");conn.setRequestProperty("apikey",s.getString("key"))
                conn.doOutput=true;conn.outputStream.use{it.write(q.toString().toByteArray(Charsets.UTF_8))}
                check(conn.responseCode==200);return JSONObject(conn.inputStream.bufferedReader().use{it.readText()})
            }finally{conn.disconnect()}
        }
        fun read():JSONObject = call(JSONObject(s.getJSONObject("auth").toString()).put("action","comm").put("project",s.optString("project")).put("args",JSONObject().put("summary",true)))
        var result=read()
        if(result.optString("error").startsWith("انتهت الجلسة")&&!visible&&load(c)==initial){
            val refresh=s.optString("refreshToken")
            if(refresh.isEmpty())return
            val login=call(JSONObject().put("action","renew").put("username",s.getJSONObject("auth").optString("username")).put("refreshToken",refresh))
            if(!login.has("token")){
                if(login.optString("error").startsWith("انتهت الجلسة")&&load(c)==initial)clear(c)
                return
            }
            synchronized(this) {
                if(load(c)!=initial)return
                s.put("refreshToken",login.getString("refreshToken"));login.remove("refreshToken")
                s.put("auth",login);save(c,s.toString())
            }
            if(visible)return
            result=read()
        }
        if(!visible&&load(c)==s.toString()&&!result.has("error"))observeInbox(c,result)
    }
}
class SijilSyncJob:JobService(){
    @Volatile private var thread:Thread?=null
    override fun onStartJob(params:JobParameters):Boolean{
        thread=Thread{try{SijilRuntime.poll(this)}catch(_:Exception){}finally{jobFinished(params,false)}}.also{it.start()}
        return true
    }
    override fun onStopJob(params:JobParameters):Boolean{thread?.interrupt();return true}
}

// The worker explicitly starts live sync from More. Android displays a quiet
// ongoing notification and can stop the service due to its data-sync limits.
class SijilLiveSync:Service(){
    private val executor=Executors.newSingleThreadScheduledExecutor()
    private val client=OkHttpClient.Builder().pingInterval(25,TimeUnit.SECONDS).build()
    @Volatile private var socket:WebSocket?=null
    @Volatile private var token=""
    @Volatile private var started=false
    private var ref=0
    private val syncChannel="sijil_live_sync"
    override fun onBind(intent:Intent?)=null
    override fun onStartCommand(intent:Intent?,flags:Int,startId:Int):Int {
        if(intent?.action=="stop"){SijilRuntime.setLive(this,false);stopSelf();return START_NOT_STICKY}
        val nm=getSystemService(NotificationManager::class.java)
        if(Build.VERSION.SDK_INT>=26)nm.createNotificationChannel(NotificationChannel(syncChannel,"متابعة تحديثات سجل",NotificationManager.IMPORTANCE_LOW))
        val stop=PendingIntent.getService(this,1,Intent(this,SijilLiveSync::class.java).setAction("stop"),PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
        val b=if(Build.VERSION.SDK_INT>=26)Notification.Builder(this,syncChannel)else Notification.Builder(this)
        b.setSmallIcon(SijilRuntime.statusIcon(this)).setContentTitle("متابعة تحديثات حسابك").setContentText("سجل يتابع التغييرات عبر الإنترنت")
            .setOngoing(true).setVisibility(Notification.VISIBILITY_PRIVATE).addAction(Notification.Action.Builder(android.R.drawable.ic_menu_close_clear_cancel,"إيقاف",stop).build())
        try { startForeground(8002,b.build());SijilRuntime.liveStarted() }
        catch(_:Exception){SijilRuntime.liveEnded();stopSelf();return START_NOT_STICKY}
        if(!started){
            started=true
            executor.scheduleWithFixedDelay({runCatching{tick()}},0,12,TimeUnit.SECONDS)
            executor.scheduleWithFixedDelay({runCatching{send(socket,"phoenix","heartbeat",JSONObject())}},25,25,TimeUnit.SECONDS)
        }
        return START_NOT_STICKY
    }
    private fun send(ws:WebSocket?,topic:String,event:String,payload:JSONObject){
        if(ws!=null)synchronized(this){ws.send(JSONObject().put("topic",topic).put("event",event).put("payload",payload).put("ref",(++ref).toString()).toString())}
    }
    private fun tick(){
        val saved=SijilRuntime.load(this)?.let{JSONObject(it)}
        if(saved==null||!SijilRuntime.liveEnabled(this)){stopSelf();return}
        if(SijilRuntime.visible){socket?.cancel();socket=null;return}
        SijilRuntime.poll(this)
        val current=SijilRuntime.load(this)?.let{JSONObject(it)}?:return
        val auth=current.getJSONObject("auth")
        val access=auth.optString("token")
        if(socket!=null&&access==token)return
        socket?.cancel();socket=null;token=access
        val base=current.optString("url")
        if(!base.startsWith("https://")||access.isEmpty())return
        val u=Uri.parse(base).buildUpon().scheme("wss").path("/realtime/v1/websocket").clearQuery()
            .appendQueryParameter("apikey",current.optString("key")).appendQueryParameter("vsn","1.0.0").build()
        val request=Request.Builder().url(u.toString()).build()
        socket=client.newWebSocket(request,object:WebSocketListener(){
            override fun onOpen(webSocket:WebSocket,response:Response){
                val changes=org.json.JSONArray().put(JSONObject().put("event","*").put("schema","public").put("table","sijil_changes"))
                val config=JSONObject().put("broadcast",JSONObject().put("ack",false).put("self",false)).put("presence",JSONObject().put("key","")).put("postgres_changes",changes)
                send(webSocket,"realtime:sijil","phx_join",JSONObject().put("config",config).put("access_token",access))
            }
            override fun onMessage(webSocket:WebSocket,text:String){
                val m=runCatching{JSONObject(text)}.getOrNull()?:return
                when(m.optString("event")){
                    "postgres_changes"->runCatching{executor.execute{runCatching{SijilRuntime.poll(this@SijilLiveSync)}}}
                    "phx_error","phx_close"->close(webSocket)
                    else->if(m.optJSONObject("payload")?.optString("status")=="error")close(webSocket)
                }
            }
            private fun close(ws:WebSocket){if(socket===ws)socket=null;ws.cancel()}
            override fun onFailure(webSocket:WebSocket,t:Throwable,response:Response?){close(webSocket)}
            override fun onClosed(webSocket:WebSocket,code:Int,reason:String){close(webSocket)}
        })
    }
    override fun onTimeout(startId:Int,fgsType:Int){stopForeground(STOP_FOREGROUND_REMOVE);stopSelf()}
    override fun onDestroy(){SijilRuntime.liveEnded();socket?.cancel();socket=null;executor.shutdownNow();client.dispatcher.executorService.shutdown();client.connectionPool.evictAll();super.onDestroy()}
}

internal class SijilEffects(private val c:Context){
    private val pool=SoundPool.Builder().setMaxStreams(3).setAudioAttributes(AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_ASSISTANCE_SONIFICATION).build()).build()
    private val ids=mutableMapOf<String,Int>()
    private val loaded=mutableSetOf<Int>()
    private var last=0L
    private var touchStream=0
    private var released=false
    init{
        pool.setOnLoadCompleteListener{_,id,status->if(status==0&&!released)loaded.add(id)}
        for(n in listOf("touch","payment_success","payment_failed","subscriber_added","notification")){
            val res=c.resources.getIdentifier(n,"raw",c.packageName);if(res!=0)ids[n]=pool.load(c,res,1)
        }
    }
    fun play(n:String){
        val now=android.os.SystemClock.elapsedRealtime()
        if(released)return
        if(n=="touch"&&(!SijilRuntime.visible||now-last<85))return
        if(n=="touch")last=now
        val id=ids[n]?:return
        if(loaded.contains(id)) {
            if(n=="touch"&&touchStream!=0)pool.stop(touchStream)
            val stream=pool.play(id,1f,1f,0,0,1f)
            if(n=="touch")touchStream=stream
        }
    }
    fun stopTouch(){if(!released&&touchStream!=0){pool.stop(touchStream);touchStream=0}}
    fun release(){if(!released){released=true;pool.setOnLoadCompleteListener(null);pool.release()}}
}

// APKs are exposed only to Android's package installer through a temporary read grant.
class SijilUpdateProvider:ContentProvider(){
    override fun onCreate()=true
    private fun file(uri:Uri):File{
        if(uri.path!="/update.apk")throw FileNotFoundException()
        return File(context!!.cacheDir,"sijil-update.apk")
    }
    override fun getType(uri:Uri)="application/vnd.android.package-archive"
    override fun insert(uri:Uri,v:ContentValues?)=null
    override fun update(uri:Uri,v:ContentValues?,s:String?,a:Array<String>?)=0
    override fun delete(uri:Uri,s:String?,a:Array<String>?)=0
    override fun query(uri:Uri,p:Array<String>?,s:String?,a:Array<String>?,o:String?):MatrixCursor=MatrixCursor(arrayOf(OpenableColumns.DISPLAY_NAME,OpenableColumns.SIZE)).apply{addRow(arrayOf("sijil-update.apk",file(uri).length()))}
    override fun openFile(uri:Uri,mode:String):ParcelFileDescriptor{
        if(mode!="r")throw FileNotFoundException()
        return ParcelFileDescriptor.open(file(uri),ParcelFileDescriptor.MODE_READ_ONLY)
    }
}
internal object SijilUpdater {
    @Synchronized fun download(c:Context,link:String,expected:String,target:Long,expectedBytes:Long,progress:(String,Long,Long)->Unit):File{
        require(link.startsWith("https://github.com/rad03i2/abo_huseen/releases/download/"))
        val file=File(c.cacheDir,"sijil-update.apk")
        val tmp=File(c.cacheDir,"sijil-update.partial.apk")
        try {
            val connection=URL(link).openConnection() as HttpURLConnection
            connection.connectTimeout=15000;connection.readTimeout=30000
            val digest=MessageDigest.getInstance("SHA-256")
            try{
                require(connection.responseCode==200)
                require(expectedBytes in 1L..(200L*1024*1024))
                require(connection.url.protocol=="https" && (connection.url.host=="github.com"||connection.url.host.endsWith(".githubusercontent.com")))
                connection.inputStream.use{input->tmp.outputStream().use{output->
                    val buf=ByteArray(32768);var total=0L;var last=0L
                    progress("download",0,expectedBytes)
                    while(true){val n=input.read(buf);if(n<0)break;total+=n;require(total<=expectedBytes);digest.update(buf,0,n);output.write(buf,0,n)
                        val now=android.os.SystemClock.elapsedRealtime()
                        if(now-last>=180||total==expectedBytes){progress("download",total,expectedBytes);last=now}
                    }
                    require(total==expectedBytes)
                }}
            }finally{connection.disconnect()}
            progress("verify",expectedBytes,expectedBytes)
            val actual=digest.digest().joinToString(""){"%02x".format(it)}
            require(expected.removePrefix("sha256:").lowercase()==actual)
            @Suppress("DEPRECATION") val flag=if(Build.VERSION.SDK_INT>=28)PackageManager.GET_SIGNING_CERTIFICATES else PackageManager.GET_SIGNATURES
            val pm=c.packageManager
            @Suppress("DEPRECATION") val apk=pm.getPackageArchiveInfo(tmp.path,flag)?:error("apk")
            @Suppress("DEPRECATION") val current=pm.getPackageInfo(c.packageName,flag)
            require(apk.packageName==c.packageName)
            @Suppress("DEPRECATION") val newer=if(Build.VERSION.SDK_INT>=28)apk.longVersionCode>current.longVersionCode else apk.versionCode>current.versionCode
            require(newer)
            @Suppress("DEPRECATION") val targetCode=if(Build.VERSION.SDK_INT>=28)apk.longVersionCode else apk.versionCode.toLong()
            require(targetCode==target)
            @Suppress("DEPRECATION") val nextSigners=if(Build.VERSION.SDK_INT>=28) apk.signingInfo?.apkContentsSigners?.toSet() else apk.signatures?.toSet()
            @Suppress("DEPRECATION") val currentSigners=if(Build.VERSION.SDK_INT>=28) current.signingInfo?.apkContentsSigners?.toSet() else current.signatures?.toSet()
            require(!nextSigners.isNullOrEmpty()&&nextSigners==currentSigners)
            if(file.exists())file.delete();require(tmp.renameTo(file));return file
        }finally{tmp.delete()}
    }
}
