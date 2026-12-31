package iq.sijil.callcheck;

import android.app.Activity;
import android.os.Bundle;
import android.os.Handler;
import android.util.Log;
import java.io.ByteArrayOutputStream;
import java.io.InputStream;
import java.util.*;

// Disposable emulator-only host. Invoke the release DEX and native library,
// without accounts or a backend. Make a local offer and exercise teardown twice.
public final class Probe extends Activity {
    private Object voice;
    private Class<?> engine;
    private final Handler handler = new Handler();
    private int tries = 0;
    private int pass = 0;

    @Override public void onCreate(Bundle state) {
        super.onCreate(state);
        handler.postDelayed(() -> start(), 400);
    }
    private void start() {
        try {
            Class.forName("org.jni_zero.JniZero", false, getClassLoader());
            engine = Class.forName("iq.sijil.common.GroupAudio");
            voice = engine.getConstructor(Activity.class).newInstance(this);
            engine.getMethod("start", Map.class).invoke(voice, Collections.singletonMap("endpoint","a"));
            engine.getMethod("controls", boolean.class, boolean.class).invoke(voice,true,false);
            tries=0;
            exchange();
        } catch (Throwable t) { Log.e("CallProbe","start failure",t); }
    }
    private void exchange() {
        try {
            Map<String,Object> args = new HashMap<>();
            args.put("endpoint","a");
            args.put("peers",Collections.singletonList(Collections.singletonMap("endpoint","b")));
            args.put("incoming",Collections.emptyList());
            Map r=(Map)engine.getMethod("exchange",Map.class).invoke(voice,args);
            for(Object packet:(List)r.get("packets")) {
                Map p=(Map)packet;
                if("offer".equals(p.get("type")) && p.get("value").toString().contains("m=audio") && p.get("value").toString().contains("m=video")) {
                    engine.getMethod("close").invoke(voice);
                    if(++pass<2) handler.postDelayed(()->start(),300);
                    else handler.postDelayed(()->connect(),250);
                    return;
                }
            }
            if(++tries<70)handler.postDelayed(()->exchange(),100);
            else throw new IllegalStateException("missing offer");
        } catch(Throwable t){Log.e("CallProbe","offer failure",t);}
    }
    // Exercise answer, ICE, remote tracks, stats, controls and teardown on the
    // release DEX. No account, cloud signaling or external party is involved.
    private Object other;
    private List<Map> first=new ArrayList<>(),second=new ArrayList<>();
    private int connectedTicks,round;
    private boolean sampled,isolated;
    private android.view.View surface;
    private void startCamera() throws Exception {
        Class<?> alerts=Class.forName("iq.sijil.common.CallAlerts");
        alerts.getMethod("resumed",Activity.class).invoke(alerts.getField("INSTANCE").get(null),this);
        Class<?> renderer=Class.forName("org.webrtc.SurfaceViewRenderer");
        surface=(android.view.View)renderer.getConstructor(android.content.Context.class).newInstance(this);
        setContentView(surface);
        engine.getMethod("attach",String.class,renderer).invoke(other,"aa",surface);
        engine.getMethod("camera",boolean.class).invoke(voice,true);
    }
    private void stopCamera() throws Exception {
        engine.getMethod("camera",boolean.class).invoke(voice,false);
        if(surface!=null) {
            engine.getMethod("detach",String.class,surface.getClass()).invoke(other,"aa",surface);
            setContentView(new android.view.View(this));
            surface=null;
        }
    }
    private void connect() {
        try {
            other=engine.getConstructor(Activity.class).newInstance(this);
            first.clear();second.clear();sampled=false;tries=0;connectedTicks=0;
            engine.getMethod("start",Map.class).invoke(voice,Collections.singletonMap("endpoint","aa"));
            engine.getMethod("start",Map.class).invoke(other,Collections.singletonMap("endpoint","bb"));
            Log.i("CallProbe","negotiating loopback "+round);
            tick();
        } catch(Throwable t){ Log.e("CallProbe","loop start failure",t); }
    }
    private boolean pump(Object side,String me,String peer,List<Map> inbox,List<Map> outbox) throws Exception {
        Map<String,Object> args=new HashMap<>();
        args.put("endpoint",me);
        boolean partial=round==2 && side==voice && connectedTicks>=4 && connectedTicks<19;
        List<Map> participants=new ArrayList<>();
        participants.add(Collections.singletonMap("endpoint",peer));
        if(partial){
            // The third endpoint leaves before completing signaling. This must
            // not break the already negotiated pair or close the whole group.
            participants.add(Collections.singletonMap("endpoint","00"));
            if(connectedTicks==4) {
                Map<String,Object> incomplete=new HashMap<>();
                incomplete.put("source","00");
                Map<String,String> offer=new HashMap<>();
                offer.put("type","offer");offer.put("value","v=0\r\n");
                incomplete.put("packet",offer);
                inbox.add(incomplete);
            }
        }
        args.put("peers",participants);
        args.put("incoming",inbox);
        Map reply=(Map)engine.getMethod("exchange",Map.class).invoke(side,args);
        if(partial && Integer.valueOf(1).equals(reply.get("failed")))isolated=true;
        inbox.clear();
        for(Object item:(List)reply.get("packets")){
            Map packet=(Map)item;
            if(!peer.equals(packet.get("to")))throw new IllegalStateException("wrong endpoint");
            Map<String,Object> signal=new HashMap<>();
            signal.put("source",me);
            signal.put("packet",packet);
            outbox.add(signal);
        }
        return ((Number)reply.get("connected")).intValue()==1;
    }
    private void tick() {
        try {
            boolean a=pump(voice,"aa","bb",first,second), b=pump(other,"bb","aa",second,first);
            if(a && b) {
                connectedTicks++;
                if(connectedTicks==1) Log.i("CallProbe","connected "+round);
                if(round==1 && connectedTicks==3) startCamera();
                if(round==1 && connectedTicks==20){
                    stopCamera();
                    Log.i("CallProbe","verified camera toggle and renderer disposal");
                }
                if(connectedTicks==5 || connectedTicks==10) {
                    engine.getMethod("controls",boolean.class,boolean.class).invoke(voice,connectedTicks==5,connectedTicks==10);
                }
                engine.getMethod("meters").invoke(voice);
                Map reading=(Map)engine.getMethod("meters").invoke(other);
                if(reading.containsKey("aa"))sampled=true;
                if(connectedTicks>24 && sampled) {
                    // Deliberately end with stats callbacks still in flight.
                    engine.getMethod("close").invoke(voice);
                    engine.getMethod("close").invoke(other);
                    if(++round<3)handler.postDelayed(()->connect(),100);
                    else {
                        if(!isolated)throw new IllegalStateException("failed participant affected the group");
                        Log.i("CallProbe","verified peer failure isolation");
                        Log.i("CallProbe","verified repeated two-way negotiation, audio meters and teardown");
                        new Thread(()->waveform()).start();
                    }
                    return;
                }
            }
            if(++tries>210)throw new IllegalStateException("loopback timeout, connected ticks "+connectedTicks);
            handler.postDelayed(()->tick(),100);
        } catch(Throwable t) { Log.e("CallProbe","loopback failure",t); }
    }
    private void waveform(){
        try(InputStream in=getAssets().open("levels.m4a")){
            ByteArrayOutputStream out=new ByteArrayOutputStream();
            byte[] buf=new byte[4096]; int n;
            while((n=in.read(buf))!=-1)out.write(buf,0,n);
            Class<?> decoder=Class.forName("iq.sijil.common.VoicePeaks");
            Map result=(Map)decoder.getMethod("read",java.io.File.class,byte[].class)
                .invoke(decoder.getField("INSTANCE").get(null),getCacheDir(),out.toByteArray());
            List peaks=(List)result.get("peaks");
            if(peaks.size()!=42 || ((Number)peaks.get(4)).doubleValue()>.2 ||
               ((Number)peaks.get(26)).doubleValue()<.4)throw new IllegalStateException("bad peaks");
            handler.post(()->ring());

        }catch(Throwable t){Log.e("CallProbe","waveform failure",t);}
    }

