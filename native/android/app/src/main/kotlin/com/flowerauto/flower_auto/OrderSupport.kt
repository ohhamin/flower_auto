package com.flowerauto.flower_auto

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent

object FlowerFilter {
    private val terms=listOf(
        "꽃","주문","보내는","받는","위치","장례식","결혼식","화환","근조","삼가","명복","웨딩",
        "화분","난화분","동양란","서양란","호접란","축하란","개업란","승진란","승진","영전","취임","개업","오픈식","창립","준공","이전식","축발전",
        "부고","빈소","상주","고인","발인","입관","영결식","분향소","추모","조문","애도","근조기","상례","장례","장지","상가","별세","사망","소천","운명",
        "축하","축결혼","예식","신랑","신부","예식장","웨딩홀","혼주","혼례","피로연","돌잔치","생일","기념일","회갑","칠순","팔순",
        "리본","문구","발송","수령","수취","발신","송화인","수화인","보낸분","받는분","보내실분","받으실분","보내실","받으실","받을분",
        "배송","배달","배송지","배달지","배송주소","주소","도착","납품","설치","수거","회수","예약","접수","결제","입금","주문취소","변경",
        "3단","4단","5단","삼단","이단","축하화환","근조화환","쌀화환","화환배달","꽃바구니","꽃다발","꽃배달","플라워","플로리스트","부케","센터피스","꽃병","꽃상자","꽃박스","꽃집","화원","꽃가게","관엽","분재","국화","장미","백합","카네이션","튤립","화훼","생화","조화","프리저브드","리시안셔스","근조쌀",
        "flower","floral","wreath","bouquet","florist","wedding","funeral","condolence"
    )
    private val separators=Regex("[\\s\\p{P}\\p{Z}]+")
    fun matches(body:String):Boolean {
        val normalized=body.lowercase(java.util.Locale.ROOT).replace(separators,"")
        return terms.any { normalized.contains(it) }
    }
}

object OrderAlerts {
    private const val CHANNEL="flower_orders"
    fun channel(c:Context) {
        val nm=c.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        nm.createNotificationChannel(NotificationChannel(CHANNEL,"신규 꽃 주문",NotificationManager.IMPORTANCE_DEFAULT).apply {
            description="새로 분석되어 주문현황에 등록된 주문 알림"
        })
    }
    fun post(c:Context,count:Int) {
        if(count<=0 || !Config(c).notifications) return
        try {
            val nm=c.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            channel(c)
            if(!nm.areNotificationsEnabled()) return
            if(android.os.Build.VERSION.SDK_INT>=33 && c.checkSelfPermission(android.Manifest.permission.POST_NOTIFICATIONS)!=android.content.pm.PackageManager.PERMISSION_GRANTED) return
            val intent=Intent(c,MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP)
            val pi=PendingIntent.getActivity(c,0,intent,PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
            val n=Notification.Builder(c,CHANNEL).setSmallIcon(android.R.drawable.ic_dialog_info)
                .setContentTitle("FlowerAuto · 신규 주문")
                .setContentText("새 주문 또는 확인할 주문 "+count+"건이 등록되었습니다.")
                .setVisibility(Notification.VISIBILITY_PRIVATE).setContentIntent(pi).setAutoCancel(true).build()
            nm.notify(1001,n)
        } catch(_:Exception) { /* Notification permission cannot roll back saved orders. */ }
    }
}
