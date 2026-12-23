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
    private data class Update(val url:String,val sha:String,val target:Long,val bytes:Long,val result:MethodChannel.Result)
    private var progressChannel:MethodChannel?=null
    private fun installedCode():Long{
        @Suppress("DEPRECATION") val info=packageManager.getPackageInfo(packageName,0)
        @Suppress("DEPRECATION") return if(android.os.Build.VERSION.SDK_INT>=28)info.longVersionCode else info.versionCode.toLong()
    }
    private fun progress(phase:String,done:Long,total:Long){runOnUiThread{progressChannel?.invokeMethod("progress",mapOf("phase" to phase,"done" to done,"total" to total))}}
    private var update:Update?=null

    // Flutter delegates SystemSound.click to decorView.playSoundEffect. Keep
    // that view muted, without changing the device's system-wide sound settings.
    private fun mutePlatformClick(){window.decorView.isSoundEffectsEnabled=false}
    private fun queuePush(){val app=applicationContext;SijilRuntime.io.execute{runCatching{SijilPush.schedule(app)}}}
    override fun onResume() {
        val app = applicationContext
        SijilRuntime.io.execute { runCatching { SijilPush.onResume(app) } }
        super.onResume()
        mutePlatformClick()
        SijilRuntime.visible = true
    }
    override fun onRequestPermissionsResult(requestCode:Int,permissions:Array<out String>,grantResults:IntArray){
        super.onRequestPermissionsResult(requestCode,permissions,grantResults)
        if(requestCode==822)queuePush()
    }
    override fun onPause(){SijilRuntime.visible=false;effects?.stopTouch();super.onPause()}
    override fun onWindowFocusChanged(hasFocus:Boolean){
        super.onWindowFocusChanged(hasFocus)
        mutePlatformClick()
        if(!hasFocus)effects?.stopTouch()
    }
    override fun onDestroy(){effects?.release();effects=null;progressChannel=null;super.onDestroy()}

    private fun background(result:MethodChannel.Result,work:()->Any?){
        SijilRuntime.io.execute{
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
        val request=update?:return
        if(requestCode==824){
            val actual=installedCode()
            if(actual>=request.target)finishUpdate(request)
            else finishUpdate(request,"install","لم يكتمل تثبيت الإصدار الجديد. النسخة الحالية ما زالت مثبتة.")
            return
        }
        if(requestCode!=823)return
        if(android.os.Build.VERSION.SDK_INT<26||packageManager.canRequestPackageInstalls()){
            beginDownload(request)
        }else finishUpdate(request,"permission","لم يُمنح إذن تثبيت التحديث. يمكنك المحاولة مرة أخرى.")
    }
    private fun beginDownload(request:Update){
        val app=applicationContext
        Thread{
            try{
                SijilUpdater.download(app,request.url,request.sha,request.target,request.bytes,::progress)
                getSharedPreferences("sijil_update",Context.MODE_PRIVATE).edit().putLong("pending",request.target).commit()
                runOnUiThread{
                    if(isFinishing||isDestroyed||!SijilRuntime.visible){
                        finishUpdate(request,"install","ارجع إلى سجل واضغط تحديث التطبيق لتثبيته")
                    }else try{
                        val uri=Uri.parse("content://$packageName.updates/update.apk")
                        require(request.target>installedCode())
                        progress("install",request.bytes,request.bytes)
                        @Suppress("DEPRECATION") val intent=Intent(Intent.ACTION_INSTALL_PACKAGE).setData(uri)
                            .putExtra(Intent.EXTRA_RETURN_RESULT,true).addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                        startActivityForResult(intent,824)
                    }catch(_:Exception){finishUpdate(request,"install","تعذر فتح مثبت Android")}
                }
            }catch(_:Exception){runOnUiThread{finishUpdate(request,"verify","تعذر تنزيل التحديث أو التحقق من توقيعه، حاول مجدداً")}}
        }.start()
    }
    @Suppress("DEPRECATION")
    private fun requestUpdate(request:Update){
        if(update!=null){request.result.error("busy","التحديث جارٍ بالفعل",null);return}
        update=request
        try{
            if(android.os.Build.VERSION.SDK_INT>=26&&!packageManager.canRequestPackageInstalls()){
                startActivityForResult(Intent(android.provider.Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,Uri.parse("package:$packageName")),823)
            }else beginDownload(request)
        }catch(_:Exception){finishUpdate(request,"install","تعذر فتح إعدادات تثبيت التحديث")}
    }

    override fun configureFlutterEngine(engine: FlutterEngine) {
        super.configureFlutterEngine(engine)
        progressChannel=MethodChannel(engine.dartExecutor.binaryMessenger,"iq.sijil/update_progress")
        effects=runCatching{SijilEffects(this)}.getOrNull()
        mutePlatformClick()
        val app=applicationContext
        SijilRuntime.io.execute{runCatching{SijilRuntime.channel(app)}}
        MethodChannel(engine.dartExecutor.binaryMessenger,"iq.sijil/runtime").setMethodCallHandler { call,result ->
          try {
            when(call.method){
              "loadSession"->background(result){SijilRuntime.load(app)}
              "saveSession"->{val value=call.arguments as String;background(result){SijilRuntime.save(app,value);null}}
              "clearSession"->background(result){SijilRuntime.clear(app);null}
              "sound"->{effects?.play(call.arguments as String);result.success(null)}
              "observeInbox" -> {
                val inbox = call.arguments as Map<*, *>
                background(result) { SijilPush.observeInbox(app, inbox); null }
              }
              "testNotification" -> background(result) { SijilRuntime.testNotification(app) }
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
              "installUpdate"->requestUpdate(Update(call.argument<String>("url")!!,call.argument<String>("sha")!!,(call.argument<Number>("target")!!).toLong(),(call.argument<Number>("bytes")!!).toLong(),result))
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
