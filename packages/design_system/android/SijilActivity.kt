package iq.sijil.common

import android.content.*
import android.net.Uri
import android.database.MatrixCursor
import android.os.ParcelFileDescriptor
import android.provider.OpenableColumns
import android.graphics.*
import android.graphics.pdf.PdfRenderer
import android.system.Os
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.*
import java.util.UUID

class StatementProvider : ContentProvider() {
    companion object {
        @Volatile var current: Pair<String, ByteArray>? = null
    }
    override fun onCreate() = true
    override fun getType(uri: Uri) = "application/pdf"
    override fun insert(uri: Uri, v: ContentValues?) = null
    override fun update(uri: Uri, v: ContentValues?, s: String?, a: Array<String>?) = 0
    override fun delete(uri: Uri, s: String?, a: Array<String>?) = 0
    override fun query(uri: Uri, p: Array<String>?, s: String?, a: Array<String>?, o: String?): MatrixCursor {
        val cursor = MatrixCursor(arrayOf(OpenableColumns.DISPLAY_NAME, OpenableColumns.SIZE))
        current?.takeIf { it.first == uri.path }?.let {
            cursor.addRow(arrayOf("Sijil.pdf", it.second.size))
        }
        return cursor
    }
    override fun openFile(uri: Uri, mode: String): ParcelFileDescriptor {
        val bytes = current?.takeIf { it.first == uri.path && mode == "r" }?.second ?: throw FileNotFoundException()
        return openPipeHelper(uri, getType(uri), null, bytes) { fd, _, _, _, data ->
            runCatching { ParcelFileDescriptor.AutoCloseOutputStream(fd).use { it.write(data) } }
        }
    }
}

open class SijilActivity : FlutterActivity() {
    private var effects:SijilEffects?=null
    private data class Update(val url:String,val sha:String,val target:Long,val bytes:Long,val asset:Long,val result:MethodChannel.Result) {
        @Volatile var cancelled = false
    }
    private var progressChannel:MethodChannel?=null
    private fun installedCode():Long{
        @Suppress("DEPRECATION") val info=packageManager.getPackageInfo(packageName,0)
        @Suppress("DEPRECATION") return if(android.os.Build.VERSION.SDK_INT>=28)info.longVersionCode else info.versionCode.toLong()
    }
    private fun progress(phase:String,done:Long,total:Long){runOnUiThread{progressChannel?.invokeMethod("progress",mapOf("phase" to phase,"done" to done,"total" to total))}}
    private var update:Update?=null
    private val cues by lazy { MeetingCues(applicationContext) }
    private val callAudio by lazy { GroupAudio(this) }
    private val conversation by lazy { ConversationTools(this) }
    private val gate by lazy { DeviceLock(this) }
    private var picking:MethodChannel.Result?=null
    private fun pick(photo:Boolean,result:MethodChannel.Result, chat:Boolean=false){
        if(picking!=null){result.error("busy","الاختيار مفتوح",null);return}
        val intent=if(photo) {
            val picker=Intent("android.provider.action.PICK_IMAGES").apply { type="image/*" }
            if(android.os.Build.VERSION.SDK_INT>=33 || picker.resolveActivity(packageManager)!=null) picker
            else Intent(Intent.ACTION_PICK,android.provider.MediaStore.Images.Media.EXTERNAL_CONTENT_URI)
        } else Intent(Intent.ACTION_PICK).apply{
            type=android.provider.ContactsContract.CommonDataKinds.Phone.CONTENT_TYPE
        }
        picking=result
        try{startActivityForResult(intent,if(chat)831 else if(photo)826 else 825)}
        catch(e:Exception){picking=null;throw e}
    }

    private var chatCapture=false
    private fun camera(result:MethodChannel.Result,chat:Boolean=false) {
        if(picking!=null){result.error("busy","الاختيار مفتوح",null);return}
        chatCapture=chat
        picking=result
        // Both builds declare camera access for meetings.
        if(checkSelfPermission(android.Manifest.permission.CAMERA)!=android.content.pm.PackageManager.PERMISSION_GRANTED) {
            requestPermissions(arrayOf(android.Manifest.permission.CAMERA),829)
        } else openCamera()
    }
    private fun openCamera() {
        try { startActivityForResult(Intent(android.provider.MediaStore.ACTION_IMAGE_CAPTURE),830) }
        catch(_:Exception){picking?.error("camera","تعذّر فتح الكاميرا",null);picking=null}
    }

