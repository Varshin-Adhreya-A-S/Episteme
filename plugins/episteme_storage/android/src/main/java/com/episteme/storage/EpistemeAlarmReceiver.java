package com.episteme.storage;

import android.app.*;
import android.content.*;
import android.net.Uri;
import android.os.Build;
import android.util.Log;
import org.json.*;
import java.util.*;

/** Native alarm metadata only; articles and keys remain in selected storage. */
public final class EpistemeAlarmReceiver extends BroadcastReceiver {
    private static final String ACTION="com.episteme.storage.REPORT_ALARM";
    private static final String CHANNEL="episteme_reports_v3";
    private static final long GRACE=2*60*60*1000L;
    private static boolean initialized=false;
    private static SharedPreferences prefs(Context c){return c.getSharedPreferences("episteme_report_alarms",Context.MODE_PRIVATE);}
    private static AlarmManager manager(Context c){return (AlarmManager)c.getSystemService(Context.ALARM_SERVICE);}
    static boolean exactAllowed(Context c){return Build.VERSION.SDK_INT<31||manager(c).canScheduleExactAlarms();}
    private static JSONArray load(Context c){
        try{return new JSONArray(prefs(c).getString("alarms","[]"));}catch(JSONException e){return new JSONArray();}
    }
    private static PendingIntent operation(Context c,int id,long target,int revision){
        Intent i=new Intent(c,EpistemeAlarmReceiver.class).setAction(ACTION)
            .setData(Uri.parse("episteme://report/"+id))
            .putExtra("id",id).putExtra("target",target).putExtra("revision",revision);
        return PendingIntent.getBroadcast(c,id,i,PendingIntent.FLAG_UPDATE_CURRENT|PendingIntent.FLAG_IMMUTABLE);
    }
    private static void cancel(Context c,JSONObject row){manager(c).cancel(operation(c,row.optInt("id"),row.optLong("target"),row.optInt("revision")));}
    static long nextWall(int seconds,long after){
        Calendar cal=Calendar.getInstance();cal.setTimeInMillis(after);
        cal.set(Calendar.HOUR_OF_DAY,seconds/3600);cal.set(Calendar.MINUTE,(seconds/60)%60);
        cal.set(Calendar.SECOND,seconds%60);cal.set(Calendar.MILLISECOND,0);
        if(cal.getTimeInMillis()<=after)cal.add(Calendar.DAY_OF_YEAR,1);
        return cal.getTimeInMillis();
    }
    private static void schedule(Context c,JSONObject row){
        long target=row.optLong("target");if(target<=0)return;
        PendingIntent pi=operation(c,row.optInt("id"),target,row.optInt("revision"));
        if(exactAllowed(c)){
            try{manager(c).setExactAndAllowWhileIdle(AlarmManager.RTC_WAKEUP,target,pi);return;}
            catch(SecurityException e){Log.w("EpistemeAlarm","Exact permission changed");}
        }
        manager(c).setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP,target,pi);
    }
    static synchronized void sync(Context c,List<?> input,boolean enabled) throws JSONException{
        JSONArray old=load(c),next=new JSONArray();
        boolean previousEnabled=prefs(c).getBoolean("enabled",false),exact=exactAllowed(c),previousExact=prefs(c).getBoolean("exact",false);
        Set<Integer> ids=new HashSet<>();
        for(Object value:input){
            if(!(value instanceof Map))continue;
            JSONObject row=new JSONObject((Map<?,?>)value);
            int id=row.getInt("id");ids.add(id);
            // Do not move an alarm that has just become due before Android
            // delivers it. Keep its previous identity within the grace period.
            for(int i=0;i<old.length();i++){
                JSONObject prev=old.getJSONObject(i);
                if(prev.optInt("id")==id&&prev.optInt("revision")==row.optInt("revision")&&
                    prev.optLong("target")<=System.currentTimeMillis()&&
                    prev.optLong("target")>System.currentTimeMillis()-GRACE&&
                    prev.optLong("target")!=row.optLong("target")){
                    row=prev;break;
                }
            }
            next.put(row);
        }
        if(!prefs(c).edit().putString("alarms",next.toString()).putBoolean("enabled",enabled).putBoolean("exact",exact).commit()){
            throw new IllegalStateException("Unable to store report alarm schedule");
        }
        for(int i=0;i<old.length();i++){
            JSONObject row=old.getJSONObject(i);
            if(!ids.contains(row.optInt("id"))||!enabled)cancel(c,row);
        }
        if(enabled){
            for(int i=0;i<next.length();i++){
                JSONObject row=next.getJSONObject(i);boolean unchanged=false;
                for(int j=0;j<old.length();j++){
                    JSONObject before=old.getJSONObject(j);
                    if(before.optInt("id")==row.optInt("id")&&before.optInt("revision")==row.optInt("revision")&&before.optLong("target")==row.optLong("target")){unchanged=true;break;}
                }
                if(!initialized||!previousEnabled||previousExact!=exact||!unchanged)schedule(c,row);
            }
        }else c.stopService(new Intent(c,EpistemeAlarmService.class));
        initialized=true;
    }
    static int icon(Context c){
        int icon=c.getResources().getIdentifier("ic_episteme_notification","drawable",c.getPackageName());
        return icon==0?android.R.drawable.ic_dialog_info:icon;
    }
    static void channel(Context c){
        if(Build.VERSION.SDK_INT>=26){
            NotificationChannel channel=new NotificationChannel(CHANNEL,"Episteme reports",NotificationManager.IMPORTANCE_HIGH);
            channel.setDescription("Scheduled news reports");channel.setSound(null,null);
            c.getSystemService(NotificationManager.class).createNotificationChannel(channel);
        }
    }
    static Notification.Builder notification(Context c){
        channel(c);
        return (Build.VERSION.SDK_INT>=26?new Notification.Builder(c,CHANNEL):new Notification.Builder(c))
            .setSmallIcon(icon(c)).setCategory(Notification.CATEGORY_ALARM).setShowWhen(true);
    }
    static PendingIntent open(Context c){
        Intent i=c.getPackageManager().getLaunchIntentForPackage(c.getPackageName());
        if(i==null)return null;
        return PendingIntent.getActivity(c,48170,i,PendingIntent.FLAG_UPDATE_CURRENT|PendingIntent.FLAG_IMMUTABLE);
    }
    private static void report(Context c,JSONObject row){
        String title=row.optString("name","Episteme")+" · Report time";
        String message=row.optString("message","Report preparation pending");
        Notification.Builder builder=notification(c).setContentTitle(title).setContentText(message)
            .setStyle(new Notification.BigTextStyle().bigText(message)).setAutoCancel(true);
        PendingIntent open=open(c);if(open!=null)builder.setContentIntent(open);
        try{c.getSystemService(NotificationManager.class).notify(800000000+row.optInt("id"),builder.build());}
        catch(SecurityException e){Log.w("EpistemeAlarm","Notification permission unavailable");}
        // Only exact alarms provide the reliable background FGS exemption.
        if(exactAllowed(c)&&(Build.VERSION.SDK_INT<24||c.getSystemService(NotificationManager.class).areNotificationsEnabled())){
            Intent service=new Intent(c,EpistemeAlarmService.class).putExtra("uri",row.optString("uri","")).putExtra("title",title);
            try{if(Build.VERSION.SDK_INT>=26)c.startForegroundService(service);else c.startService(service);}
            catch(RuntimeException e){Log.w("EpistemeAlarm","Alarm playback blocked by OS",e);}
        }
    }
    @Override public void onReceive(Context c,Intent i){
        synchronized(EpistemeAlarmReceiver.class){
            try{
                JSONArray rows=load(c);
                boolean enabled=prefs(c).getBoolean("enabled",true);
                long now=System.currentTimeMillis();
                if(ACTION.equals(i.getAction())){
                    int id=i.getIntExtra("id",-1);long target=i.getLongExtra("target",-1);
                    int revision=i.getIntExtra("revision",-1);
                    for(int index=0;index<rows.length();index++){
                        JSONObject row=rows.getJSONObject(index);
                        if(row.optInt("id")!=id||row.optInt("revision")!=revision||row.optLong("target")!=target)continue;
                        if(now<target-1000){schedule(c,row);return;}
                        JSONObject fired=new JSONObject(row.toString());
                        row.put("target",nextWall(row.getInt("seconds"),now));
                        row.put("ready",false);row.put("message","Report preparation pending; open Episteme for status.");
                        // Commit next occurrence before delivering to prevent replay.
                        prefs(c).edit().putString("alarms",rows.toString()).commit();
                        if(enabled){schedule(c,row);if(now-target<=GRACE)report(c,fired);}
                        EpistemeJobService.schedule(c,now+1000);return;
                    }
                }else{
                    // Boot, timezone, time change, exact permission granted.
                    for(int index=0;index<rows.length();index++){
                        JSONObject row=rows.getJSONObject(index);cancel(c,row);
                        row.put("target",nextWall(row.getInt("seconds"),now));
                        row.put("ready",false);row.put("message","Report preparation pending; open Episteme for status.");
                    }
                    prefs(c).edit().putString("alarms",rows.toString()).commit();
                    if(enabled){for(int index=0;index<rows.length();index++)schedule(c,rows.getJSONObject(index));}
                    EpistemeJobService.schedule(c,now+1000);
                }
            }catch(Exception e){Log.e("EpistemeAlarm","Alarm processing failed",e);}
        }
    }
}
