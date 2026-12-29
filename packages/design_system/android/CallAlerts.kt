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
    fun current(c:Context, id:String):Boolean {
        val p=prefs(c)
        return id.isNotBlank() && p.getString(ringing,null)==id &&
            p.getString("binding",null)!=null && p.getString("ring_binding",null)==p.getString("binding",null) &&
            p.getLong("ring_until",0)>System.currentTimeMillis() && SijilPush.enabled(c)
    }

    fun dismiss(c:Context,id:String){
        val p=prefs(c)
        if(id.isEmpty() || p.getString(ringing,null)!=id)return
        p.edit().remove(ringing).apply()
        c.getSystemService(NotificationManager::class.java)?.cancel(notificationId)
    }
    fun accept(c:Context,id:String){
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
            p.getString("binding",null)==null || p.getString("ring_binding",null)!=p.getString("binding",null) ||
            JSONObject(SijilRuntime.load(c)?:return null).getJSONObject("auth").optString("username")!=user)return null
        return mapOf("meeting" to id,"project" to (p.getString("ring_project",null)?:return null),
            "staff" to p.getBoolean("ring_staff",false))
    }

    @Suppress("DEPRECATION")
    fun show(c:Context,n:JSONObject):Boolean {
        val id=n.getString("meeting")
        val project=n.getString("project")
        val staff=n.getBoolean("staff")
        val p=prefs(c)
        if(n.getString("kind")=="callEnd"){
            dismiss(c,id)
            if(p.getString("answered",null)==id)p.edit().remove("answered").apply()
            p.edit().putString("ended_call",id).apply()
            return true
        }
        val seconds=n.optInt("remaining").coerceIn(0,40)
        if(busy || seconds==0 || p.getString("ended_call",null)==id || (SijilRuntime.visible && room=="$project:$staff"))return true
        val manager=c.getSystemService(NotificationManager::class.java)?:return false
        val uri=RingtoneManager.getDefaultUri(RingtoneManager.TYPE_RINGTONE)
        val attrs=AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_NOTIFICATION_RINGTONE).build()
        if(Build.VERSION.SDK_INT>=26){
            manager.createNotificationChannel(NotificationChannel(channel,"المكالمات الواردة",NotificationManager.IMPORTANCE_HIGH).apply{
                setSound(uri,attrs)
                enableVibration(true)
                lockscreenVisibility=Notification.VISIBILITY_PRIVATE
            })
            if(manager.getNotificationChannel(channel)?.importance==NotificationManager.IMPORTANCE_NONE)return true
        }
        val flags=PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
        fun screen(action:String)=PendingIntent.getActivity(c,id.hashCode(),
            Intent(c,CallScreen::class.java).setAction(action).putExtra("meeting",id)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP),flags)
        val show=screen("show")
        val accept=screen("answer")
        val reject=PendingIntent.getBroadcast(c,id.hashCode(),Intent(c,DeclineCall::class.java)
            .putExtra("meeting",id),flags)
        val title=n.getString("title")
        val builder=if(Build.VERSION.SDK_INT>=26)Notification.Builder(c,channel)
            else Notification.Builder(c).setSound(uri,attrs).setPriority(Notification.PRIORITY_MAX)
        builder.setSmallIcon(SijilRuntime.statusIcon(c)).setCategory(Notification.CATEGORY_CALL)
            .setVisibility(Notification.VISIBILITY_PRIVATE).setOngoing(true).setContentIntent(show)
            .setContentTitle(title).setContentText(n.getString("body")).setDeleteIntent(reject)
        if(Build.VERSION.SDK_INT<34 || manager.canUseFullScreenIntent()) builder.setFullScreenIntent(show,true)
        if(Build.VERSION.SDK_INT>=26)builder.setTimeoutAfter(seconds*1000L)
        if(Build.VERSION.SDK_INT>=31){
            builder.setStyle(Notification.CallStyle.forIncomingCall(Person.Builder().setName(title).build(),reject,accept))
        }else {
            builder.addAction(android.R.drawable.ic_menu_close_clear_cancel,"رفض",reject)
                .addAction(android.R.drawable.sym_action_call,"رد",accept)
        }
        p.edit().putString(ringing,id).putString("ring_binding",p.getString("binding",null))
            .putString("ring_project",project).putBoolean("ring_staff",staff)
            .remove("answered").putLong("ring_until",System.currentTimeMillis()+seconds*1000L).commit()
        val notification=builder.build()
        notification.flags=notification.flags or Notification.FLAG_INSISTENT
        manager.notify(notificationId,notification)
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
    private val monitor=object:Runnable {
        override fun run(){
            if(!CallAlerts.current(this@CallScreen,id))finish()
            else handler.postDelayed(this,350)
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
            setBackgroundColor(Color.rgb(12,48,53))
        }
        fun label(text:String,size:Float)=TextView(this).apply{
            this.text=text;textSize=size;gravity=Gravity.CENTER;setTextColor(Color.WHITE);setPadding(22,28,22,28)
        }
        root.addView(label("سِجلّ",20f))
        root.addView(label("مكالمة جماعية واردة",28f))
        root.addView(label("الصوت فقط عند الرد",15f))
        val buttons=LinearLayout(this).apply {gravity=Gravity.CENTER;setPadding(24,100,24,28)}
        fun button(name:String,color:Int,click:()->Unit){
            buttons.addView(Button(this).apply{
                text=name;textSize=19f;setTextColor(Color.WHITE)
                background=android.graphics.drawable.GradientDrawable().apply { setColor(color);cornerRadius=88f }
                setOnClickListener{click()}
            },LinearLayout.LayoutParams(0,(64*resources.displayMetrics.density).toInt(),1f).apply{setMargins(12,0,12,0)})
        }
        button("رفض",Color.rgb(186,48,64)){CallAlerts.dismiss(this,id);finish()}
        button("رد",Color.rgb(0,133,104)){answer()}
        root.addView(buttons,LinearLayout.LayoutParams(-1,-2))
        setContentView(root)
        handler.post(monitor)
    }
    private fun answer(){CallAlerts.accept(this,id);finish()}
    override fun onDestroy(){handler.removeCallbacks(monitor);super.onDestroy()}
}
