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
import java.security.KeyStore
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
    @Synchronized fun workKey() = key("sijil_offline_v1")
    private fun key(alias: String = SijilRuntime.alias): SecretKey {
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
    // Only used to invalidate a device association, never to authenticate.
    // A fresh login for the same username has a different Supabase session.
    private fun identity(text:String):Pair<String,String> {
        val auth=JSONObject(text).getJSONObject("auth")
        val sid=runCatching {
            val payload=auth.getString("token").split('.')[1]
            JSONObject(String(Base64.decode(payload,Base64.URL_SAFE or Base64.NO_WRAP),Charsets.UTF_8)).getString("session_id")
        }.getOrDefault("")
        return auth.getString("username") to sid
    }
    @Synchronized fun save(c:Context, text:String) {
        val old=load(c)?.let{runCatching{identity(it)}.getOrNull()}
        val name=identity(text)
        val cipher=Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.ENCRYPT_MODE,key())
        val stored=Base64.encodeToString(cipher.iv,Base64.NO_WRAP)+":"+Base64.encodeToString(cipher.doFinal(text.toByteArray(Charsets.UTF_8)),Base64.NO_WRAP)
        val editor=prefs(c).edit().putString("session",stored)
        if (old != name) {
            editor.remove("registered_v9").remove("last_data_push").remove("last_call_post").remove("last_room_sync")
            editor.remove("ring_meeting").remove("ring_session").remove("answered").remove("binding").remove("registered").remove("registered_v8").remove("delivered").remove("observed")
            prefs(c).all.keys.filter { it.startsWith("inbox_seen_")||it.startsWith("room_tap_") }.forEach { editor.remove(it) }
            runCatching { c.getSystemService(NotificationManager::class.java)?.cancelAll() }
        }
        check(editor.commit())
        runCatching { SijilPush.schedule(c) }
    }
    @Synchronized fun clear(c:Context) {
        LocalWork.cancel(c)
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
        if (context!!.packageName=="iq.sijil.manager" && uri.path in listOf("/sijil-worker.apk","/sijil-manager.apk")) {
            val name=uri.lastPathSegment!!
            return File(context!!.cacheDir,"outgoing-$name/$name")
        }
        if(uri.path!="/update.apk")throw FileNotFoundException()
        return File(context!!.cacheDir,"sijil-update.apk")
    }
    override fun getType(uri:Uri)="application/vnd.android.package-archive"
    override fun insert(uri:Uri,v:ContentValues?)=null
    override fun update(uri:Uri,v:ContentValues?,s:String?,a:Array<String>?)=0
    override fun delete(uri:Uri,s:String?,a:Array<String>?)=0
    override fun query(uri:Uri,p:Array<String>?,s:String?,a:Array<String>?,o:String?):MatrixCursor=MatrixCursor(arrayOf(OpenableColumns.DISPLAY_NAME,OpenableColumns.SIZE)).apply{addRow(arrayOf(file(uri).name,file(uri).length()))}
    override fun openFile(uri:Uri,mode:String):ParcelFileDescriptor{
        if(mode!="r")throw FileNotFoundException()
        return ParcelFileDescriptor.open(file(uri),ParcelFileDescriptor.MODE_READ_ONLY)
    }
}
