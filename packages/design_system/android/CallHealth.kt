package iq.sijil.common

import android.app.ActivityManager
import android.app.ApplicationExitInfo
import android.content.Context
import android.os.Build
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

// Store only a fixed state label with Android's own process record.
// No audio, account, participant, session, stack trace or network request.
internal object CallHealth {
    enum class Phase(val label:String) {
        START("بدء الاتصال"), AUDIO("اتصال صوتي"), VIDEO("اتصال مع الكاميرا"),
        BACKGROUND("اتصال في الخلفية"), END("إنهاء الاتصال")
    }
    private var last:Phase?=null
    fun mark(c:Context, phase:Phase?) {
        if (Build.VERSION.SDK_INT<30 || last==phase) return
        runCatching {
            c.getSystemService(ActivityManager::class.java)
                ?.setProcessStateSummary(phase?.name?.toByteArray(Charsets.US_ASCII))
            last=phase
        }
    }
    fun report(c:Context):String {
        if (Build.VERSION.SDK_INT<30) return "يتوفر سجل التوقف على أندرويد 11 والأحدث."
        val info=c.getSystemService(ActivityManager::class.java)
            ?.getHistoricalProcessExitReasons(null,0,16).orEmpty()
            .firstOrNull { it.processName==c.packageName && reason(it.reason)!=null }
            ?: return "لم يظهر توقف غير متوقع في سجل أندرويد المتاح."
        val stamp=SimpleDateFormat("yyyy-MM-dd HH:mm",Locale.US).format(Date(info.timestamp))
        val code=info.processStateSummary?.toString(Charsets.US_ASCII)
        val stage=Phase.values().firstOrNull { it.name==code }?.label ?: "غير مسجّلة"
        return "آخر توقف مسجّل\n$stamp\n${reason(info.reason)} (رمز ${info.reason})\nآخر مرحلة اتصال مسجّلة للعملية — $stage\nأندرويد ${Build.VERSION.RELEASE} • البناء الحالي ${c.packageManager.getPackageInfo(c.packageName,0).longVersionCode}"
    }
    private fun reason(code:Int):String? = when(code) {
        ApplicationExitInfo.REASON_CRASH -> "خطأ في التطبيق"
        ApplicationExitInfo.REASON_CRASH_NATIVE -> "خطأ في مكتبة أصلية"
        ApplicationExitInfo.REASON_ANR -> "توقف التطبيق عن الاستجابة"
        ApplicationExitInfo.REASON_LOW_MEMORY -> "نقص الذاكرة"
        ApplicationExitInfo.REASON_EXCESSIVE_RESOURCE_USAGE -> "استهلاك مرتفع للموارد"
        ApplicationExitInfo.REASON_SIGNALED -> "توقّفت العملية بإشارة من النظام"
        ApplicationExitInfo.REASON_PERMISSION_CHANGE -> "تغيّر أحد أذونات التطبيق"
        else -> null
    }
}