    private fun selected(uri:Uri,photo:Boolean,chat:Boolean=false):String?{
        require(uri.scheme=="content")
        if(!photo){
            val column=android.provider.ContactsContract.CommonDataKinds.Phone.NUMBER
            return contentResolver.query(uri,arrayOf(column),null,null,null)?.use{
                if(it.moveToFirst()) it.getString(0) else null
            }
        }
        val opts=BitmapFactory.Options().apply{inJustDecodeBounds=true}
        contentResolver.openInputStream(uri)!!.use{BitmapFactory.decodeStream(it,null,opts)}
        require(opts.outWidth in 1..30000 && opts.outHeight in 1..30000)
        while(maxOf(opts.outWidth,opts.outHeight)/opts.inSampleSize.coerceAtLeast(1)>768)
            opts.inSampleSize=opts.inSampleSize.coerceAtLeast(1)*2
        opts.inJustDecodeBounds=false
        val bitmap=contentResolver.openInputStream(uri)!!.use{BitmapFactory.decodeStream(it,null,opts)}!!
        val orientation=runCatching{contentResolver.openInputStream(uri)!!.use{
            android.media.ExifInterface(it).getAttributeInt("Orientation",1)
        }}.getOrDefault(1)
        if(chat){
            val mat=Matrix().apply {
                postRotate(when(orientation){3,4->180f;5,6->90f;7,8->270f;else->0f})
                if(orientation in listOf(2,4,5,7))postScale(-1f,1f)
            }
            val full=Bitmap.createBitmap(bitmap,0,0,bitmap.width,bitmap.height,mat,true)
            val out=ByteArrayOutputStream()
            full.compress(Bitmap.CompressFormat.JPEG,84,out)
            if(out.size()>650000){out.reset();full.compress(Bitmap.CompressFormat.JPEG,60,out)}
            require(out.size()<=650000)
            return android.util.Base64.encodeToString(out.toByteArray(),android.util.Base64.NO_WRAP)
        }
        return portrait(bitmap,orientation)
    }
    private fun jpeg(b:Bitmap):String {
        val out=ByteArrayOutputStream()
        b.compress(Bitmap.CompressFormat.JPEG,87,out)
        require(out.size()<=650000)
        return android.util.Base64.encodeToString(out.toByteArray(),android.util.Base64.NO_WRAP)
    }
    private fun portrait(bitmap:Bitmap, orientation:Int):String {
        val side=minOf(bitmap.width,bitmap.height)
        val transform=Matrix().apply{
            setScale(160f/side,160f/side)
            postRotate(when(orientation){3,4->180f;5,6->90f;7,8->270f;else->0f})
            if(orientation in listOf(2,4,5,7))postScale(-1f,1f)
        }
        val thumb=Bitmap.createBitmap(bitmap,(bitmap.width-side)/2,(bitmap.height-side)/2,side,side,transform,true)
        val out=ByteArrayOutputStream()
        thumb.compress(Bitmap.CompressFormat.JPEG,78,out)
        if(out.size()>24576){out.reset();thumb.compress(Bitmap.CompressFormat.JPEG,55,out)}
        return android.util.Base64.encodeToString(out.toByteArray(),android.util.Base64.NO_WRAP)
    }

