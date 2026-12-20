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
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

internal object SijilRuntime {
    const val jobId = 8001
    private const val channel = "sijil_updates_v2"
    private const val alias = "sijil_session_v2"
    @Volatile var visible = false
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
        val old=load(c)?.let{runCatching{JSONObject(it).getJSONObject("credentials").optString("username")}.getOrNull()}
        val next=JSONObject(text)
        val name=next.getJSONObject("credentials").optString("username")
        val cipher=Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.ENCRYPT_MODE,key())
        val stored=Base64.encodeToString(cipher.iv,Base64.NO_WRAP)+":"+Base64.encodeToString(cipher.doFinal(text.toByteArray(Charsets.UTF_8)),Base64.NO_WRAP)
        val editor=prefs(c).edit().putString("session",stored)
        if(old!=name)editor.remove("observed")
        check(editor.commit())
        if(!next.optBoolean("manager"))schedule(c)
    }
    @Synchronized fun clear(c:Context) {
        prefs(c).edit().clear().commit()
        runCatching{KeyStore.getInstance("AndroidKeyStore").apply{load(null)}.deleteEntry(alias)}
        c.getSystemService(JobScheduler::class.java).cancel(jobId)
        c.getSystemService(NotificationManager::class.java).cancelAll()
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
        val value=JSONObject().put("name",profile.toString()).put("balance",w.optLong("balance"))
            .put("latest",newest?.optString("id")?:"").put("latestVersion",newest?.optLong("version")?:0)
            .put("requests",data.optJSONArray("requests")?:org.json.JSONArray()).put("events",events).toString()
        val signature=MessageDigest.getInstance("SHA-256").digest(value.toByteArray(Charsets.UTF_8)).joinToString(""){"%02x".format(it)}
        val old=prefs(c).getString("observed",null)?.let{runCatching{JSONObject(it)}.getOrNull()}
        if(old!=null&&old.optString("project")==project&&version<old.optLong("version"))return
        prefs(c).edit().putString("observed",JSONObject().put("signature",signature).put("project",project).put("version",version).toString()).apply()
        if(old==null||old.optString("project")!=project||old.optString("signature")==signature)return
        if(version<=old.optLong("version"))return
        val title=when(newest?.optString("kind")){
            "payment"-> if(newest!!.optLong("version")>old.optLong("version"))"وصلتك دفعة جديدة" else "تم تحديث حسابك"
            "attendance"-> if(newest!!.optLong("version")>old.optLong("version"))"تم تسجيل أو تحديث يوميتك" else "تم تحديث حسابك"
            else->"تم تحديث حسابك"
        }
        // Lock-screen text omits wages and other personal details.
        notify(c,title,"افتح تطبيق سجل للاطلاع على تفاصيل حسابك",version.toInt())
    }
    private fun notify(c:Context,title:String,body:String,id:Int) {
        if(Build.VERSION.SDK_INT>=33&&c.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS)!=PackageManager.PERMISSION_GRANTED)return
        channel(c)
        val launch=c.packageManager.getLaunchIntentForPackage(c.packageName)?:return
        val pending=PendingIntent.getActivity(c,0,launch,PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
        val b=if(Build.VERSION.SDK_INT>=26)Notification.Builder(c,channel)else Notification.Builder(c)
        b.setSmallIcon(c.applicationInfo.icon).setContentTitle(title).setContentText(body).setStyle(Notification.BigTextStyle().bigText(body))
            .setContentIntent(pending).setAutoCancel(true).setVisibility(Notification.VISIBILITY_PRIVATE).setPriority(Notification.PRIORITY_HIGH)
        if(Build.VERSION.SDK_INT<26) b.setSound(Uri.parse("android.resource://${c.packageName}/"+c.resources.getIdentifier("notification","raw",c.packageName)))
        c.getSystemService(NotificationManager::class.java).notify(id,b.build())
    }
    fun poll(c:Context) {
        if(visible)return
        val initial=load(c)?:return
        val s=JSONObject(initial)
        if(s.optBoolean("manager"))return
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
        val zone=TimeZone.getTimeZone("Asia/Baghdad")
        val format=SimpleDateFormat("yyyy-MM-dd",Locale.US).apply{timeZone=zone}
        val cal=Calendar.getInstance(zone)
        val now=format.format(cal.time)
        cal.set(Calendar.DAY_OF_MONTH,1);cal.add(Calendar.MONTH,-11)
        val start=format.format(cal.time)
        fun read():JSONObject = call(JSONObject(s.getJSONObject("auth").toString()).put("action","read").put("project",s.optString("project")).put("from",start).put("to",now))
        var result=read()
        if(result.optString("error").startsWith("انتهت الجلسة")&&!visible&&load(c)==initial){
            val login=call(JSONObject().put("action","login").put("role","worker").put("args",s.getJSONObject("credentials")))
            if(!login.has("token"))return // Revoked accounts never receive new data.
            if(visible||load(c)!=initial)return
            s.put("auth",login);save(c,s.toString());result=read()
        }
        if(!visible&&load(c)==s.toString()&&!result.has("error"))observe(c,result)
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

internal class SijilEffects(private val c:Context){
    private val pool=SoundPool.Builder().setMaxStreams(3).setAudioAttributes(AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_ASSISTANCE_SONIFICATION).build()).build()
    private val ids=mutableMapOf<String,Int>()
    private val loaded=mutableSetOf<Int>()
    private var last=0L
    init{
        pool.setOnLoadCompleteListener{_,id,status->if(status==0)loaded.add(id)}
        for(n in listOf("touch","payment_success","payment_failed","subscriber_added","notification")){
            val res=c.resources.getIdentifier(n,"raw",c.packageName);if(res!=0)ids[n]=pool.load(c,res,1)
        }
    }
    fun play(n:String){
        val now=android.os.SystemClock.elapsedRealtime()
        if(n=="touch"&&now-last<65)return
        if(n=="touch")last=now
        val id=ids[n]?:return
        if(loaded.contains(id))pool.play(id,1f,1f,0,0,1f)
    }
    fun release(){pool.release()}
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
    fun download(c:Context,link:String,expected:String):File{
        require(link.startsWith("https://github.com/rad03i2/abo_huseen/releases/download/"))
        val file=File(c.cacheDir,"sijil-update.apk")
        val tmp=File(c.cacheDir,"sijil-update.partial.apk")
        try {
            val connection=URL(link).openConnection() as HttpURLConnection
            connection.connectTimeout=15000;connection.readTimeout=30000
            val digest=MessageDigest.getInstance("SHA-256")
            try{
                require(connection.responseCode==200)
                require(connection.url.protocol=="https" && (connection.url.host=="github.com"||connection.url.host.endsWith(".githubusercontent.com")))
                connection.inputStream.use{input->tmp.outputStream().use{output->
                    val buf=ByteArray(32768);var total=0L
                    while(true){val n=input.read(buf);if(n<0)break;total+=n;require(total<200L*1024*1024);digest.update(buf,0,n);output.write(buf,0,n)}
                }}
            }finally{connection.disconnect()}
            val actual=digest.digest().joinToString(""){"%02x".format(it)}
            require(expected.removePrefix("sha256:").lowercase()==actual)
            @Suppress("DEPRECATION") val flag=if(Build.VERSION.SDK_INT>=28)PackageManager.GET_SIGNING_CERTIFICATES else PackageManager.GET_SIGNATURES
            val pm=c.packageManager
            @Suppress("DEPRECATION") val apk=pm.getPackageArchiveInfo(tmp.path,flag)?:error("apk")
            @Suppress("DEPRECATION") val current=pm.getPackageInfo(c.packageName,flag)
            require(apk.packageName==c.packageName)
            @Suppress("DEPRECATION") val newer=if(Build.VERSION.SDK_INT>=28)apk.longVersionCode>current.longVersionCode else apk.versionCode>current.versionCode
            require(newer)
            @Suppress("DEPRECATION") val sig=if(Build.VERSION.SDK_INT>=28) apk.signingInfo?.apkContentsSigners?.toSet()==current.signingInfo?.apkContentsSigners?.toSet() else apk.signatures?.toSet()==current.signatures?.toSet()
            require(sig)
            if(file.exists())file.delete();require(tmp.renameTo(file));return file
        }finally{tmp.delete()}
    }
}
