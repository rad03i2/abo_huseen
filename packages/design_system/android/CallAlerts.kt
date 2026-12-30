package iq.sijil.common

import android.app.*
import android.content.*
import android.graphics.Color
import android.media.AudioAttributes
import android.media.RingtoneManager
import android.os.*
import android.view.*
import android.widget.*
import org.json.JSONObject

// No caller information or actions are trusted from an exported activity or FCM payload.
internal object CallAlerts {
    private const val channel = "sijil_incoming_v1"
    private const val notificationId = 8071
    private const val ringing = "ring_meeting"
    @Volatile var room = ""
    @Volatile var busy = false
    private fun prefs(c:Context)=c.getSharedPreferences("sijil_private",Context.MODE_PRIVATE)
    @Volatile var foreground=java.lang.ref.WeakReference<Activity>(null)
    fun resumed(host:Activity) {
        foreground=java.lang.ref.WeakReference(host)
        SijilRuntime.visible=true
    }
    fun paused() {
        foreground.clear()
        SijilRuntime.visible=false
    }
    private fun session(c:Context):String?{
        val p=prefs(c)
        return p.getString("ring_session",null)?:p.getString("binding",null)
    }
    fun isPrivate(c:Context):Boolean = runCatching {
        if(c.getSystemService(KeyguardManager::class.java)?.isKeyguardLocked!=false)return true
        val auth=JSONObject(SijilRuntime.load(c)?:return true).getJSONObject("auth")
        PinStore(c).run("status",mapOf("user" to auth.getString("username")))==true
    }.getOrDefault(true)
    private fun remember(c:Context,id:String){
        val p=prefs(c)
        val history=p.getString("answered_calls","").orEmpty().split(',').filter{it.isNotBlank()}
        p.edit().putString("answered_calls",(history+id).distinct().takeLast(32).joinToString(",")).apply()
    }
    fun status(c:Context):Map<String,Any>{
        val m=c.getSystemService(NotificationManager::class.java)!!
        setup(m)
        val ch=if(Build.VERSION.SDK_INT>=26)m.getNotificationChannel(activeChannel(c,m)) else null
        return mapOf("enabled" to SijilPush.enabled(c),"channel" to (ch==null||ch.importance>=4),
          "tone" to (ch==null||ch.sound!=null),"full" to (Build.VERSION.SDK_INT<34||m.canUseFullScreenIntent()),
          "background" to (Build.VERSION.SDK_INT<28 || c.getSystemService(ActivityManager::class.java)?.isBackgroundRestricted!=true),
          "registered" to prefs(c).getLong("registered_v9",0),
          "received" to prefs(c).getLong("last_data_push",0),
          "posted" to prefs(c).getLong("last_call_post",0),
          "bound" to (prefs(c).contains("binding") && prefs(c).contains("registered_v9")),"sync" to prefs(c).getLong("last_room_sync",0),
          "profile" to RoomSound.profile(c))
    }
    private fun setup(manager:NotificationManager){
        if(Build.VERSION.SDK_INT<26 || manager.getNotificationChannel(channel)!=null)return
        val attrs=AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_NOTIFICATION_RINGTONE).build()
        manager.createNotificationChannel(NotificationChannel(channel,"المكالمات الواردة",NotificationManager.IMPORTANCE_HIGH).apply{
            setSound(RingtoneManager.getDefaultUri(RingtoneManager.TYPE_RINGTONE),attrs)
            enableVibration(true)
            lockscreenVisibility=Notification.VISIBILITY_PRIVATE
        })
    }
    private fun activeChannel(c:Context,m:NotificationManager):String{
        if(Build.VERSION.SDK_INT<26 || RoomSound.profile(c)!="pack")return channel
        val old=m.getNotificationChannel(channel)?:return channel
        return if(old.importance>=4 && old.sound==RingtoneManager.getDefaultUri(RingtoneManager.TYPE_RINGTONE)
            && m.getNotificationChannel("sijil_call_pack_1")!=null)"sijil_call_pack_1" else channel
    }
    fun settings(c:Context):Intent{
        val mgr=c.getSystemService(NotificationManager::class.java)!!
        setup(mgr)
        val data=android.net.Uri.parse("package:${c.packageName}")
        val settings=when {
            Build.VERSION.SDK_INT<26 -> Intent(android.provider.Settings.ACTION_APPLICATION_DETAILS_SETTINGS,data)
            !mgr.areNotificationsEnabled() -> Intent(android.provider.Settings.ACTION_APP_NOTIFICATION_SETTINGS)
                .putExtra(android.provider.Settings.EXTRA_APP_PACKAGE,c.packageName)
            Build.VERSION.SDK_INT>=34 && !mgr.canUseFullScreenIntent() ->
                Intent(android.provider.Settings.ACTION_MANAGE_APP_USE_FULL_SCREEN_INTENT,data)
            else -> Intent(android.provider.Settings.ACTION_CHANNEL_NOTIFICATION_SETTINGS)
                .putExtra(android.provider.Settings.EXTRA_APP_PACKAGE,c.packageName)
                .putExtra(android.provider.Settings.EXTRA_CHANNEL_ID,activeChannel(c,mgr))
        }
        return if(settings.resolveActivity(c.packageManager)!=null)settings else Intent(android.provider.Settings.ACTION_APPLICATION_DETAILS_SETTINGS,data)
    }
    fun current(c:Context, id:String):Boolean {
        val p=prefs(c)
        return id.isNotBlank() && p.getString(ringing,null)==id &&
            session(c)!=null && p.getString("ring_binding",null)==session(c) &&
            p.getLong("ring_until",0)>System.currentTimeMillis() && SijilPush.enabled(c)
    }

    @Synchronized fun dismiss(c:Context,id:String){
        val p=prefs(c)
        if(id.isEmpty() || p.getString(ringing,null)!=id)return
        remember(c,id)
        p.edit().remove(ringing).apply()
        c.getSystemService(NotificationManager::class.java)?.cancel(notificationId)
    }
    @Synchronized fun accept(c:Context,id:String){
        if(!current(c,id))return
        prefs(c).edit().putString("answered",id).commit()
        dismiss(c,id)
        c.packageManager.getLaunchIntentForPackage(c.packageName)?.let {
            it.addFlags(Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_NEW_TASK)
            c.startActivity(it)
        }
    }
    fun take(c:Context,user:String):Map<String,Any>? {
        val p=prefs(c)
        val id=p.getString("answered",null)?:return null
        p.edit().remove("answered").apply()
        if(!SijilPush.enabled(c) || p.getLong("ring_until",0)<=System.currentTimeMillis() ||
            session(c)==null || p.getString("ring_binding",null)!=session(c) ||
            JSONObject(SijilRuntime.load(c)?:return null).getJSONObject("auth").optString("username")!=user)return null
        return mapOf("direct" to p.getString("ring_direct",null).orEmpty(),"meeting" to id,"project" to (p.getString("ring_project",null)?:return null),
            "staff" to p.getBoolean("ring_staff",false))
    }

    @Suppress("DEPRECATION")
    @Synchronized fun show(c:Context,n:JSONObject):Boolean {
        val id=n.getString("meeting")
        val project=n.getString("project")
        val staff=n.getBoolean("staff")
        val direct=if(n.isNull("direct"))null else n.getString("direct")
        val target=if(direct!=null)"$project:dm-$direct" else "$project:$staff"
        val p=prefs(c)
        if(n.getString("kind")=="callEnd"){
            remember(c,id)
            dismiss(c,id)
            if(p.getString("answered",null)==id)p.edit().remove("answered").apply()
            p.edit().putString("ended_call",id).apply()
            return true
        }
        val seconds=n.optInt("remaining").coerceIn(0,40)
        if(p.getString("answered_calls","").orEmpty().split(',').contains(id)||current(c,id))return true
        if(SijilRuntime.visible && room==target){remember(c,id);return true}
        if(!p.getBoolean("ring_allowed",true)||!SijilPush.enabled(c))return true
        if(busy || seconds==0 || p.getString("ended_call",null)==id || (SijilRuntime.visible && room==target))return true
        val manager=c.getSystemService(NotificationManager::class.java)?:return false
        setup(manager)
        if(Build.VERSION.SDK_INT>=26 && manager.getNotificationChannel(channel)?.importance==NotificationManager.IMPORTANCE_NONE)return true
        val uri=RingtoneManager.getDefaultUri(RingtoneManager.TYPE_RINGTONE)
        val attrs=AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_NOTIFICATION_RINGTONE).build()
        val flags=PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
        val label=if(isPrivate(c))"مكالمة واردة من سِجلّ" else n.getString("title")
        fun screen(action:String)=PendingIntent.getActivity(c,id.hashCode(),
            Intent(c,CallScreen::class.java).setAction(action).putExtra("meeting",id).putExtra("label",label)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP),flags)
        val show=screen("show")
        val accept=screen("answer")
        val reject=PendingIntent.getBroadcast(c,id.hashCode(),Intent(c,DeclineCall::class.java)
            .addFlags(Intent.FLAG_RECEIVER_FOREGROUND).putExtra("meeting",id),flags)
        val title=label
        var activeChannel=channel
        if(Build.VERSION.SDK_INT>=26 && RoomSound.profile(c)=="pack"){
            val old=manager.getNotificationChannel(channel)
            if(old?.sound==uri && old.importance>=NotificationManager.IMPORTANCE_HIGH){
                val name="sijil_call_pack_1"
                if(manager.getNotificationChannel(name)==null)manager.createNotificationChannel(NotificationChannel(name,"مكالمات سِجلّ",4).apply{
                    setSound(RoomSound.uri(c,"incoming_call"),attrs)
                    enableVibration(old.shouldVibrate())
                })
                activeChannel=name
                if(manager.getNotificationChannel(name)?.importance==0)return true
            }
        }
        // CallStyle needs a full-screen intent when no ongoing foreground
        // service owns the call. Use explicit actions for the in-app screen
        // and for devices where the user has not enabled full-screen alerts.
        fun post(full:Boolean){
            val builder=if(Build.VERSION.SDK_INT>=26)Notification.Builder(c,activeChannel)
                else Notification.Builder(c).setSound(uri,attrs).setPriority(Notification.PRIORITY_MAX)
            builder.setSmallIcon(SijilRuntime.statusIcon(c)).setCategory(Notification.CATEGORY_CALL)
                .setVisibility(Notification.VISIBILITY_PRIVATE).setOngoing(true).setContentIntent(show)
                .setContentTitle(title).setContentText("ردّ صوتي أو رفض").setDeleteIntent(reject)
            if(full) builder.setFullScreenIntent(show,true)
            if(Build.VERSION.SDK_INT>=26)builder.setTimeoutAfter(seconds*1000L)
            if(full && Build.VERSION.SDK_INT>=31){
                builder.setStyle(Notification.CallStyle.forIncomingCall(Person.Builder().setName(title).build(),reject,accept))
            }else {
                builder.addAction(android.R.drawable.ic_menu_close_clear_cancel,"رفض",reject)
                    .addAction(android.R.drawable.sym_action_call,"رد",accept)
            }
            val notification=builder.build()
            notification.flags=notification.flags or Notification.FLAG_INSISTENT
            manager.notify(notificationId,notification)
        }
        val token=session(c)?:java.util.UUID.randomUUID().toString()
        p.edit().putString(ringing,id).putString("ring_session",token).putString("ring_binding",token)
            .putLong("ring_seq",n.optLong("seq"))
            .putString("ring_direct",direct).putString("ring_project",project).putBoolean("ring_staff",staff)
            .remove("answered").putLong("ring_until",System.currentTimeMillis()+seconds*1000L).commit()
        val host=foreground.get()
        val here=host!=null && SijilRuntime.visible && !host.isFinishing && c.getSystemService(KeyguardManager::class.java)?.isKeyguardLocked==false
        if(here)host?.runOnUiThread {
            if(SijilRuntime.visible && current(c,id)&&!busy && room!=target)
                runCatching { host.startActivity(Intent(host,CallScreen::class.java).setAction("show")
                    .putExtra("meeting",id).putExtra("label",label)
                    .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP)) }
        }
        val full=!here && (Build.VERSION.SDK_INT<34 || runCatching { manager.canUseFullScreenIntent() }.getOrDefault(false))
        val posted=runCatching { post(full) }.isSuccess || (full && runCatching { post(false) }.isSuccess)
        if(posted) p.edit().putLong("last_call_post",System.currentTimeMillis()).apply()
        if(!posted && !here){
            if(p.getString(ringing,null)==id)p.edit().remove(ringing).apply()
            return false
        }
        Handler(Looper.getMainLooper()).postDelayed({ dismiss(c,id) },seconds*1000L)
        return true
    }
}
class DeclineCall:BroadcastReceiver(){
    override fun onReceive(c:Context,i:Intent){CallAlerts.dismiss(c,i.getStringExtra("meeting")?:return)}
}

