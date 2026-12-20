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
    override fun onResume(){super.onResume();SijilRuntime.visible=true;SijilRuntime.enableLive(this)}
    override fun onRequestPermissionsResult(requestCode:Int,permissions:Array<out String>,grantResults:IntArray){
        super.onRequestPermissionsResult(requestCode,permissions,grantResults)
        if(requestCode==822)SijilRuntime.enableLive(this)
    }
    override fun onPause(){SijilRuntime.visible=false;super.onPause()}
    override fun onDestroy(){effects?.release();super.onDestroy()}

    override fun configureFlutterEngine(engine: FlutterEngine) {
        super.configureFlutterEngine(engine)
        effects=SijilEffects(this)
        SijilRuntime.channel(this)
        MethodChannel(engine.dartExecutor.binaryMessenger,"iq.sijil/runtime").setMethodCallHandler { call,result ->
          try {
            when(call.method){
              "loadSession"->result.success(SijilRuntime.load(this))
              "saveSession"->{SijilRuntime.save(this,call.arguments as String);result.success(null)}
              "clearSession"->{SijilRuntime.clear(this);result.success(null)}
              "sound"->{effects?.play(call.arguments as String);result.success(null)}
              "observe"->{SijilRuntime.observe(this,org.json.JSONObject(call.arguments as String));result.success(null)}
              "enableLiveSync"->{
                if(android.os.Build.VERSION.SDK_INT>=33 && checkSelfPermission(android.Manifest.permission.POST_NOTIFICATIONS)!=android.content.pm.PackageManager.PERMISSION_GRANTED){
                  requestPermissions(arrayOf(android.Manifest.permission.POST_NOTIFICATIONS),822)
                  result.error("permission","اسمح بالإشعارات ثم اضغط مرة أخرى",null)
                }else{SijilRuntime.setLive(this,true);result.success(null)}
              }
              "stopLiveSync"->{SijilRuntime.setLive(this,false);result.success(null)}
              "notificationsPermission"->{
                if(android.os.Build.VERSION.SDK_INT>=33 && checkSelfPermission(android.Manifest.permission.POST_NOTIFICATIONS)!=android.content.pm.PackageManager.PERMISSION_GRANTED)
                  requestPermissions(arrayOf(android.Manifest.permission.POST_NOTIFICATIONS),822)
                result.success(null)
              }
              "version"->{
                @Suppress("DEPRECATION") val info=packageManager.getPackageInfo(packageName,0)
                result.success(mapOf("name" to info.versionName,"code" to if(android.os.Build.VERSION.SDK_INT>=28) info.longVersionCode else info.versionCode.toLong()))
              }
              "installUpdate"->{
                if(android.os.Build.VERSION.SDK_INT>=26&&!packageManager.canRequestPackageInstalls()){
                  startActivity(Intent(android.provider.Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,Uri.parse("package:$packageName")))
                  result.error("permission","اسمح بتثبيت التحديثات من تطبيق سجل ثم أعد المحاولة",null)
                }else{
                  val url=call.argument<String>("url")!!
                  val sha=call.argument<String>("sha")!!
                  Thread{
                    try{
                      SijilUpdater.download(this,url,sha)
                      runOnUiThread{
                        try{
                          startActivity(Intent(Intent.ACTION_VIEW).setDataAndType(Uri.parse("content://$packageName.updates/update.apk"),"application/vnd.android.package-archive").addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION))
                          result.success(null)
                        }catch(_:Exception){result.error("install","تعذر فتح مثبت Android",null)}
                      }
                    }catch(_:Exception){runOnUiThread{result.error("verify","تعذر تنزيل التحديث أو التحقق من توقيعه",null)}}
                  }.start()
                }
              }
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