    // Only in the disposable APK. No Firebase configuration, real account or network request.
    private Activity screen;
    private boolean hasLabel(android.view.View v,String label) {
        if(v instanceof android.widget.Button && label.contentEquals(((android.widget.Button)v).getText())) return true;
        if(v instanceof android.view.ViewGroup) {
            android.view.ViewGroup group=(android.view.ViewGroup)v;
            for(int i=0;i<group.getChildCount();i++) if(hasLabel(group.getChildAt(i),label)) return true;
        }
        return false;
    }
    private void ring() {
        try {
            getSharedPreferences("sijil_private",0).edit().putString("binding","test").commit();
            Class<?> type=Class.forName("iq.sijil.common.CallAlerts");
            getApplication().registerActivityLifecycleCallbacks(new android.app.Application.ActivityLifecycleCallbacks(){
                public void onActivityResumed(Activity a){
                    if(a.getClass().getName().equals("iq.sijil.common.CallScreen")) screen=a;
                }
                public void onActivityCreated(Activity a,Bundle b){}
                public void onActivityPaused(Activity a){}
                public void onActivityStarted(Activity a){}
                public void onActivityStopped(Activity a){}
                public void onActivityDestroyed(Activity a){}
                public void onActivitySaveInstanceState(Activity a,Bundle b){}
            });
            type.getMethod("resumed",Activity.class).invoke(type.getField("INSTANCE").get(null),this);
            org.json.JSONObject data=new org.json.JSONObject()
                .put("meeting",UUID.randomUUID().toString()).put("project","test")
                .put("staff",false).put("kind","call").put("remaining",25)
                .put("title","Test").put("body","Test");
            type.getMethod("show",android.content.Context.class,org.json.JSONObject.class)
                .invoke(type.getField("INSTANCE").get(null),this,data);
            handler.postDelayed(()->verifyScreen(0),500);
        } catch(Throwable t){Log.e("CallProbe","ring failure",t);}
    }
    private void verifyScreen(int n){
        if(screen==null && n<30){handler.postDelayed(()->verifyScreen(n+1),150);return;}
        if(screen==null||!hasLabel(screen.getWindow().getDecorView(),"رد")||!hasLabel(screen.getWindow().getDecorView(),"رفض")){
            Log.e("CallProbe","missing foreground screen or buttons");return;
        }
        Log.i("CallProbe","verified automatic foreground call screen and both buttons");
        decline();
    }
    private void decline(){
        try{
            android.app.NotificationManager mgr=getSystemService(android.app.NotificationManager.class);
            for(android.service.notification.StatusBarNotification item:mgr.getActiveNotifications()){
                android.app.Notification n=item.getNotification();
                if(!android.app.Notification.CATEGORY_CALL.equals(n.category))continue;
                boolean styled=android.os.Build.VERSION.SDK_INT>=31 && n.extras.getString(android.app.Notification.EXTRA_TEMPLATE,"").endsWith("CallStyle");
                if(n.contentIntent==null || n.deleteIntent==null || (!styled && (n.actions==null || n.actions.length<2)))
                    throw new IllegalStateException("missing incoming call actions");
                if(mgr.getNotificationChannel(n.getChannelId()).getSound()==null)
                    throw new IllegalStateException("no ringtone");
                // On older releases exercise the actual first (decline) action.
                (styled ? n.deleteIntent : n.actions[0].actionIntent).send();
                handler.postDelayed(()->checkDeclined(mgr,item.getId(),0),150);
                return;
            }
            throw new IllegalStateException("missing call notification");
        }catch(Throwable t){Log.e("CallProbe","notification failure",t);}
    }

