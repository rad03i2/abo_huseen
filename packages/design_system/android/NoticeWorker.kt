package iq.sijil.common

import android.content.Context
import android.os.Build
import androidx.work.*

/** One verified fetch per push. Work data never contains a token, username
 * or message. This job neither starts the microphone nor accepts the call. */
class NoticeWorker(context: Context, params: WorkerParameters):Worker(context, params) {
    companion object {
        fun enqueue(c: Context,binding: String,seq: Long) {
            val args=Data.Builder().putString("binding",binding).putLong("seq",seq)
                .putLong("until",System.currentTimeMillis()+36000L).build()
            val request=OneTimeWorkRequest.Builder(NoticeWorker::class.java).setInputData(args)
            if (Build.VERSION.SDK_INT >= 31)
                request.setExpedited(OutOfQuotaPolicy.RUN_AS_NON_EXPEDITED_WORK_REQUEST)
            WorkManager.getInstance(c).enqueueUniqueWork("sijil-$binding-$seq",ExistingWorkPolicy.KEEP,request.build())
        }
    }
    override fun doWork(): Result {
        val binding=inputData.getString("binding") ?: return Result.failure()
        val seq=inputData.getLong("seq",0L)
        val data=mapOf("binding" to binding,"seq" to seq.toString())
        val until=inputData.getLong("until",0L)
        for (wait in listOf(0L,600L,1800L,3500L)) {
            if (isStopped || System.currentTimeMillis()+wait>=until) break
            if (wait>0) try { Thread.sleep(wait) } catch (_:InterruptedException) { break }
            if (isStopped) break
            // Always read the current binding and check sender authorization.
            // Revoked, read, ended and expired invitations are terminal.
            if (!runCatching { SijilPush.receive(applicationContext,data,true) }.getOrDefault(true))
                return Result.success()
        }
        return Result.failure()
    }
}
