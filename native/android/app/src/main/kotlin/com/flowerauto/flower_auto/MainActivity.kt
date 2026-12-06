package com.flowerauto.flower_auto

import android.content.Intent
import android.provider.Settings
import android.content.ComponentName
import android.app.NotificationManager
import android.content.Context
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.util.UUID
import java.util.concurrent.Executors
import org.json.JSONObject

class MainActivity:FlutterActivity() {
    private val executor=Executors.newSingleThreadExecutor()
    override fun configureFlutterEngine(engine:FlutterEngine) {
        super.configureFlutterEngine(engine)
        Schedule.recovery(this)
        MethodChannel(engine.dartExecutor.binaryMessenger,"flowerauto/native").setMethodCallHandler { call,result ->
            if(call.method=="openOrderSite") {
                try {
                    val args=JSONObject(call.arguments as? String ?: "{}")
                    startActivity(Intent(this,FlowerSiteActivity::class.java).putExtra("orderId",args.optString("id")))
                    result.success(null)
                } catch(_:Exception) { result.error("FLOWER","꽃팡 사이트를 열 수 없습니다.",null) }
                return@setMethodCallHandler
            }
            if(call.method=="notificationPermission") {
                OrderAlerts.channel(this)
                if(android.os.Build.VERSION.SDK_INT>=33 && checkSelfPermission(android.Manifest.permission.POST_NOTIFICATIONS)!=android.content.pm.PackageManager.PERMISSION_GRANTED) {
                    requestPermissions(arrayOf(android.Manifest.permission.POST_NOTIFICATIONS),2001)
                } else {
                    startActivity(Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS).putExtra(Settings.EXTRA_APP_PACKAGE,packageName))
                }
                result.success(null);return@setMethodCallHandler
            }
            if(call.method=="permission") {
                startActivity(Intent(Settings.ACTION_NOTIFICATION_LISTENER_SETTINGS));result.success(null);return@setMethodCallHandler
            }
            executor.execute {
                try {
                    val store=Store.get(this);val cfg=Config(this)
                    val args=JSONObject(call.arguments as? String ?: "{}")
                    val out:Any?=when(call.method) {
                        "dashboard"->store.dashboard().toString()
                        "messages"->store.messages("grp=?",arrayOf(args.getString("group")),args.optInt("limit",500)).toString()
                        "orders"->store.orders(limit=args.optInt("limit",500)).toString()
                        "settings"->cfg.public().apply {
                            val nm=getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
                            put("notificationPermission",nm.areNotificationsEnabled())
                            put("permission",nm.isNotificationListenerAccessGranted(ComponentName(this@MainActivity,CaptureService::class.java)))
                            put("captureError",getSharedPreferences("flower_health",Context.MODE_PRIVATE).getLong("captureError",0))
                        }.toString()
                        "saveSettings"->{ cfg.save(args);if(args.has("model") || (args.has("key") && args.optString("key").isNotBlank())) store.resetFailures();Schedule.queue(this,true);null }
                        "saveSite"->{ cfg.secrets.saveSite(args);null }
                        "clearSite"->{ cfg.secrets.clearSite();null }
                        "testApi"->ApiConnectionTest.run(applicationContext).toString()
                        "manual"->{
                            val body=args.getString("text").trim();require(body.isNotEmpty())
                            val sender=args.optString("sender").trim().ifEmpty { "수동 입력" }
                            val id=UUID.randomUUID().toString()
                            val group=digest("MANUAL|"+id)
                            store.ingest(id,group,"MANUAL",sender,body,System.currentTimeMillis(),true)
                            Schedule.queue(this,true);null
                        }
                        "deleteOrder"->{store.deleteOrder(args.getString("id"));null}
                        "retry"->{store.resetFailures();Schedule.queue(this,true);null}
                        "edit"->{store.edit(args.getString("id"),args.getJSONObject("fields"));null}
                        "payment"->{store.payment(args.getString("id"),args.getBoolean("confirm"),args.optLong("amount"),args.optString("date"));null}
                        "review"->{store.review(args.getString("id"),args.getBoolean("approve"),args.optString("target"));null}
                        "usage"->store.usageList().toString()
                        else->throw IllegalArgumentException("Unknown operation")
                    }
                    runOnUiThread { result.success(out) }
                } catch(_:Exception) {runOnUiThread {result.error("FLOWER","처리에 실패했습니다. 설정과 입력 내용을 확인하세요.",null)}}
            }
        }
    }
    override fun onDestroy() { executor.shutdown();super.onDestroy() }
}