    // Broadcast delivery and notification removal are both asynchronous. Check
    // this call by ID, independently of any other system-created notification.
    private void checkDeclined(android.app.NotificationManager mgr,int id,int attempt) {
        boolean ringing=getSharedPreferences("sijil_private",0).contains("ring_meeting");
        boolean active=false;
        for(android.service.notification.StatusBarNotification item:mgr.getActiveNotifications()) {
            if(item.getId()==id) active=true;
        }
        if(!ringing && !active && screen.isFinishing())
            handler.postDelayed(()->background(0),350);
        else if(attempt<30) handler.postDelayed(()->checkDeclined(mgr,id,attempt+1),150);
        else Log.e("CallProbe","decline failed: ringing="+ringing+", notification="+active);
    }

    private boolean stopped;
    @Override protected void onStop(){super.onStop();stopped=true;}
    @Override protected void onResume(){super.onResume();stopped=false;}
    private void background(int n) {
        try {
            if(!hasWindowFocus() && n<25){handler.postDelayed(()->background(n+1),200);return;}
            Class<?> alerts=Class.forName("iq.sijil.common.CallAlerts");
            Object singleton=alerts.getField("INSTANCE").get(null);
            alerts.getMethod("resumed",Activity.class).invoke(singleton,this);
            Class<?> service=Class.forName("iq.sijil.common.MeetingService");
            engine.getMethod("start",Map.class).invoke(voice,Collections.singletonMap("endpoint","c"));
            // Cancel and rejoin before Android processes the first start intent.
            service.getMethod("begin",Activity.class,Runnable.class).invoke(null,this,
                (Runnable)()->Log.e("CallProbe","cancelled service callback"));
            service.getMethod("end",android.content.Context.class).invoke(null,this);
            service.getMethod("begin",Activity.class,Runnable.class).invoke(null,this,
                (Runnable)()->Log.e("CallProbe","premature service stop"));
            handler.postDelayed(()->{
                try {
                    alerts.getMethod("paused").invoke(singleton);
                    if(!moveTaskToBack(true))throw new IllegalStateException("did not background activity");
                    handler.postDelayed(()->verifyBackground(0),1200);
                } catch(Throwable t){ Log.e("CallProbe","background failure",t); }
            },700);
        } catch(Throwable t){Log.e("CallProbe","service failure",t);}
    }
    private android.app.Notification find(int id){
        for(android.service.notification.StatusBarNotification item:getSystemService(android.app.NotificationManager.class).getActiveNotifications())
            if(item.getId()==id) return item.getNotification();
        return null;
    }
    private void verifyBackground(int n) {
        try {
            android.app.Notification f=find(8072);
            if((!stopped || f==null) && n<20){handler.postDelayed(()->verifyBackground(n+1),200);return;}
            if(!stopped || f==null || (f.flags & android.app.Notification.FLAG_FOREGROUND_SERVICE)==0)
                throw new IllegalStateException("voice service missing after home");
            Map<String,Object> args=new HashMap<>();
            args.put("endpoint","c");
            args.put("peers",Collections.emptyList());
            args.put("incoming",Collections.emptyList());
            engine.getMethod("exchange",Map.class).invoke(voice,args);
            engine.getMethod("close").invoke(voice);
            Class.forName("iq.sijil.common.MeetingService").getMethod("end",android.content.Context.class).invoke(null,this);
            Class<?> alerts=Class.forName("iq.sijil.common.CallAlerts");
            org.json.JSONObject data=new org.json.JSONObject()
                .put("meeting",UUID.randomUUID().toString()).put("project","test")
                .put("staff",false).put("kind","call").put("remaining",25)
                .put("direct","test-private-route")
                .put("title","Test").put("body","Test");
            alerts.getMethod("show",android.content.Context.class,org.json.JSONObject.class)
                .invoke(alerts.getField("INSTANCE").get(null),this,data);
            handler.postDelayed(()->verifyIncoming(0),600);
        } catch(Throwable t){Log.e("CallProbe","background voice failure",t);}
    }
    private void verifyIncoming(int n) {
        try {
            android.app.Notification f=find(8071);
            if((f==null || find(8072)!=null) && n<20){handler.postDelayed(()->verifyIncoming(n+1),200);return;}
            if(f==null || find(8072)!=null || f.actions==null || f.actions.length<2 ||
                f.contentIntent==null || !android.app.Notification.CATEGORY_CALL.equals(f.category))
                throw new IllegalStateException("background call actions or service teardown");
            if ((android.os.Build.VERSION.SDK_INT<34 || getSystemService(android.app.NotificationManager.class).canUseFullScreenIntent())
                && f.fullScreenIntent==null) throw new IllegalStateException("full-screen intent missing");
            if(!"test-private-route".equals(getSharedPreferences("sijil_private",0).getString("ring_direct",null)))throw new IllegalStateException("private call route missing");
            f.deleteIntent.send();
            Log.i("CallProbe","verified background voice service, teardown and incoming call actions");
            Log.i("CallProbe","verified voice, video offer, restart, decoded levels and incoming call decline");
        } catch(Throwable t){Log.e("CallProbe","background notification failure",t);}
    }
}