class CallScreen:Activity(){
    private val handler=Handler(Looper.getMainLooper())
    private var id=""
    private var nextCheck=0L
    @Volatile private var checking=false
    private val monitor=object:Runnable {
        override fun run(){
            if(!CallAlerts.current(this@CallScreen,id))finish()
            else {
                val now=SystemClock.elapsedRealtime()
                if(now>=nextCheck && !checking){
                    checking=true
                    nextCheck=now+5000L
                    SijilRuntime.io.execute{
                        try{runCatching{SijilPush.validateRing(applicationContext,id)}}finally{checking=false}
                    }
                }
                handler.postDelayed(this,350)
            }
        }
    }
    @Suppress("DEPRECATION")
    override fun onCreate(state:Bundle?){
        super.onCreate(state)
        id=intent.getStringExtra("meeting").orEmpty()
        if(!CallAlerts.current(this,id)){finish();return}
        if(intent.action=="answer"){answer();return}
        if(Build.VERSION.SDK_INT>=27){setShowWhenLocked(true);setTurnScreenOn(true)}
        else window.addFlags(WindowManager.LayoutParams.FLAG_SHOW_WHEN_LOCKED or WindowManager.LayoutParams.FLAG_TURN_SCREEN_ON)
        window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON or WindowManager.LayoutParams.FLAG_SECURE)
        val root=LinearLayout(this).apply {
            gravity=Gravity.CENTER
            orientation=LinearLayout.VERTICAL
            background=android.graphics.drawable.GradientDrawable(android.graphics.drawable.GradientDrawable.Orientation.TOP_BOTTOM,
                intArrayOf(0xff144b53.toInt(),0xff09252f.toInt(),0xff061b23.toInt()))
            setPadding(28,48,28,56)
        }
        fun label(text:String,size:Float)=TextView(this).apply{
            this.text=text;textSize=size;gravity=Gravity.CENTER;setTextColor(Color.WHITE);setPadding(22,28,22,28)
        }
        root.addView(label("سِجلّ   •   مكالمة واردة",18f))
        fun space()=root.addView(Space(this),LinearLayout.LayoutParams(1,0,1f))
        space()
        val diameter=(104*resources.displayMetrics.density).toInt()
        val badge=ImageView(this).apply{
            setImageResource(android.R.drawable.sym_action_call)
            setColorFilter(Color.WHITE)
            setPadding(diameter/4,diameter/4,diameter/4,diameter/4)
            background=android.graphics.drawable.GradientDrawable().apply{
                shape=android.graphics.drawable.GradientDrawable.OVAL
                setColor(0xff13616b.toInt());setStroke(5,0xff79dccc.toInt())
            }
        }
        root.addView(badge,LinearLayout.LayoutParams(diameter,diameter))
        val locked=getSystemService(KeyguardManager::class.java)?.isKeyguardLocked!=false
        root.addView(label(if(locked)"مكالمة واردة من سِجلّ" else intent.getStringExtra("label")?:"مكالمة واردة من سِجلّ",28f))
        root.addView(label("الصوت فقط عند الرد",15f))
        space()
        val buttons=LinearLayout(this).apply {gravity=Gravity.CENTER;setPadding(12,16,12,28)}
        fun button(name:String,color:Int,click:()->Unit){
            buttons.addView(Button(this).apply{
                text=name;textSize=18f; setCompoundDrawablesWithIntrinsicBounds(if(name=="رد")android.R.drawable.sym_action_call else android.R.drawable.ic_menu_close_clear_cancel,0,0,0);setTextColor(Color.WHITE)
                background=android.graphics.drawable.GradientDrawable().apply { setColor(color);cornerRadius=88f }
                setOnClickListener{click()}
            },LinearLayout.LayoutParams(0,(64*resources.displayMetrics.density).toInt(),1f).apply{setMargins(12,0,12,0)})
        }
        button("رفض",Color.rgb(186,48,64)){CallAlerts.dismiss(this,id);finish()}
        button("رد",Color.rgb(0,109,100)){answer()}
        root.addView(buttons,LinearLayout.LayoutParams(-1,-2))
        setContentView(ScrollView(this).apply{isFillViewport=true;addView(root)})
        nextCheck=SystemClock.elapsedRealtime()+4500L
        handler.post(monitor)
    }
    @Deprecated("Back declines the local invitation") override fun onBackPressed(){CallAlerts.dismiss(this,id);finish()}
    private fun answer(){CallAlerts.accept(this,id);finish()}
    override fun onDestroy(){handler.removeCallbacks(monitor);super.onDestroy()}
}
