package com.episteme.storage;

import android.app.job.JobInfo;
import android.app.job.JobParameters;
import android.app.job.JobScheduler;
import android.app.job.JobService;
import android.content.ComponentName;
import android.content.Context;
import android.os.Handler;
import android.os.Looper;
import android.util.Log;
import io.flutter.FlutterInjector;
import io.flutter.embedding.engine.FlutterEngine;
import io.flutter.embedding.engine.dart.DartExecutor;
import io.flutter.embedding.engine.loader.FlutterLoader;
import io.flutter.plugin.common.MethodChannel;

/** Java-only OS scheduler. No Kotlin Gradle plugin or WorkManager dependency. */
public final class EpistemeJobService extends JobService {
  private static final String TAG="EpistemeJob";
  private static final int NEXT=48161, HEARTBEAT=48162;
  private static boolean running=false; // all callbacks on main thread
  private static long target=Long.MAX_VALUE;
  private FlutterEngine engine;
  private JobParameters active;
  private final Handler main=new Handler(Looper.getMainLooper());
  private final Runnable timeout=()->finish(false,System.currentTimeMillis()+60000);
  private static JobScheduler scheduler(Context c){return (JobScheduler)c.getSystemService(Context.JOB_SCHEDULER_SERVICE);}
  private static ComponentName component(Context c){return new ComponentName(c,EpistemeJobService.class);}
  private static boolean pending(JobScheduler js,int id){for(JobInfo j:js.getAllPendingJobs()){if(j.getId()==id)return true;}return false;}
  public static void schedule(Context c,long at){
    JobScheduler js=scheduler(c);
    // Clean up the removed WorkManager's old periodic job, without touching others.
    for(JobInfo j:js.getAllPendingJobs()){
      if(j.getService().getClassName().startsWith("androidx.work."))js.cancel(j.getId());
    }
    if(!pending(js,HEARTBEAT)){
      int r=js.schedule(new JobInfo.Builder(HEARTBEAT,component(c)).setPersisted(true).setPeriodic(15*60*1000L).build());
      if(r!=JobScheduler.RESULT_SUCCESS)throw new IllegalStateException("Cannot register background heartbeat");
    }
    if(running){target=Math.min(target,at);return;}
    if(pending(js,NEXT)&&target<=at&&target>=System.currentTimeMillis()-60000)return;
    long wait=Math.max(1000L,at-System.currentTimeMillis());
    // No network constraint: report and empty/error notifications can run offline.
    int r=js.schedule(new JobInfo.Builder(NEXT,component(c)).setPersisted(true).setMinimumLatency(wait).setOverrideDeadline(wait+60000L).build());
    if(r!=JobScheduler.RESULT_SUCCESS)throw new IllegalStateException("Cannot register background search");
    target=at;
  }
  @Override public boolean onStartJob(JobParameters params){
    if(running)return false;
    running=true;target=Long.MAX_VALUE;active=params;
    try{
      FlutterLoader loader=FlutterInjector.instance().flutterLoader();
      loader.startInitialization(getApplicationContext());
      loader.ensureInitializationComplete(getApplicationContext(),null);
      engine=new FlutterEngine(getApplicationContext()); // auto-registers plugins
      MethodChannel channel=new MethodChannel(engine.getDartExecutor().getBinaryMessenger(),"episteme/job");
      channel.setMethodCallHandler((call,result)->{
        if(!"done".equals(call.method)){result.notImplemented();return;}
        Number n=call.argument("next");Boolean ok=call.argument("success");
        result.success(null);
        main.post(()->finish(Boolean.TRUE.equals(ok),n==null?System.currentTimeMillis()+60000:n.longValue()));
      });
      main.postDelayed(timeout,8*60*1000L);
      engine.getDartExecutor().executeDartEntrypoint(new DartExecutor.DartEntrypoint(loader.findAppBundlePath(),"backgroundMain"));
      return true;
    }catch(Exception e){Log.e(TAG,"Headless Flutter startup failed",e);main.post(()->finish(false,System.currentTimeMillis()+60000));return true;}
  }
  private void destroy(){main.removeCallbacks(timeout);if(engine!=null){engine.destroy();engine=null;}running=false;active=null;}
  private void finish(boolean ok,long next){
    if(active==null)return;
    JobParameters p=active;long at=Math.min(target,next);destroy();
    jobFinished(p,false);
    target=Long.MAX_VALUE;
    // Defer scheduling until the old one-shot job has finished.
    main.postDelayed(()->{try{schedule(getApplicationContext(),ok?at:Math.min(at,System.currentTimeMillis()+60000));}catch(Exception e){Log.e(TAG,"Scheduling failed",e);}},250);
  }
  @Override public boolean onStopJob(JobParameters params){if(active==null||active.getJobId()!=params.getJobId())return false;destroy();target=Long.MAX_VALUE;return true;}
  @Override public void onDestroy(){destroy();super.onDestroy();}
}
