package com.episteme.storage;

import android.app.*;
import android.content.*;
import android.media.*;
import android.net.Uri;
import android.os.*;
import android.util.Log;

/** Only an audible user-scheduled report starts this bounded media service. */
public final class EpistemeAlarmService extends Service {
    private static final int ID=48171;
    private static final String STOP="com.episteme.storage.STOP_ALARM";
    private final Handler handler=new Handler(Looper.getMainLooper());
    private MediaPlayer player;
    private boolean started=false;
    private final Runnable timeout=this::stopSelf;
    @Override public IBinder onBind(Intent i){return null;}
    @Override public int onStartCommand(Intent intent,int flags,int startId){
        if(intent==null||STOP.equals(intent.getAction())){stopSelf();return START_NOT_STICKY;}
        if(started)return START_NOT_STICKY; // simultaneous reports share one alarm
        started=true;
        Intent stop=new Intent(this,EpistemeAlarmService.class).setAction(STOP);
        PendingIntent action=PendingIntent.getService(this,48172,stop,PendingIntent.FLAG_UPDATE_CURRENT|PendingIntent.FLAG_IMMUTABLE);
        Notification.Builder b=EpistemeAlarmReceiver.notification(this)
            .setContentTitle(intent.getStringExtra("title")).setContentText("Tap Stop alarm to silence")
            .setOngoing(true).addAction(new Notification.Action.Builder(android.graphics.drawable.Icon.createWithResource(this,android.R.drawable.ic_media_pause),"Stop alarm",action).build());
        PendingIntent open=EpistemeAlarmReceiver.open(this);if(open!=null)b.setContentIntent(open);
        try{startForeground(ID,b.build());}
        catch(RuntimeException e){Log.w("EpistemeAlarm","Foreground audio blocked",e);stopSelf();return START_NOT_STICKY;}
        handler.postDelayed(timeout,120000L);
        String uri=intent.getStringExtra("uri");
        if(uri==null||uri.isEmpty()){play(defaultAlarm(),false);}
        else play(Uri.parse(uri),true);
        return START_NOT_STICKY;
    }
    private Uri defaultAlarm(){
        Uri uri=RingtoneManager.getDefaultUri(RingtoneManager.TYPE_ALARM);
        return uri!=null?uri:RingtoneManager.getDefaultUri(RingtoneManager.TYPE_NOTIFICATION);
    }
    private void releasePlayer(){if(player!=null){player.release();player=null;}}
    private void play(Uri uri,boolean fallback){
        releasePlayer();
        try{
            if(uri==null)throw new IllegalArgumentException("No system alarm tone");
            player=new MediaPlayer();
            player.setAudioAttributes(new AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_ALARM).setContentType(AudioAttributes.CONTENT_TYPE_MUSIC).build());
            player.setWakeMode(this,PowerManager.PARTIAL_WAKE_LOCK);
            player.setDataSource(this,uri);player.setLooping(true);
            player.setOnPreparedListener(p->{try{p.start();}catch(RuntimeException e){if(fallback)play(defaultAlarm(),false);else stopSelf();}});
            player.setOnErrorListener((p,w,x)->{if(fallback)play(defaultAlarm(),false);else stopSelf();return true;});
            player.prepareAsync();
        }catch(Exception e){Log.w("EpistemeAlarm","Unable to play chosen audio",e);if(fallback)play(defaultAlarm(),false);else stopSelf();}
    }
    @Override public void onDestroy(){handler.removeCallbacks(timeout);releasePlayer();if(Build.VERSION.SDK_INT>=24)stopForeground(STOP_FOREGROUND_REMOVE);else stopForeground(true);super.onDestroy();}
}
