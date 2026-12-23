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
import org.json.JSONObject
import java.io.File
import java.io.FileNotFoundException
import java.net.HttpURLConnection
import java.net.URL
import java.security.KeyStore
import java.security.MessageDigest
import java.util.concurrent.Executors
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

internal object SijilRuntime {
    fun statusIcon(c:Context):Int = c.resources.getIdentifier("sijil_notification","drawable",c.packageName).takeIf { it != 0 } ?: android.R.drawable.ic_dialog_info
    private const val legacyChannel = "sijil_updates_v2"
    private const val updatesChannel = "sijil_updates_v3"
    private const val alias = "sijil_session_v2"
    @Volatile var visible = false
    // Keystore, durable preference writes and JSON observation never run on
    // Flutter's UI thread. A single queue preserves vault operation ordering.
    val io = Executors.newSingleThreadExecutor()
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
        if (old != name) {
            editor.remove("binding").remove("registered").remove("registered_v8").remove("delivered").remove("observed")
            prefs(c).all.keys.filter { it.startsWith("inbox_seen_") }.forEach { editor.remove(it) }
            runCatching { c.getSystemService(NotificationManager::class.java)?.cancelAll() }
        }
        check(editor.commit())
        runCatching { SijilPush.schedule(c) }
    }
    @Synchronized fun clear(c:Context) {
        prefs(c).edit().clear().commit()
        runCatching{KeyStore.getInstance("AndroidKeyStore").apply{load(null)}.deleteEntry(alias)}
        runCatching { c.getSystemService(JobScheduler::class.java)?.cancel(SijilPush.job) }
        runCatching{c.getSystemService(JobScheduler::class.java)?.cancel(8001)}
        runCatching{c.getSystemService(NotificationManager::class.java)?.cancelAll()}
    }
    private fun tone(c: Context) = Uri.parse("android.resource://${c.packageName}/raw/notification")

    fun channel(c: Context): String {
        if (Build.VERSION.SDK_INT < 26) return updatesChannel
        val manager = checkNotNull(c.getSystemService(NotificationManager::class.java))
        if (manager.getNotificationChannel(updatesChannel) != null) return updatesChannel
        val old = manager.getNotificationChannel(legacyChannel)
        if (old != null && (old.importance < NotificationManager.IMPORTANCE_DEFAULT ||
                !migrateSound(c.packageName, old.sound?.toString()))) return legacyChannel

        // Android freezes the sound URI when the channel is created. Keep the old
        // channel intact, and use the resource name across future APK upgrades.
        val importance = old?.importance ?: NotificationManager.IMPORTANCE_HIGH
        manager.createNotificationChannel(NotificationChannel(updatesChannel, "تنبيهات سِجلّ", importance).apply {
            description = "اليوميات والدفعات وتغييرات الحساب ورسائل المجموعة"
            vibrationPattern = old?.vibrationPattern ?: longArrayOf(0, 200, 100, 220)
            enableVibration(old?.shouldVibrate() ?: true)
            setSound(tone(c), AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_NOTIFICATION).build())
            lockscreenVisibility = old?.lockscreenVisibility ?: Notification.VISIBILITY_PRIVATE
            if (old != null) {
                setShowBadge(old.canShowBadge())
                enableLights(old.shouldShowLights())
                lightColor = old.lightColor
            }
        })
        return updatesChannel
    }

    // Use the real channel, not SoundPool, so Android's mute and DND settings apply.
    @Synchronized fun testNotification(c: Context): String {
        if (!SijilPush.enabled(c)) return "disabled"
        val manager = checkNotNull(c.getSystemService(NotificationManager::class.java))
        val silent = if (Build.VERSION.SDK_INT >= 26) {
            val current = checkNotNull(manager.getNotificationChannel(channel(c)))
            if (current.importance == NotificationManager.IMPORTANCE_NONE) return "blocked"
            current.sound == null || current.importance < NotificationManager.IMPORTANCE_DEFAULT
        } else false
        // The real inbox uses IDs starting at 10000.
        if (!notify(c, "اختبار صوت سِجلّ", "تنبيه تجريبي على هذا الهاتف فقط", 8004)) return "blocked"
        return if (silent) "silent" else "sent"
    }

    fun notificationSettings(c: Context): Intent {
        val settings = android.provider.Settings.ACTION_APPLICATION_DETAILS_SETTINGS
        if (Build.VERSION.SDK_INT < 26) return Intent(settings, Uri.parse("package:${c.packageName}"))
        val enabled = c.getSystemService(NotificationManager::class.java)?.areNotificationsEnabled() == true
        val intent = if (enabled) {
            Intent(android.provider.Settings.ACTION_CHANNEL_NOTIFICATION_SETTINGS)
                .putExtra(android.provider.Settings.EXTRA_CHANNEL_ID, channel(c))
        } else Intent(android.provider.Settings.ACTION_APP_NOTIFICATION_SETTINGS)
        return intent.putExtra(android.provider.Settings.EXTRA_APP_PACKAGE, c.packageName)
    }

    fun notify(c: Context, title: String, body: String, id: Int, update: Boolean = false): Boolean {
        if (Build.VERSION.SDK_INT >= 33 &&
            c.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED) return false
        val manager = c.getSystemService(NotificationManager::class.java) ?: return false
        val channelId = channel(c)
        if (Build.VERSION.SDK_INT >= 26 &&
            manager.getNotificationChannel(channelId)?.importance == NotificationManager.IMPORTANCE_NONE) return false
        val launch = c.packageManager.getLaunchIntentForPackage(c.packageName) ?: return false
        val pending = PendingIntent.getActivity(c, 0, launch, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
        val b = if (Build.VERSION.SDK_INT >= 26) Notification.Builder(c, channelId) else Notification.Builder(c)
        b.setSmallIcon(statusIcon(c)).setContentTitle(title).setContentText(body)
            .setStyle(Notification.BigTextStyle().bigText(body)).setOnlyAlertOnce(update)
            .setContentIntent(pending).setAutoCancel(true).setVisibility(Notification.VISIBILITY_PRIVATE)
            .setPriority(Notification.PRIORITY_HIGH)
        if (Build.VERSION.SDK_INT < 26 && !update) b.setSound(tone(c))
        manager.notify(id, b.build())
        return true
    }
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
