package iq.sijil.common

import android.app.*
import android.content.Context
import android.media.*
import android.net.Uri
import android.os.Build

internal object RoomSound {
    val events=setOf("message","sent","mention","in_chat","reaction","leave","join","ended","incoming_call")
    private var player:MediaPlayer?=null
    @Volatile var recording=false
    fun prefs(c:Context)=c.getSharedPreferences("sijil_private",0)
    fun profile(c:Context)=prefs(c).getString("room_sound","current")?:"current"
    fun uri(c:Context,event:String)=Uri.parse("android.resource://${c.packageName}/raw/sijil_$event")
    @Synchronized fun stop(){runCatching{player?.release()};player=null}
    fun canSpeak(c:Context)=prefs(c).getBoolean("announce_join",true) && profile(c)!="off" &&
        c.getSystemService(AudioManager::class.java)?.ringerMode==AudioManager.RINGER_MODE_NORMAL &&
        c.getSystemService(NotificationManager::class.java)?.currentInterruptionFilter==NotificationManager.INTERRUPTION_FILTER_ALL
    @Synchronized fun play(c:Context,event:String,preview:Boolean=false){
        if(event=="stop"){stop();return}
        val profile=profile(c)
        val meeting=event=="join" || event=="leave" || event=="ended"
        if((!SijilRuntime.visible && !meeting) || recording || event !in events ||
          (!preview && (profile=="off"||CallAlerts.busy&&!meeting||prefs(c).contains("ring_meeting"))))return
        val mgr=c.getSystemService(NotificationManager::class.java)?:return
        if(c.getSystemService(AudioManager::class.java)?.ringerMode!=AudioManager.RINGER_MODE_NORMAL ||
           mgr.currentInterruptionFilter!=NotificationManager.INTERRUPTION_FILTER_ALL)return
        if(!preview&&!meeting&&profile=="current"){
            if(event=="reaction"||event=="sent")ReactionPop.play(event=="sent")
            return
        }
        stop()
        runCatching {
            val tone=if(event=="ended")"leave" else event
            val id=c.resources.getIdentifier("sijil_$tone","raw",c.packageName)
            if(id==0)return
            val p=MediaPlayer()
            player=p
            p.setAudioAttributes(AudioAttributes.Builder().setUsage(if(meeting && !preview)AudioAttributes.USAGE_VOICE_COMMUNICATION else AudioAttributes.USAGE_ASSISTANCE_SONIFICATION).build())
            c.resources.openRawResourceFd(id).use {p.setDataSource(it.fileDescriptor,it.startOffset,it.length)}
            val gain=if(!preview && profile=="soft")0.25f else 1f
            p.setVolume(gain,gain)
            p.setOnPreparedListener{if(player===it && (SijilRuntime.visible||meeting)) {
                if(event=="ended")runCatching{it.playbackParams=PlaybackParams().setSpeed(0.64f).setPitch(0.68f)}
                runCatching { it.start() }.onFailure { if (player===p) stop() }
            }}
            p.setOnCompletionListener{if(player===it)stop()}
            p.setOnErrorListener{m,_,_->if(player===m)stop();true}
            p.prepareAsync()
        }.onFailure{stop()}
    }
    fun channel(c:Context,event:String):String{
        val id="sijil_room_"+event+(if(profile(c)=="pack")"_pack_1" else "_1")
        if(Build.VERSION.SDK_INT<26)return id
        val nm=c.getSystemService(NotificationManager::class.java)?:return id
        val original=nm.getNotificationChannel(SijilRuntime.channel(c))
        if(original!=null && (original.importance<NotificationManager.IMPORTANCE_DEFAULT||original.sound==null))return original.id
        if(nm.getNotificationChannel(id)==null){
            val tone=if(profile(c)=="pack")uri(c,event) else original?.sound
            nm.createNotificationChannel(NotificationChannel(id,if(event=="mention")"الإشارات" else "رسائل المجموعة",NotificationManager.IMPORTANCE_HIGH).apply{
                setSound(tone,AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_NOTIFICATION).build())
                lockscreenVisibility=Notification.VISIBILITY_PRIVATE
            })
        }
        return id
    }
    // Only an opaque single-use capability goes through the exported launcher.
    fun take(c:Context,nonce:String,user:String):Map<String,Any>?{
        if(nonce.length!=36 || CallAlerts.busy)return null
        val p=prefs(c)
        val token="room_tap_"+nonce
        val route=p.getString(token,null)?:return null
        p.edit().remove(token).apply()
        val session=org.json.JSONObject(SijilRuntime.load(c)?:return null)
        if(session.getJSONObject("auth").optString("username")!=user)return null
        val parts=route.split(':')
        if(parts.size!=4 || System.currentTimeMillis()-parts[3].toLong() !in 0L..86400000L)return null
        return mapOf("direct" to parts[1].removePrefix("dm-").takeIf{parts[1].startsWith("dm-")}.orEmpty(),"project" to parts[0],"staff" to (parts[1]=="true"),"seq" to parts[2].toLong())
    }
    @Synchronized fun chat(c:Context,id:Int,detail:Details):Boolean{
        val p=prefs(c)
        val key=detail.room
        val now=System.currentTimeMillis()
        val mention=detail.title.endsWith("أشار إليك")
        val same=CallAlerts.room==key && SijilRuntime.visible
        val mode=p.getString("notices_$key","all")
        if(mode=="mute" || mode=="mention"&&!mention || now<p.getLong("until_$key",0))return true
        if(p.getBoolean("night_$key",false)&&java.util.Calendar.getInstance().get(java.util.Calendar.HOUR_OF_DAY) !in 7..21)return true
        val silent=profile(c)=="off" || now-p.getLong("last_$key",0)<2000 || recording || CallAlerts.busy || p.contains("ring_meeting")
        if(!silent)p.edit().putLong("last_$key",now).apply()
        if(same){
            if(Build.VERSION.SDK_INT>=26){
                val nm=c.getSystemService(NotificationManager::class.java)?:return true
                val ch=nm.getNotificationChannel(channel(c,if(mention)"mention" else "message"))
                if(ch==null||ch.importance<3||ch.sound==null)return true
            }
            if(!silent)play(c,if(mention)"mention" else "in_chat")
            return true
        }
        val mgr=c.getSystemService(NotificationManager::class.java)?:return false
        val channel=channel(c,if(mention)"mention" else "message")
        if(Build.VERSION.SDK_INT>=26&&mgr.getNotificationChannel(channel)?.importance==0)return true
        val launch=c.packageManager.getLaunchIntentForPackage(c.packageName)?:return false
        val nonce=java.util.UUID.randomUUID().toString()
        val editor=p.edit()
        p.all.entries.filter{it.key.startsWith("room_tap_")}.sortedBy{it.value.toString().substringAfterLast(':')}.dropLast(31)
            .forEach{editor.remove(it.key)}
        editor.putString("room_tap_"+nonce,"$key:${detail.message}:$now").apply()
        launch.putExtra("sijilRoom",nonce)
        launch.addFlags(android.content.Intent.FLAG_ACTIVITY_SINGLE_TOP or android.content.Intent.FLAG_ACTIVITY_CLEAR_TOP)
        val pending=PendingIntent.getActivity(c,id,launch,PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
        val b=if(Build.VERSION.SDK_INT>=26)Notification.Builder(c,channel) else Notification.Builder(c)
        val private= !p.getBoolean("preview_$key",false)||CallAlerts.isPrivate(c)
        val title=if(private)"رسالة في سِجلّ" else detail.title
        val body=if(key.contains(":dm-"))"افتح المحادثة الخاصة للاطلاع عليها" else if(private)"افتح المجموعة للاطلاع عليها" else detail.body
        b.setSmallIcon(SijilRuntime.statusIcon(c)).setContentIntent(pending).setCategory(Notification.CATEGORY_MESSAGE)
            .setContentTitle(title).setContentText(body).setAutoCancel(true).setVisibility(Notification.VISIBILITY_PRIVATE)
        if(!private && Build.VERSION.SDK_INT>=24)b.setStyle(Notification.MessagingStyle("أنت").addMessage(body,now,title))
        if(silent && Build.VERSION.SDK_INT>=26)b.setGroup("room-$id").setGroupAlertBehavior(Notification.GROUP_ALERT_SUMMARY)
        if(!silent && Build.VERSION.SDK_INT<26)b.setSound(if(profile(c)=="pack")uri(c,"message") else RingtoneManager.getDefaultUri(2))
        mgr.notify(id,b.build())
        return true
    }
}
