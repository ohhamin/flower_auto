package com.flowerauto.flower_auto

import android.app.Notification
import android.service.notification.NotificationListenerService
import android.service.notification.StatusBarNotification
import android.os.Bundle
import android.content.Context
import androidx.work.*
import java.util.concurrent.TimeUnit

object Schedule {
    fun recovery(c:Context) {
        val req=PeriodicWorkRequestBuilder<AnalyzeWorker>(15,TimeUnit.MINUTES).build()
        WorkManager.getInstance(c).enqueueUniquePeriodicWork("flower-recovery",ExistingPeriodicWorkPolicy.KEEP,req)
    }
    fun queue(c:Context, immediate:Boolean=false) {
        val delay=if(immediate) 0L else Config(c).wait.toLong()
        val bucket=System.currentTimeMillis()/15000L
        val req=OneTimeWorkRequestBuilder<AnalyzeWorker>().setInitialDelay(delay+if(immediate) 0 else 15,TimeUnit.SECONDS).build()
        WorkManager.getInstance(c).enqueueUniqueWork("flower-"+(if(immediate) "now-" else "bucket-")+bucket,ExistingWorkPolicy.KEEP,req)
    }
}
class CaptureService:NotificationListenerService() {
    private val smsPackages=setOf("com.samsung.android.messaging","com.google.android.apps.messaging","com.android.mms","com.android.messaging")
    override fun onListenerConnected() { Schedule.recovery(this); Schedule.queue(this,true) }
    override fun onNotificationPosted(sbn:StatusBarNotification) {
        try {
            val cfg=Config(this)
            val source=when {
                sbn.packageName=="com.kakao.talk" && cfg.kakao -> "KAKAO"
                sbn.packageName in smsPackages && cfg.sms -> "SMS"
                else -> return
            }
            val n=sbn.notification
            if(n.flags and Notification.FLAG_GROUP_SUMMARY != 0) return
            val e=n.extras ?: Bundle.EMPTY
            val title=e.getCharSequence(Notification.EXTRA_TITLE)?.toString().orEmpty()
            val room=e.getCharSequence(Notification.EXTRA_CONVERSATION_TITLE)?.toString().orEmpty()
            val messages=Notification.MessagingStyle.Message.getMessagesFromBundleArray(e.getParcelableArray(Notification.EXTRA_MESSAGES))
            val isGroup=e.getBoolean(Notification.EXTRA_IS_GROUP_CONVERSATION,false)
            var added=false
            val store=Store.get(this)
            if(messages.isNotEmpty()) {
                for(m in messages) {
                    val sender=m.senderPerson?.name?.toString() ?: m.sender?.toString() ?: title
                    val who=sender.ifBlank { "알 수 없는 발신자" }
                    val body=m.text?.toString().orEmpty()
                    val person=m.senderPerson?.key ?: m.senderPerson?.uri ?: who
                    val group=digest(source+"|"+(n.shortcutId ?: room.ifBlank { if(isGroup) title else person })+"|"+person)
                    val ts=if(m.timestamp>0) m.timestamp else sbn.postTime
                    val id=digest(group+"|"+ts+"|"+body)
                    if(store.ingest(id,group,source,who,body,ts)) added=true
                }
            } else {
                val variants=listOfNotNull(e.getCharSequence(Notification.EXTRA_BIG_TEXT)?.toString(),e.getCharSequence(Notification.EXTRA_TEXT)?.toString(),e.getCharSequenceArray(Notification.EXTRA_TEXT_LINES)?.joinToString("\n"))
                val body=variants.maxByOrNull { it.length }.orEmpty()
                val who=title.ifBlank { "알 수 없는 발신자" }
                val group=digest(source+"|"+(n.shortcutId ?: room.ifBlank { who })+"|"+who)
                val id=digest(group+"|"+sbn.key+"|"+sbn.postTime+"|"+body)
                added=store.ingest(id,group,source,who,body,sbn.postTime)
            }
            if(added) Schedule.queue(this)
        } catch(_:Exception) { getSharedPreferences("flower_health",Context.MODE_PRIVATE).edit().putLong("captureError",System.currentTimeMillis()).apply() }
    }
}