    private var inviteChannel: MethodChannel? = null
    private var pendingLink: String? = null
    private var roomTap: String? = null
    private fun receiveLink(source: Intent?) {
        source?.getStringExtra("sijilRoom")?.takeIf{it.length==36}?.let { roomTap=it }
        source?.removeExtra("sijilRoom")
        if (source?.action != Intent.ACTION_VIEW) return
        val link = source.dataString?.takeIf { it.length <= 256 } ?: return
        source.data = null
        pendingLink = link
        inviteChannel?.invokeMethod("available", null)
    }
    override fun onNewIntent(intent: Intent) {
        receiveLink(intent)
        super.onNewIntent(intent)
    }
    private fun scan(camera: Boolean, result: MethodChannel.Result) {
        require(packageName == "iq.sijil.worker" && picking == null)
        val scanner = if (camera) Intent("com.google.zxing.client.android.SCAN").apply {
            setClassName(packageName, "com.journeyapps.barcodescanner.CaptureActivity")
            putExtra("SCAN_FORMATS", "QR_CODE")
            putExtra("PROMPT_MESSAGE", "وجّه الكاميرا نحو باركود دخول العامل")
            putExtra("BEEP_ENABLED", false)
            putExtra("ORIENTATION_LOCKED", false)
        } else Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
            type = "image/*"
            addCategory(Intent.CATEGORY_OPENABLE)
        }
        picking = result
        try { startActivityForResult(scanner, if (camera) 827 else 828) }
        catch (e: Exception) { picking = null; throw e }
    }

    private fun shareLogin(args:Map<*,*>){
        require(packageName=="iq.sijil.manager")
        val number=args["number"] as String
        require(number.isEmpty()||number.matches(Regex("[1-9][0-9]{7,14}")))
        val whatsapp = listOf("com.whatsapp", "com.whatsapp.w4b")
        if (number.isNotEmpty() && args["attach"] != true && args["png"] == null) {
            val text = args["text"] as String
            for (pkg in whatsapp) {
                for (custom in listOf(false, true)) {
                    try {
                        startActivity(loginTextIntent(number, text, custom).setPackage(pkg))
                        return
                    } catch (_: ActivityNotFoundException) {}
                }
            }
            throw ActivityNotFoundException("WhatsApp unavailable")
        }
        val intent = if (args["attach"] == true) {
            val name = updateName(args["pkg"] as String)
            apkShareIntent(Uri.parse("content://$packageName.updates/$name"))
        } else Intent(Intent.ACTION_SEND).apply {
            type = "text/plain"
            putExtra(Intent.EXTRA_TEXT, args["text"] as String)
            val png = args["png"] as? ByteArray
            if (png != null) {
                val uri = InviteProvider.grant(this@SijilActivity, png)
                type = "image/png"
                putExtra(Intent.EXTRA_STREAM, uri)
                clipData = ClipData.newUri(contentResolver, "sijil-qr", uri)
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            }
        }
        if (number.isNotEmpty() || args["attach"] == true) {
            // Some versions accept this recipient hint and some open a picker.
            for(pkg in whatsapp){
                try{
                    startActivity(addressWhatsApp(intent, number, pkg))
                    return
                }catch(_:ActivityNotFoundException){}
            }
        }
        // Never hand an addressed APK or credential message to another app.
        if (number.isNotEmpty() && args["png"] == null)
            throw ActivityNotFoundException("WhatsApp unavailable")
        startActivity(Intent.createChooser(intent,"اختر المستلم"))
    }


    // Flutter delegates SystemSound.click to decorView.playSoundEffect. Keep
    // that view muted, without changing the device's system-wide sound settings.
    private fun mutePlatformClick(){window.decorView.isSoundEffectsEnabled=false}
    private fun queuePush(){val app=applicationContext;SijilRuntime.io.execute{runCatching{SijilPush.schedule(app)}}}
    override fun onResume() {
        val app = applicationContext
        super.onResume()
        mutePlatformClick()
        CallAlerts.resumed(this)
        if (inBackground && activeEndpoint!=null) CallHealth.mark(this,CallHealth.Phase.AUDIO)
        inBackground=false
        SijilRuntime.io.execute { runCatching { SijilPush.onResume(app) } }
    }
    override fun onRequestPermissionsResult(requestCode:Int,permissions:Array<out String>,grantResults:IntArray){
        super.onRequestPermissionsResult(requestCode,permissions,grantResults)
        if(requestCode in 835..838)conversation.granted(requestCode,grantResults.firstOrNull()==android.content.pm.PackageManager.PERMISSION_GRANTED)
        if(requestCode==822)queuePush()
        if(requestCode==829 && picking!=null){
            if(grantResults.firstOrNull()==android.content.pm.PackageManager.PERMISSION_GRANTED)openCamera()
            else {picking?.error("camera","اسمح بالكاميرا أو اختر من الاستوديو",null);picking=null}
        }
    }
    override fun onPause(){CallAlerts.paused();RoomSound.stop();effects?.stopTouch();super.onPause()}
    override fun onWindowFocusChanged(hasFocus:Boolean){
        super.onWindowFocusChanged(hasFocus)
        mutePlatformClick()
        if(!hasFocus)effects?.stopTouch()
    }
    // Only the activity that opened this endpoint can stop its service. An
    // old Flutter route may finish after a new invitation has already arrived.
    private var inBackground=false
    private var activeEndpoint: String? = null
    private fun owns(endpoint: String?) = endpoint != null && endpoint == activeEndpoint
    private fun endMeeting(serviceLost: Boolean=false) {
        if (activeEndpoint==null) return
        CallHealth.mark(this,CallHealth.Phase.END)
        activeEndpoint=null
        CallAlerts.busy=false
        runCatching { cues.close() }
        runCatching { callAudio.close() }
        if (!serviceLost) runCatching { MeetingService.end(this) }
        CallHealth.mark(this,null)
    }
    override fun onStop(){
        inBackground=true
        if (activeEndpoint!=null) {
            CallHealth.mark(this,CallHealth.Phase.BACKGROUND)
            runCatching { callAudio.camera(false) }
        }
        gate.cancel()
        conversation.close()
        super.onStop()
    }
    override fun onDestroy(){
        endMeeting()
        network?.let { runCatching { getSystemService(android.net.ConnectivityManager::class.java)?.unregisterNetworkCallback(it) } }
        network=null
        update?.cancelled=true;update=null;effects?.release();effects=null;progressChannel=null;super.onDestroy()}

    private fun background(result:MethodChannel.Result, executor:java.util.concurrent.Executor = SijilRuntime.io, work:()->Any?){
        executor.execute{
            try{val value=work();runOnUiThread{result.success(value)}}
            catch(_:Exception){runOnUiThread{result.error("runtime","تعذر إكمال العملية على هذا الجهاز",null)}}
        }
    }
    private fun finishUpdate(request:Update,code:String?=null,message:String?=null){
        if(update!==request)return
        update=null
        if(code==null)request.result.success(null)else request.result.error(code,message,null)
    }
    @Suppress("DEPRECATION")
    override fun onActivityResult(requestCode:Int,resultCode:Int,data:Intent?){
        super.onActivityResult(requestCode,resultCode,data)
        if(requestCode==830){
            val reply=picking?:return
            picking=null
            val bitmap=data?.extras?.get("data") as? Bitmap
            if(resultCode!=RESULT_OK)reply.success(null)
            else if(bitmap==null)reply.error("camera","تعذر قراءة الصورة",null)
            else {
                val chat=chatCapture
                background(reply){if(chat)jpeg(bitmap) else portrait(bitmap,1)}
            }
            return
        }
        if (requestCode == 827 || requestCode == 828) {
            val reply = picking ?: return
            picking = null
            val uri = data?.data
            when {
                data?.getBooleanExtra("MISSING_CAMERA_PERMISSION", false) == true ->
                    reply.error("camera", "اسمح بالكاميرا أو اختر صورة", null)
                resultCode != RESULT_OK -> reply.success(null)
                requestCode == 827 -> reply.success(data?.getStringExtra("SCAN_RESULT") ?: "")
                uri == null -> reply.success(null)
                else -> background(reply) { InviteProvider.decode(applicationContext, uri) }
            }
            return
        }
        if(requestCode==825||requestCode==826||requestCode==831){
            val reply=picking?:return
            picking=null
            val uri=data?.data
            if(resultCode!=RESULT_OK||uri==null)reply.success(null)
            else background(reply){selected(uri,requestCode!=825,requestCode==831)}
            return
        }
        val request=update?:return
        if(requestCode==824){
            val actual=installedCode()
            if(actual>=request.target)finishUpdate(request)
            else {
                getSharedPreferences("sijil_update", Context.MODE_PRIVATE).edit().remove("pending").apply()
                finishUpdate(request,"install","لم يكتمل التثبيت. بقيت نسختك الحالية محفوظة.")
            }
            return
        }
        if(requestCode!=823)return
        if(android.os.Build.VERSION.SDK_INT<26||packageManager.canRequestPackageInstalls()){
            beginDownload(request)
        }else finishUpdate(request,"permission","لم يُمنح إذن تثبيت التحديث. يمكنك المحاولة مرة أخرى.")
    }
    private fun beginDownload(request: Update) {
        val app = applicationContext
        Thread {
            try {
                SijilUpdater.download(app, request.url, request.sha, request.target,
                    request.bytes, request.asset) { phase, done, total ->
                    if (request.cancelled) throw UpdateError("cancelled")
                    progress(phase, done, total)
                }
                runOnUiThread {
                    if (update !== request || request.cancelled) return@runOnUiThread
                    if (isFinishing || isDestroyed || !SijilRuntime.visible) {
                        finishUpdate(request, "saved", "التحديث جاهز. اضغط تثبيت للمتابعة.")
                    } else launchInstaller(request)
                }
            } catch (e: Exception) {
                val code = when (e) {
                    is UpdateError -> e.reason
                    is javax.net.ssl.SSLException -> "tls"
                    is FileNotFoundException -> "storage"
                    is IOException -> "network"
                    else -> "archive"
                }
                runOnUiThread { finishUpdate(request, code, null) }
            }
        }.start()
    }

    @Suppress("DEPRECATION")
    private fun launchInstaller(request: Update) {
        if (installedCode() >= request.target) return finishUpdate(request)
        val uri = Uri.parse("content://$packageName.updates/update.apk")
        try {
            progress("install", request.bytes, request.bytes)
            val intent = Intent(Intent.ACTION_INSTALL_PACKAGE, uri)
                .putExtra(Intent.EXTRA_RETURN_RESULT, true)
                .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            try {
                startActivityForResult(intent, 824)
            } catch (_: ActivityNotFoundException) {
                startActivityForResult(Intent(Intent.ACTION_VIEW)
                    .setDataAndType(uri, "application/vnd.android.package-archive")
                    .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION), 824)
            }
            getSharedPreferences("sijil_update", Context.MODE_PRIVATE).edit()
                .putLong("pending", request.target).apply()
        } catch (_: Exception) {
            finishUpdate(request, "installer", "تعذر فتح مثبّت التطبيقات")
        }
    }

    @Suppress("DEPRECATION")
    private fun requestUpdate(request:Update){
        if(update!=null){request.result.error("busy","التحديث جارٍ بالفعل",null);return}
        update=request
        try{
            if(android.os.Build.VERSION.SDK_INT>=26&&!packageManager.canRequestPackageInstalls()){
                startActivityForResult(Intent(android.provider.Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,Uri.parse("package:$packageName")),823)
            }else beginDownload(request)
        }catch(_:Exception){finishUpdate(request,"permission","تعذر فتح إعدادات تثبيت التحديث")}
    }

    private var network: android.net.ConnectivityManager.NetworkCallback? = null
    private fun watchNetwork(engine: FlutterEngine) {
        val channel = MethodChannel(engine.dartExecutor.binaryMessenger,"iq.sijil/network")
        val callback = object: android.net.ConnectivityManager.NetworkCallback() {
            override fun onCapabilitiesChanged(n: android.net.Network, caps: android.net.NetworkCapabilities) {
                if (caps.hasCapability(android.net.NetworkCapabilities.NET_CAPABILITY_VALIDATED))
                    runOnUiThread { if (!isDestroyed) channel.invokeMethod("online", null) }
            }
            override fun onLost(n: android.net.Network) {
                runOnUiThread { if (!isDestroyed) channel.invokeMethod("offline", null) }
            }
        }
        getSystemService(android.net.ConnectivityManager::class.java)?.registerDefaultNetworkCallback(callback)
        network=callback
    }
    override fun configureFlutterEngine(engine: FlutterEngine) {
        super.configureFlutterEngine(engine)
        engine.platformViewsController.registry.registerViewFactory("sijil/meeting",
            object:io.flutter.plugin.platform.PlatformViewFactory(io.flutter.plugin.common.StandardMessageCodec.INSTANCE) {
                override fun create(context:Context,viewId:Int,args:Any?):io.flutter.plugin.platform.PlatformView {
                    val endpoint=args as String
                    // An unavailable EGL surface must not end the audio session.
                    val surface=runCatching {
                        val renderer=org.webrtc.SurfaceViewRenderer(context)
                        try {
                            callAudio.attach(endpoint,renderer)
                            renderer
                        } catch(e:Throwable) {
                            callAudio.detach(endpoint,renderer)
                            throw e
                        }
                    }.getOrNull()
                    val view=surface ?: android.view.View(context)
                    return object:io.flutter.plugin.platform.PlatformView {
                        override fun getView():android.view.View=view
                        override fun dispose(){if(surface!=null)callAudio.detach(endpoint,surface)}
                    }
                }
            })
        runCatching { watchNetwork(engine) }
        run {
            receiveLink(intent)
            inviteChannel = MethodChannel(engine.dartExecutor.binaryMessenger, "iq.sijil/invite").apply {
                setMethodCallHandler { call, result ->
                    if (call.method != "take") result.notImplemented()
                    else {
                        val value = pendingLink
                        pendingLink = null
                        result.success(value)
                    }
                }
            }
        }
        progressChannel=MethodChannel(engine.dartExecutor.binaryMessenger,"iq.sijil/update_progress")
        effects=runCatching{SijilEffects(this)}.getOrNull()
        mutePlatformClick()
        val app=applicationContext
        SijilRuntime.io.execute{runCatching{SijilRuntime.channel(app)}}
        MethodChannel(engine.dartExecutor.binaryMessenger,"iq.sijil/runtime").setMethodCallHandler { call,result ->
          try {
            when(call.method){
              "invitePng" -> background(result) { InviteProvider.png(call.arguments as String) }
              "scanInvite" -> scan(call.arguments == "camera", result)
              "localLock"->background(result){gate.run(call.argument<String>("method")!!,call.arguments as Map<*,*>)}
              "authenticate"->gate.authenticate(result)
              "cancelAuth"->{gate.cancel();result.success(null)}
              "contacts"->conversation.request(835,result)
              "chatPhoto"->if(call.arguments=="camera") camera(result,true) else pick(true,result,true)
              "rotatePhoto"->background(result){
                  val raw=android.util.Base64.decode(call.arguments as String,android.util.Base64.DEFAULT)
                  require(raw.size<=650000)
                  val src=BitmapFactory.decodeByteArray(raw,0,raw.size)!!
                  jpeg(Bitmap.createBitmap(src,0,0,src.width,src.height,Matrix().apply{postRotate(90f)},true))
              }
              "viewingRoom"->{CallAlerts.room=call.arguments as String;result.success(null)}
              "takeChat"->{
                  val token=roomTap
                  roomTap=null
                  if(token==null)result.success(null)
                  else background(result){synchronized(SijilRuntime){RoomSound.take(app,token,call.arguments as String)}}
              }
              "takeAnswer"->result.success(synchronized(SijilRuntime){CallAlerts.take(app,call.arguments as String)})
              "minimizeMeeting"->{if(CallAlerts.busy)moveTaskToBack(true);result.success(null)}
              "callHealth"->background(result){CallHealth.report(app)}
              "callPermission"->conversation.request(837,result)
              "callStart"->{
                  val data=call.arguments as Map<*,*>
                  val endpoint=(data["endpoint"] as String).also { require(it.isNotBlank()) }
                  check(SijilRuntime.visible && !CallAlerts.busy && !isFinishing && !isDestroyed)
                  conversation.close()
                  try {
                      activeEndpoint=endpoint
                      CallHealth.mark(this,CallHealth.Phase.START)
                      CallAlerts.busy=true
                      // Load the native library before starting Android's
                      // foreground deadline. No remote is connected yet.
                      callAudio.start(data)
                      CallAlerts.dismiss(app,data["meeting"] as? String?:"")
                      MeetingService.begin(this) {
                          if (owns(endpoint)) endMeeting(serviceLost=true)
                      }
                      CallHealth.mark(this,CallHealth.Phase.AUDIO)
                      result.success(null)
                  } catch (e: Exception) { endMeeting(); throw e }
                    catch (_: LinkageError) { endMeeting(); result.error("voice_engine","تعذر تحميل محرك الصوت",null) }
                    catch (_: AssertionError) { endMeeting(); result.error("voice_engine","تعذر تشغيل محرك الصوت",null) }
              }
              "videoPermission"->conversation.request(838,result)
              "camera"->{
                  check(owns(call.argument<String>("endpoint")))
                  val enabled=call.argument<Boolean>("enabled")==true
                  callAudio.camera(enabled)
                  if (!inBackground) CallHealth.mark(this,if(enabled)CallHealth.Phase.VIDEO else CallHealth.Phase.AUDIO)
                  result.success(null)
              }
              "meters"->result.success(if(owns(call.arguments as? String)) callAudio.meters() else emptyMap<String,Double>())
              "callControl"->{
                  check(owns(call.argument<String>("endpoint")))
                  callAudio.controls(call.argument<Boolean>("mute")!!,call.argument<Boolean>("speaker")!!)
                  result.success(null)
              }
              "callSync"->{
                  val data=call.arguments as Map<*,*>
                  check(owns(data["endpoint"] as? String))
                  MeetingService.heartbeat()
                  val exchange=callAudio.exchange(data)
                  if(CallAlerts.busy)runCatching{cues.sync(data)}
                  result.success(exchange)
              }
              "phoneDial"->{
                  val number=call.arguments as String
                  require(number.matches(Regex("[+]?[0-9]{3,18}")))
                  startActivity(Intent(Intent.ACTION_DIAL,Uri.fromParts("tel",number,null)))
                  result.success(null)
              }
              "callEnd"->{if(owns(call.arguments as? String))endMeeting();result.success(null)}
              "voiceAmplitude"->result.success(conversation.amplitude())
              "recordVoice"->conversation.request(836,result)
              "finishVoice"->result.success(conversation.stopRecord(call.arguments==true))
              "waveform"->background(result,VoicePeaks.decoder){ VoicePeaks.read(app.cacheDir, call.arguments as ByteArray) }
              "adjustVoice"->{conversation.adjust(call.argument<String>("op")!!,call.argument<Number>("value")!!);result.success(null)}
              "voicePosition"->result.success(conversation.position())
              "playVoice"->result.success(conversation.play(call.arguments as ByteArray))
              "stopVoice"->{conversation.stopPlayback();result.success(null)}
              "pickPhoto"->if(call.arguments=="camera")camera(result) else pick(true,result)
              "shareLogin"->{
                  try { shareLogin(call.arguments as Map<*,*>); result.success(null) }
                  catch (_: ActivityNotFoundException) { result.error("whatsapp","تعذر فتح واتساب",null) }
              }
              "prepareShare"->{
                  val a=call.arguments as Map<*,*>
                  fun num(k:String)=(a[k] as Number).toLong()
                  Thread {
                      try{
                          SijilUpdater.download(app,a["url"] as String,a["sha"] as String,num("target"),
                              num("bytes"),num("asset"),a["pkg"] as String){phase,done,total->
                              runOnUiThread{progressChannel?.invokeMethod("shareProgress",mapOf("phase" to phase,"done" to done,"total" to total))}
                          }
                          runOnUiThread{result.success(null)}
                      }catch(_:Exception){runOnUiThread{result.error("apk","تعذر تجهيز نسخة موثوقة",null)}}
                  }.start()
              }
              "workLoad" -> background(result) { LocalWork.load(app, call.arguments as String) }
              "workSave" -> background(result) {
                  val args = call.arguments as List<*>
                  LocalWork.save(app, args[0] as String, args[1] as String, args[2] as Boolean)
                  null
              }
              "workClear" -> background(result) { LocalWork.clear(app, call.arguments as String); null }
              "loadSession"->background(result){SijilRuntime.load(app)}
              "saveSession"->{val value=call.arguments as String;background(result){SijilRuntime.save(app,value);null}}
              "clearSession"->background(result){SijilRuntime.clear(app);null}
              "sound"->{if((call.arguments as? String) in RoomSound.events)RoomSound.play(app,call.arguments as String) else effects?.play(call.arguments as String);result.success(null)}
              "observeInbox" -> {
                val inbox = call.arguments as Map<*, *>
                background(result) { SijilPush.observeInbox(app, inbox); null }
              }
              "testNotification" -> background(result) { SijilRuntime.testNotification(app) }
              "soundPreview"->{RoomSound.play(app,call.arguments as String,true);result.success(null)}
              "reconnectPush"->{
                  Thread {
                      val ok=runCatching {
                          if(!SijilPush.enabled(app))false else {
                              SijilPush.schedule(app,true)
                              SijilPush.register(app) && CallAlerts.status(app)["bound"]==true
                          }
                      }.getOrDefault(false)
                      runOnUiThread{ result.success(ok) }
                  }.start()
              }
              "backgroundSettings"->{
                  startActivity(Intent(android.provider.Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                      Uri.parse("package:$packageName")))
                  result.success(null)
              }
              "roomStatus"->result.success(CallAlerts.status(app))
              "roomPrefs"->{
                  val p=RoomSound.prefs(app)
                  val room=call.argument<String>("room").orEmpty()
                  val ed=p.edit()
                  call.argument<String>("profile")?.let{ed.putString("room_sound",it)}
                  call.argument<Boolean>("announce")?.let {ed.putBoolean("announce_join",it)}
                  if(call.argument<Boolean>("announce")==false || call.argument<String>("profile")=="off")cues.silence()
                  call.argument<Boolean>("ring")?.let{ed.putBoolean("ring_allowed",it)}
                  call.argument<Boolean>("night")?.let{ed.putBoolean("night_$room",it)}
                  call.argument<Boolean>("preview")?.let{ed.putBoolean("preview_$room",it)}
                  call.argument<String>("mode")?.let{
                     ed.putString("notices_$room",if(it=="hour")"all" else it)
                     ed.putLong("until_$room",if(it=="hour")System.currentTimeMillis()+3600000 else 0)
                  }
                  ed.apply()
                  result.success(CallAlerts.status(app)+mapOf("announce" to p.getBoolean("announce_join",true),"ring" to p.getBoolean("ring_allowed",true),
                    "night" to p.getBoolean("night_$room",false),"preview" to p.getBoolean("preview_$room",false),
                    "mode" to (if(p.getLong("until_$room",0)>System.currentTimeMillis())"hour" else p.getString("notices_$room","all"))))
              }
              "callSettings"->{
                  startActivity(CallAlerts.settings(this))
                  result.success(null)
              }
              "notificationSettings" -> {
                try {
                    startActivity(SijilRuntime.notificationSettings(app))
                } catch (_: ActivityNotFoundException) {
                    startActivity(Intent(android.provider.Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                        Uri.parse("package:$packageName")))
                }
                result.success(null)
              }
              "pushEnabled"->background(result){SijilPush.enabled(app)}
              "pushToggle"->{
                val enable=call.arguments==true
                if(enable && android.os.Build.VERSION.SDK_INT>=33 && checkSelfPermission(android.Manifest.permission.POST_NOTIFICATIONS)!=android.content.pm.PackageManager.PERMISSION_GRANTED){
                  requestPermissions(arrayOf(android.Manifest.permission.POST_NOTIFICATIONS),822)
                  result.error("permission","اسمح بالإشعارات ثم اضغط مرة أخرى",null)
                }else{background(result){SijilPush.setEnabled(app,enable);null}}
              }
              "notificationsPermission"->{
                if(android.os.Build.VERSION.SDK_INT>=33 && checkSelfPermission(android.Manifest.permission.POST_NOTIFICATIONS)!=android.content.pm.PackageManager.PERMISSION_GRANTED)
                  requestPermissions(arrayOf(android.Manifest.permission.POST_NOTIFICATIONS),822)
                result.success(null)
              }
              "version"->{
                @Suppress("DEPRECATION") val info=packageManager.getPackageInfo(packageName,0)
                result.success(mapOf("name" to info.versionName,"code" to if(android.os.Build.VERSION.SDK_INT>=28) info.longVersionCode else info.versionCode.toLong()))
              }
              "installStatus"->{
                 val p=getSharedPreferences("sijil_update",Context.MODE_PRIVATE)
                 val target=p.getLong("pending",0)
                 val actual=installedCode()
                 if(target>0&&actual>=target){p.edit().remove("pending").apply();result.success("تم تثبيت الإصدار الجديد بنجاح")}
                 else if(target>actual)result.success("التحديث السابق لم يكتمل • الإصدار المثبت: "+actual)
                 else result.success(null)
              }
              "openUpdate"->{
                try {
                    startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(browserUpdate(packageName)))
                        .addCategory(Intent.CATEGORY_BROWSABLE))
                    result.success(null)
                } catch (_: ActivityNotFoundException) { result.error("browser", null, null) }
              }
              "cancelUpdate"->{
                update?.let { it.cancelled=true;finishUpdate(it,"cancelled",null) }
                result.success(null)
              }
              "installUpdate"->requestUpdate(Update(call.argument<String>("url")!!,call.argument<String>("sha")!!,(call.argument<Number>("target")!!).toLong(),(call.argument<Number>("bytes")!!).toLong(),call.argument<Number>("asset")?.toLong() ?: 0L,result))
              else->result.notImplemented()
            }
          }catch(_:Exception){result.error("runtime","تعذر إكمال العملية على هذا الجهاز",null)}
        }

        MethodChannel(engine.dartExecutor.binaryMessenger, "iq.sijil/share").setMethodCallHandler { call, result ->
            if (call.method == "page") {
                Thread {
                    try {
                        val bytes = call.argument<ByteArray>("data")!!
                        val index = call.argument<Int>("index")!!
                        val mem = Os.memfd_create("statement", 0)
                        val parcel = try {
                            FileOutputStream(mem).apply { write(bytes); flush() }
                            ParcelFileDescriptor.dup(mem)
                        } finally { Os.close(mem) }
                        PdfRenderer(parcel).use { doc ->
                            doc.openPage(index).use { page ->
                                val bitmap = Bitmap.createBitmap(page.width * 2, page.height * 2, Bitmap.Config.ARGB_8888)
                                bitmap.eraseColor(Color.WHITE)
                                page.render(bitmap, null, null, PdfRenderer.Page.RENDER_MODE_FOR_DISPLAY)
                                val out = ByteArrayOutputStream()
                                bitmap.compress(Bitmap.CompressFormat.PNG, 100, out)
                                bitmap.recycle()
                                result.success(mapOf("image" to out.toByteArray(), "count" to doc.pageCount))
                            }
                        }
                    } catch (_: Throwable) { result.error("preview", null, null) }
                }.start()
            } else if (call.method == "clear") {
                StatementProvider.current = null
                result.success(null)
            } else {
                val send = Intent(Intent.ACTION_SEND)
                if (call.method == "pdf") {
                    val path = "/" + UUID.randomUUID() + "/Sijil.pdf"
                    StatementProvider.current = path to (call.arguments as ByteArray)
                    val uri = Uri.parse("content://$packageName.statements$path")
                    send.type = "application/pdf"
                    send.putExtra(Intent.EXTRA_STREAM, uri)
                    send.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                    window.decorView.postDelayed({
                        if (StatementProvider.current?.first == path) StatementProvider.current = null
                    }, 120000L)
                } else {
                    send.type = "text/plain"
                    send.putExtra(Intent.EXTRA_TEXT, call.arguments as String)
                }
                startActivity(Intent.createChooser(send, null))
                result.success(null)
            }
        }
    }
}
