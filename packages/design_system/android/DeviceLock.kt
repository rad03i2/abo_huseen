package iq.sijil.common

import android.app.Activity
import android.hardware.biometrics.BiometricPrompt
import android.hardware.fingerprint.FingerprintManager
import android.os.Build
import android.os.CancellationSignal
import android.view.WindowManager
import io.flutter.plugin.common.MethodChannel.Result

internal class DeviceLock(private val activity: Activity) {
    private val pins = PinStore(activity.applicationContext)
    private var prompt: CancellationSignal? = null
    fun run(method: String, args: Map<*,*>): Any {
        val result = pins.run(method,args)
        if(method=="status" || (method=="set" || method=="disable") && result==true) {
            activity.runOnUiThread {
                if(method!="disable" && result==true) activity.window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
                else activity.window.clearFlags(WindowManager.LayoutParams.FLAG_SECURE)
            }
        }
        return result
    }
    fun cancel() { prompt?.cancel(); prompt = null }
    @Suppress("DEPRECATION")
    fun authenticate(reply: Result) {
        cancel()
        val signal = CancellationSignal()
        prompt = signal
        var done = false
        fun finish(ok: Boolean) {
            if (done) return
            done = true
            val valid = prompt === signal && !signal.isCanceled
            if (prompt === signal) prompt = null
            reply.success(ok && valid)
        }
        try {
            if (Build.VERSION.SDK_INT >= 28) {
                BiometricPrompt.Builder(activity).setTitle("فتح تطبيق سِجلّ")
                    .setNegativeButton("استخدام الرمز",activity.mainExecutor) { _,_ -> finish(false) }
                    .build().authenticate(signal, activity.mainExecutor, object : BiometricPrompt.AuthenticationCallback() {
                        override fun onAuthenticationSucceeded(result: BiometricPrompt.AuthenticationResult) = finish(true)
                        override fun onAuthenticationError(code: Int, message: CharSequence) = finish(false)
                    })
            } else {
                val m = activity.getSystemService(FingerprintManager::class.java)
                if (m == null || !m.isHardwareDetected || !m.hasEnrolledFingerprints()) return finish(false)
                m.authenticate(null,signal,0,object: FingerprintManager.AuthenticationCallback() {
                    override fun onAuthenticationSucceeded(result: FingerprintManager.AuthenticationResult) = finish(true)
                    override fun onAuthenticationError(code: Int, message: CharSequence) = finish(false)
                },null)
            }
        } catch (_: Exception) { finish(false) }
    }
}
