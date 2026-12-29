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
                    else new Thread(()->waveform()).start();
                    return;
                }
            }
            if(++tries<70)handler.postDelayed(()->exchange(),100);
            else throw new IllegalStateException("missing offer");
        } catch(Throwable t){Log.e("CallProbe","offer failure",t);}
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
            Log.i("CallProbe","verified audio offer, restart and decoded levels");
        }catch(Throwable t){Log.e("CallProbe","waveform failure",t);}
    }
}
