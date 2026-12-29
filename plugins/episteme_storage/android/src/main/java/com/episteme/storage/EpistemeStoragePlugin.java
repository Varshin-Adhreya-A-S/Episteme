package com.episteme.storage;

import android.app.Activity;
import android.content.Context;
import android.content.Intent;
import android.content.ContentResolver;
import android.database.Cursor;
import android.net.Uri;
import android.provider.DocumentsContract;
import java.io.*;
import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.util.*;
import org.json.JSONObject;
import io.flutter.embedding.engine.plugins.FlutterPlugin;
import io.flutter.embedding.engine.plugins.activity.ActivityAware;
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding;
import io.flutter.plugin.common.MethodCall;
import io.flutter.plugin.common.MethodChannel;
import io.flutter.plugin.common.PluginRegistry;

public final class EpistemeStoragePlugin implements FlutterPlugin, ActivityAware,
    MethodChannel.MethodCallHandler, PluginRegistry.ActivityResultListener {
  private static final int PICK = 48151, AUDIO = 48152;
  private static final String PREFIX = "episteme-data-";
  private static final Object MUTEX = new Object();
  private static EpistemeStoragePlugin owner;
  private static final java.util.concurrent.ExecutorService IO=java.util.concurrent.Executors.newSingleThreadExecutor();
  private Context context;
  private MethodChannel channel;
  private ActivityPluginBinding binding;
  private MethodChannel.Result pending;
  @Override public void onAttachedToEngine(FlutterPluginBinding b) {
    context=b.getApplicationContext();
    channel=new MethodChannel(b.getBinaryMessenger(), "episteme/storage");
    channel.setMethodCallHandler(this);
  }
  @Override public void onDetachedFromEngine(FlutterPluginBinding b) {
    channel.setMethodCallHandler(null); IO.execute(this::release);
  }
  @Override public void onAttachedToActivity(ActivityPluginBinding b) {binding=b;b.addActivityResultListener(this);}
  @Override public void onReattachedToActivityForConfigChanges(ActivityPluginBinding b) {onAttachedToActivity(b);}
  @Override public void onDetachedFromActivityForConfigChanges() {if(binding!=null)binding.removeActivityResultListener(this);binding=null;}
  @Override public void onDetachedFromActivity() {onDetachedFromActivityForConfigChanges();if(pending!=null){pending.success(null);pending=null;}}
  private void release(){synchronized(MUTEX){if(owner==this)owner=null;}}
  private void requireLock(){synchronized(MUTEX){if(owner!=this)throw new IllegalStateException("Storage session is not locked");}}
  private android.content.SharedPreferences prefs(){return context.getSharedPreferences("episteme_storage_pointer",Context.MODE_PRIVATE);}
  private ContentResolver resolver(){return context.getContentResolver();}
  private Uri tree(String value){Uri u=Uri.parse(value);if(!"content".equals(u.getScheme())||!"com.android.externalstorage.documents".equals(u.getAuthority())||u.getPathSegments().isEmpty()||!"tree".equals(u.getPathSegments().get(0)))throw new IllegalArgumentException("Choose a local internal-storage or SD-card folder, not a cloud folder.");return u;}
  private Uri root(Uri t){return DocumentsContract.buildDocumentUriUsingTree(t,DocumentsContract.getTreeDocumentId(t));}
  private static final class Entry { final Uri uri; final long gen; Entry(Uri u,long g){uri=u;gen=g;} }
  private List<Entry> entries(Uri t) throws Exception {
    List<Entry> out=new ArrayList<>();
    Uri children=DocumentsContract.buildChildDocumentsUriUsingTree(t,DocumentsContract.getTreeDocumentId(t));
    try(Cursor c=resolver().query(children,new String[]{DocumentsContract.Document.COLUMN_DOCUMENT_ID,DocumentsContract.Document.COLUMN_DISPLAY_NAME},null,null,null)){
      if(c==null)throw new IOException("Selected folder cannot be read");
      while(c.moveToNext()) {String name=c.getString(1);if(name==null||!name.matches("episteme-data-[0-9]+\\.json"))continue;
        long g=Long.parseLong(name.substring(PREFIX.length(),name.length()-5));out.add(new Entry(DocumentsContract.buildDocumentUriUsingTree(t,c.getString(0)),g));}
    }
    out.sort((a,b)->Long.compare(b.gen,a.gen));return out;
  }
  private String digest(String s) throws Exception {byte[] d=MessageDigest.getInstance("SHA-256").digest(s.getBytes(StandardCharsets.UTF_8));StringBuilder b=new StringBuilder();for(byte x:d)b.append(String.format(Locale.ROOT,"%02x",x&255));return b.toString();}
  private String readEntry(Entry e) throws Exception {
    try(InputStream in=resolver().openInputStream(e.uri);ByteArrayOutputStream out=new ByteArrayOutputStream()){
      if(in==null)throw new IOException("Unable to read storage file");byte[] b=new byte[8192];int n;while((n=in.read(b))!=-1){out.write(b,0,n);if(out.size()>64*1024*1024)throw new IOException("Storage file too large");}
      JSONObject j=new JSONObject(new String(out.toByteArray(),StandardCharsets.UTF_8));String payload=j.getString("payload");if(!digest(payload).equals(j.getString("sha256")))throw new IOException("Storage checksum mismatch");return payload;
    }
  }
  private String read(Uri t) throws Exception {
    List<Entry> files=entries(t);if(files.isEmpty())return null;
    // Never silently replace damaged data with an empty database.
    // A prior intact generation remains recoverable after interrupted writes.
    Exception last=null;for(Entry e:files){try{return readEntry(e);}catch(Exception x){last=x;}}
    throw new IOException("No intact Episteme data file in this folder",last);
  }
  private void write(Uri t,String payload) throws Exception {
    if(payload.getBytes(StandardCharsets.UTF_8).length>30*1024*1024)throw new IOException("Episteme data exceeds the current 30 MB storage limit");
    List<Entry> old=entries(t);long gen=Math.max(System.currentTimeMillis(),old.isEmpty()?1:old.get(0).gen+1);
    Uri doc=DocumentsContract.createDocument(resolver(),root(t),"application/json",PREFIX+gen+".json");
    if(doc==null)throw new IOException("Cannot create file in selected folder");
    try{
      JSONObject envelope=new JSONObject();envelope.put("sha256",digest(payload));envelope.put("payload",payload);
      try(OutputStream out=resolver().openOutputStream(doc,"w")){if(out==null)throw new IOException("Cannot write storage file");out.write(envelope.toString().getBytes(StandardCharsets.UTF_8));out.flush();}
      if(!payload.equals(readEntry(new Entry(doc,gen))))throw new IOException("Storage verification failed");
    }catch(Exception e){try{DocumentsContract.deleteDocument(resolver(),doc);}catch(Exception ignored){}throw e;}
    // Commit verified generation first; prune only owned files afterwards.
    boolean clean=true;for(Entry e:old){try{if(!DocumentsContract.deleteDocument(resolver(),e.uri))clean=false;}catch(Exception ignored){clean=false;}}
    if(!clean)throw new IOException("New data was saved, but old generation files could not be deleted. Check the selected folder.");
  }
  @Override public void onMethodCall(MethodCall c,MethodChannel.Result r){
    if(Arrays.asList("read","write","remove").contains(c.method)){IO.execute(()->handle(c,r));return;}
    handle(c,r);
  }
  private void handle(MethodCall c,MethodChannel.Result r){
    try{
      switch(c.method){
        case "syncAlarms":
          List<?> alarms=c.argument("alarms");Boolean enabled=c.argument("notifications");
          EpistemeAlarmReceiver.sync(context,alarms==null?Collections.emptyList():alarms,Boolean.TRUE.equals(enabled));r.success(null);return;
        case "exactAlarmSettings":
          if(binding==null)throw new IllegalStateException("Open alarm settings from the app");
          if(android.os.Build.VERSION.SDK_INT>=31&&!EpistemeAlarmReceiver.exactAllowed(context)){
            binding.getActivity().startActivity(new Intent(android.provider.Settings.ACTION_REQUEST_SCHEDULE_EXACT_ALARM,Uri.parse("package:"+context.getPackageName())));
          }r.success(null);return;
        case "stopAlarm": context.stopService(new Intent(context,EpistemeAlarmService.class));r.success(null);return;
        case "alarmStatus": r.success(EpistemeAlarmReceiver.exactAllowed(context));return;
        case "chooseAudio":
          if(binding==null||pending!=null)throw new IllegalStateException("Audio selection requires the open app");
          Intent audio=new Intent(Intent.ACTION_OPEN_DOCUMENT).setType("audio/*").addCategory(Intent.CATEGORY_OPENABLE);
          audio.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION|Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION);
          pending=r;try{binding.getActivity().startActivityForResult(audio,AUDIO);}catch(Exception e){pending=null;throw e;}return;
        case "schedule": Number at=c.argument("next");EpistemeJobService.schedule(context,at==null?System.currentTimeMillis()+1000:at.longValue());r.success(null);return;
        case "appSettings":
          if(binding==null)throw new IllegalStateException("Open app settings from the app");
          binding.getActivity().startActivity(new Intent(android.provider.Settings.ACTION_APPLICATION_DETAILS_SETTINGS,Uri.parse("package:"+context.getPackageName())));r.success(null);return;
        case "open":
          if(binding==null)throw new IllegalStateException("Open storage from the app");
          String selected=prefs().getString("tree",null);if(selected==null)throw new IOException("No folder selected");
          Uri folder=root(tree(selected));
          Intent view=new Intent(Intent.ACTION_VIEW).setDataAndType(folder,DocumentsContract.Document.MIME_TYPE_DIR).addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION);
          try{binding.getActivity().startActivity(view);}catch(android.content.ActivityNotFoundException ex){
            Intent browse=new Intent(Intent.ACTION_OPEN_DOCUMENT).setType("*/*").addCategory(Intent.CATEGORY_OPENABLE);
            if(android.os.Build.VERSION.SDK_INT>=26)browse.putExtra(DocumentsContract.EXTRA_INITIAL_URI,folder);
            binding.getActivity().startActivity(browse);
          }
          r.success(null);return;
        case "get": r.success(prefs().getString("tree",null));return;
        case "choose":
          if(binding==null||pending!=null)throw new IllegalStateException("Folder selection requires the open app");
          Intent i=new Intent(Intent.ACTION_OPEN_DOCUMENT_TREE);i.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION|Intent.FLAG_GRANT_WRITE_URI_PERMISSION|Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION|Intent.FLAG_GRANT_PREFIX_URI_PERMISSION);
          pending=r;try{binding.getActivity().startActivityForResult(i,PICK);}catch(Exception e){pending=null;throw e;}return;
        case "acquire": synchronized(MUTEX){if(owner==null){owner=this;r.success(true);}else r.success(false);}return;
        case "release": release();r.success(null);return;
        case "read": requireLock();r.success(read(tree(c.argument("uri"))));return;
        case "write": requireLock();write(tree(c.argument("uri")),c.argument("data"));r.success(null);return;
        case "activate": requireLock();String v=c.argument("uri");tree(v);if(!prefs().edit().putString("tree",v).commit())throw new IOException("Cannot retain storage location");r.success(null);return;
        case "remove": requireLock();for(Entry e:entries(tree(c.argument("uri")))){if(!DocumentsContract.deleteDocument(resolver(),e.uri))throw new IOException("Could not remove old Episteme file");}r.success(null);return;
        default:r.notImplemented();
      }
    }catch(Exception e){r.error("storage",e.getMessage(),null);}
  }
  @Override public boolean onActivityResult(int request,int result,Intent data){
    if(request!=PICK&&request!=AUDIO)return false;MethodChannel.Result r=pending;pending=null;if(r==null)return true;
    if(result!=Activity.RESULT_OK||data==null||data.getData()==null){r.success(null);return true;}
    if(request==AUDIO){
      try{
        Uri u=data.getData();String name="";
        try(Cursor cursor=resolver().query(u,new String[]{android.provider.OpenableColumns.DISPLAY_NAME},null,null,null)){if(cursor!=null&&cursor.moveToFirst())name=cursor.getString(0);}
        String mime=resolver().getType(u);
        if(!"audio/mpeg".equals(mime)&&(name==null||!name.toLowerCase(Locale.ROOT).endsWith(".mp3")))throw new IOException("Choose an MP3 audio file.");
        if((data.getFlags()&Intent.FLAG_GRANT_READ_URI_PERMISSION)==0)throw new IOException("Audio read permission unavailable");
        resolver().takePersistableUriPermission(u,Intent.FLAG_GRANT_READ_URI_PERMISSION);
        Map<String,String> resultMap=new HashMap<>();resultMap.put("uri",u.toString());resultMap.put("name",name==null?"Selected MP3":name);r.success(resultMap);
      }catch(Exception e){r.error("audio",e.getMessage(),null);}return true;
    }
    try{Uri u=tree(data.getData().toString());int flags=data.getFlags()&(Intent.FLAG_GRANT_READ_URI_PERMISSION|Intent.FLAG_GRANT_WRITE_URI_PERMISSION);if(flags!=(Intent.FLAG_GRANT_READ_URI_PERMISSION|Intent.FLAG_GRANT_WRITE_URI_PERMISSION))throw new IOException("Folder must permit both reading and writing");resolver().takePersistableUriPermission(u,flags);r.success(u.toString());}catch(Exception e){r.error("storage",e.getMessage(),null);}return true;
  }
}
