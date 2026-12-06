package com.flowerauto.flower_auto

import android.content.Context
import android.content.ContentValues
import android.database.sqlite.SQLiteDatabase
import android.database.sqlite.SQLiteOpenHelper
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.Base64
import java.security.KeyStore
import java.security.MessageDigest
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec
import org.json.JSONArray
import org.json.JSONObject

object Vault {
    @Synchronized private fun key(): SecretKey {
        val ks=KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
        val alias="flowerauto.v1"
        (ks.getKey(alias,null) as? SecretKey)?.let { return it }
        return KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES,"AndroidKeyStore").apply {
            init(KeyGenParameterSpec.Builder(alias,KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT)
                .setBlockModes(KeyProperties.BLOCK_MODE_GCM).setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE).build())
        }.generateKey()
    }
    fun seal(s:String):String {
        val c=Cipher.getInstance("AES/GCM/NoPadding")
        c.init(Cipher.ENCRYPT_MODE,key())
        return Base64.encodeToString(c.iv+c.doFinal(s.toByteArray(Charsets.UTF_8)),Base64.NO_WRAP)
    }
    fun open(s:String):String {
        val b=Base64.decode(s,Base64.NO_WRAP)
        val c=Cipher.getInstance("AES/GCM/NoPadding")
        c.init(Cipher.DECRYPT_MODE,key(),GCMParameterSpec(128,b.copyOfRange(0,12)))
        return String(c.doFinal(b.copyOfRange(12,b.size)),Charsets.UTF_8)
    }
}
fun digest(s:String)=MessageDigest.getInstance("SHA-256").digest(s.toByteArray()).joinToString("") { "%02x".format(it.toInt() and 255) }
fun obj(vararg p:Pair<String,Any?>)=JSONObject().apply { p.forEach { put(it.first,it.second ?: JSONObject.NULL) } }
fun JSONArray.objects()=(0 until length()).map { getJSONObject(it) }

// Flutter's secure-storage bridge uses Android Keystore via Vault.
 // Keep the old encrypted "key" entry in place for existing installs.
class LocalSecrets(c:Context) {
    private val prefs=c.getSharedPreferences("flower_settings",Context.MODE_PRIVATE)
    private fun read(name:String)=prefs.getString(name,null)?.let { Vault.open(it) } ?: ""
    fun apiKey()=read("key")
    fun hasApiKey()=prefs.contains("key")
    fun hasSiteId()=prefs.contains("site_id")
    fun hasSitePassword()=prefs.contains("site_password")
    // Native-only access for a future site adapter. Never serialize these values to Dart.
    fun siteCredentials():SiteCredentials {
        val id=read("site_id")
        val password=read("site_password")
        require(id.isNotBlank() && password.isNotEmpty()) { "Site credentials not configured" }
        return SiteCredentials(id,password)
    }
    fun stageApiKey(e:android.content.SharedPreferences.Editor,key:String) {
        if(key.isNotBlank()) {
            val trimmed=key.trim()
            require(trimmed.length<=4096 && trimmed.none { it.isWhitespace() || it.isISOControl() })
            e.putString("key",Vault.seal(trimmed))
        }
    }
    fun saveSite(j:JSONObject) {
        val id=j.optString("siteId").trim()
        val password=j.optString("sitePassword")
        require(id.length<=1024 && password.length<=4096)
        require(id.isNotEmpty() || hasSiteId()) { "Site ID required" }
        require(password.isNotEmpty() || hasSitePassword()) { "Site password required" }
        val e=prefs.edit()
        if(id.isNotEmpty()) e.putString("site_id",Vault.seal(id))
        if(password.isNotEmpty()) e.putString("site_password",Vault.seal(password))
        check(e.commit())
    }
    fun clearSite() { check(prefs.edit().remove("site_id").remove("site_password").commit()) }
}
class SiteCredentials(val id:String,val password:String)
class Config(c:Context) {
    private val p=c.getSharedPreferences("flower_settings",Context.MODE_PRIVATE)
    val secrets=LocalSecrets(c)
    val key get()=secrets.apiKey()
    val model get()=p.getString("model","gpt-4.1-mini")!!
    val days get()=p.getInt("days",7)
    val wait get()=p.getInt("wait",60)
    val local get()=true
    val notifications get()=p.getBoolean("notifications",true)
    val ai get()=p.getBoolean("ai",false)
    val consent get()=p.getBoolean("consent",false)
    val kakao get()=p.getBoolean("kakao",true)
    val sms get()=p.getBoolean("sms",true)
    fun public()=obj("hasKey" to secrets.hasApiKey(),"hasSiteId" to secrets.hasSiteId(),"hasSitePassword" to secrets.hasSitePassword(),"model" to model,"days" to days,"wait" to wait,"local" to local,"notifications" to notifications,"ai" to ai,"consent" to consent,"kakao" to kakao,"sms" to sms)
    fun save(j:JSONObject) {
        val e=p.edit()
        if(j.has("key")) secrets.stageApiKey(e,j.optString("key"))
        if(j.optBoolean("clearKey")) e.remove("key").putBoolean("ai",false)
        if(j.has("model")) e.putString("model",j.getString("model").trim().ifEmpty { "gpt-4.1-mini" })
        if(j.has("days")) e.putInt("days",j.getInt("days").coerceIn(1,365))
        if(j.has("wait")) e.putInt("wait",j.getInt("wait").coerceIn(10,600))
        for(k in listOf("notifications","ai","consent","kakao","sms")) if(j.has(k)) e.putBoolean(k,j.getBoolean(k))
        check(e.commit())
    }
}
class Store private constructor(c:Context):SQLiteOpenHelper(c,"flower.db",null,2) {
    companion object {
        @Volatile private var instance:Store?=null
        fun get(c:Context)=instance ?: synchronized(this) { instance ?: Store(c.applicationContext).also { instance=it } }
    }
    override fun onConfigure(db:SQLiteDatabase) { db.enableWriteAheadLogging(); db.setForeignKeyConstraintsEnabled(true) }
    override fun onCreate(db:SQLiteDatabase) {
        db.execSQL("CREATE TABLE messages(id TEXT PRIMARY KEY, grp TEXT NOT NULL, source TEXT NOT NULL, sender TEXT NOT NULL, body TEXT NOT NULL, ts INTEGER NOT NULL, received INTEGER NOT NULL, state TEXT NOT NULL DEFAULT 'PENDING', error TEXT, pinned INTEGER NOT NULL DEFAULT 0, attempts INTEGER NOT NULL DEFAULT 0, retry_at INTEGER NOT NULL DEFAULT 0)")
        db.execSQL("CREATE INDEX msg_group ON messages(grp,ts)")
        db.execSQL("CREATE INDEX msg_queue ON messages(state,retry_at,received)")
        db.execSQL("CREATE INDEX msg_time ON messages(ts)")
        db.execSQL("CREATE TABLE orders(id TEXT PRIMARY KEY, grp TEXT NOT NULL, data TEXT NOT NULL, status TEXT NOT NULL, created INTEGER NOT NULL, updated INTEGER NOT NULL)")
        db.execSQL("CREATE INDEX order_group ON orders(grp,updated)")
        db.execSQL("CREATE TABLE usage(day TEXT PRIMARY KEY, input INTEGER NOT NULL, output INTEGER NOT NULL, calls INTEGER NOT NULL)")
    }
    override fun onUpgrade(db:SQLiteDatabase,old:Int,new:Int) {
        if(old<2) {
            db.execSQL("ALTER TABLE messages ADD COLUMN attempts INTEGER NOT NULL DEFAULT 0")
            db.execSQL("ALTER TABLE messages ADD COLUMN retry_at INTEGER NOT NULL DEFAULT 0")
            db.execSQL("DROP INDEX IF EXISTS msg_queue")
            db.execSQL("CREATE INDEX msg_queue ON messages(state,retry_at,received)")
            db.execSQL("CREATE INDEX IF NOT EXISTS msg_time ON messages(ts)")
        }
    }
    fun ingest(id:String,group:String,source:String,sender:String,body:String,ts:Long,manual:Boolean=false):Boolean {
        if(body.isBlank() || (!manual && !FlowerFilter.matches(body))) return false
        val now=System.currentTimeMillis()
        val v=ContentValues().apply { put("id",id);put("grp",group);put("source",source);put("sender",Vault.seal(sender));put("body",Vault.seal(body));put("ts",ts);put("received",if(manual) now-601000 else now) }
        val db=writableDatabase
        if(!manual) return db.insertWithOnConflict("messages",null,v,SQLiteDatabase.CONFLICT_IGNORE)!=-1L
        db.beginTransaction()
        try {
            val inserted=db.insertWithOnConflict("messages",null,v,SQLiteDatabase.CONFLICT_IGNORE)!=-1L
            if(inserted) {
                val original=obj("id" to id,"group" to group,"source" to source,"sender" to sender,"text" to body,"time" to ts,"state" to "PENDING")
                val data=obj("action" to "UNCERTAIN","source" to source,"sender" to sender,"message_ids" to JSONArray(listOf(id)),"originals" to JSONArray(listOf(original)),"reason" to "수동 입력 · AI 분석 대기")
                val o=ContentValues().apply { put("id",manualId(id));put("grp",group);put("data",Vault.seal(data.toString()));put("status","MANUAL_PENDING");put("created",now);put("updated",now) }
                db.insertOrThrow("orders",null,o)
                db.execSQL("UPDATE messages SET pinned=1 WHERE id=?",arrayOf<Any?>(id))
            }
            db.setTransactionSuccessful()
            return inserted
        } finally { db.endTransaction() }
    }
    fun messages(where:String="1",args:Array<String> = emptyArray(),limit:Int=100,oldest:Boolean=false):JSONArray {
        val a=JSONArray()
        readableDatabase.rawQuery("SELECT id,grp,source,sender,body,ts,received,state,error FROM messages WHERE "+where+(if(oldest) " ORDER BY received ASC,ts ASC,id ASC LIMIT " else " ORDER BY ts DESC,id DESC LIMIT ")+limit,args).use { c ->
            while(c.moveToNext()) a.put(obj("id" to c.getString(0),"group" to c.getString(1),"source" to c.getString(2),"sender" to Vault.open(c.getString(3)),"text" to Vault.open(c.getString(4)),"time" to c.getLong(5),"received" to c.getLong(6),"state" to c.getString(7),"error" to c.getString(8)))
        }; return a
    }
    fun groups(limit:Int=300):JSONArray {
        val a=JSONArray()
        readableDatabase.rawQuery("SELECT grp,COUNT(*),SUM(CASE WHEN state IN ('PENDING','FAILED') THEN 1 ELSE 0 END),MAX(ts) FROM messages GROUP BY grp ORDER BY MAX(ts) DESC LIMIT ?",arrayOf(limit.toString())).use { c ->
            while(c.moveToNext()) {
                val m=messages("grp=?",arrayOf(c.getString(0)),1).optJSONObject(0) ?: continue
                m.put("count",c.getInt(1));m.put("pending",c.getInt(2));a.put(m)
            }
        };return a
    }
    fun orders(group:String?=null,limit:Int=500):JSONArray {
        val a=JSONArray()
        val sql="SELECT id,grp,data,status,created,updated FROM orders"+(if(group!=null) " WHERE grp=?" else "")+" ORDER BY updated DESC LIMIT "+limit
        readableDatabase.rawQuery(sql,if(group!=null) arrayOf(group) else emptyArray()).use { c ->
            while(c.moveToNext()) { val j=JSONObject(Vault.open(c.getString(2)));j.put("id",c.getString(0));j.put("group",c.getString(1));j.put("status",c.getString(3));j.put("created",c.getLong(4));j.put("updated",c.getLong(5));a.put(j) }
        };return a
    }
    private fun manualId(id:String)=digest("manual-placeholder|"+id)
    fun ready(wait:Int,manualOnly:Boolean=false):List<String> {
        val now=System.currentTimeMillis();val a=mutableListOf<String>()
        readableDatabase.rawQuery("SELECT grp FROM messages WHERE state IN ('PENDING','FAILED') AND retry_at<=?"+(if(manualOnly) " AND source='MANUAL'" else "")+" GROUP BY grp HAVING MAX(received)<=? OR MIN(received)<=? ORDER BY MIN(received) LIMIT 12",arrayOf(now.toString(),(now-wait*1000L).toString(),(now-600000L).toString())).use { c->while(c.moveToNext()) a.add(c.getString(0)) }
        return a
    }
    fun pending(group:String,limit:Int=50,manualOnly:Boolean=false)=messages("grp=? AND state IN ('PENDING','FAILED') AND retry_at<=?"+(if(manualOnly) " AND source='MANUAL'" else ""),arrayOf(group,System.currentTimeMillis().toString()),limit,true)
    fun filterLegacy(ids:List<String>) {
        val db=writableDatabase;db.beginTransaction()
        try {
            ids.forEach { db.execSQL("UPDATE messages SET state='FILTERED',error=NULL WHERE id=? AND source!='MANUAL' AND state IN ('PENDING','FAILED')",arrayOf<Any?>(it)) }
            db.setTransactionSuccessful()
        } finally { db.endTransaction() }
    }
    fun fail(ids:List<String>,why:String,permanent:Boolean=false) {
        val db=writableDatabase;db.beginTransaction()
        try {
            for(id in ids) {
                var attempts=0
                db.rawQuery("SELECT attempts FROM messages WHERE id=?",arrayOf(id)).use { if(it.moveToFirst()) attempts=it.getInt(0)+1 }
                val retry=if(permanent || attempts>=5) Long.MAX_VALUE else System.currentTimeMillis()+60000L*(1L shl (attempts-1).coerceIn(0,4))
                db.execSQL("UPDATE messages SET state='FAILED',error=?,attempts=?,retry_at=? WHERE id=? AND state IN ('PENDING','FAILED')",arrayOf<Any?>(why,attempts,retry,id))
                val placeholder=order(manualId(id))
                if(placeholder!=null && placeholder.optString("status")=="MANUAL_PENDING") {
                    placeholder.put("reason","AI 분석 실패 · "+why+" · 재분석 가능")
                    db.execSQL("UPDATE orders SET data=?,updated=? WHERE id=?",arrayOf<Any?>(Vault.seal(placeholder.toString()),System.currentTimeMillis(),manualId(id)))
                }
            }
            db.setTransactionSuccessful()
        } finally { db.endTransaction() }
    }
    fun resetFailures() { writableDatabase.execSQL("UPDATE messages SET attempts=0,retry_at=0 WHERE state='FAILED'") }
    fun dashboard():JSONObject {
        val db=readableDatabase
        val zone=java.time.ZoneId.of("Asia/Seoul")
        val today=java.time.LocalDate.now(zone)
        fun boundary(d:java.time.LocalDate)=d.atStartOfDay(zone).toInstant().toEpochMilli().toString()
        val lo=boundary(today);val hi=boundary(today.plusDays(1))
        fun number(sql:String,args:Array<String> = emptyArray()):Long = db.rawQuery(sql,args).use { if(it.moveToFirst()) it.getLong(0) else 0L }
        fun todayMessages(extra:String="1")=number("SELECT COUNT(*) FROM messages WHERE ts>=? AND ts<? AND "+extra,arrayOf(lo,hi))
        fun orderStatus(status:String)=number("SELECT COUNT(*) FROM orders WHERE status=?",arrayOf(status))
        val days=JSONArray()
        for(i in 6 downTo 0) {
            val day=today.minusDays(i.toLong())
            days.put(obj("label" to (day.monthValue.toString()+"/"+day.dayOfMonth),"received" to number("SELECT COUNT(*) FROM messages WHERE ts>=? AND ts<?",arrayOf(boundary(day),boundary(day.plusDays(1))))))
        }
        return obj(
            "todayReceived" to todayMessages(),"todayDone" to todayMessages("state IN ('ORDER','NOT_ORDER','FILTERED','DISCARDED')"),
            "todayKakao" to todayMessages("source='KAKAO'"),"todaySms" to todayMessages("source='SMS'"),"todayManual" to todayMessages("source='MANUAL'"),
            "todayOrders" to number("SELECT COUNT(*) FROM orders WHERE created>=? AND created<? AND status IN ('WAITING','REVIEW','PAID','CANCELLED','MANUAL_PENDING')",arrayOf(lo,hi)),
            "manualPending" to orderStatus("MANUAL_PENDING"),"waiting" to orderStatus("WAITING"),"review" to orderStatus("REVIEW"),"changeReview" to orderStatus("CHANGE_REVIEW"),
            "pending" to number("SELECT COUNT(*) FROM messages WHERE state='PENDING'"),"failed" to number("SELECT COUNT(*) FROM messages WHERE state='FAILED'"),
            "lastReceived" to number("SELECT COALESCE(MAX(ts),0) FROM messages"),
            "input" to number("SELECT input FROM usage WHERE day=?",arrayOf(today.toString())),
            "output" to number("SELECT output FROM usage WHERE day=?",arrayOf(today.toString())),
            "calls" to number("SELECT calls FROM usage WHERE day=?",arrayOf(today.toString())),
            "days" to days,"sales" to sales(today))
    }
    // Sales are user-confirmed receipts, not AI-estimated profit.
    private var salesCache:JSONObject?=null
    private var salesCacheKey=""
    @Synchronized private fun sales(today:java.time.LocalDate):JSONObject {
        val db=readableDatabase
        val key=db.rawQuery("SELECT COUNT(*),COALESCE(MAX(updated),0) FROM orders",null).use {
            it.moveToFirst();today.toString()+"|"+it.getLong(0)+"|"+it.getLong(1)
        }
        if(key==salesCacheKey) salesCache?.let { return it }
        data class Customer(var orders:Int=0,var paid:Int=0,var amount:Long=0)
        val customers=linkedMapOf<String,Customer>()
        val daily=linkedMapOf<String,Long>()
        val monthly=linkedMapOf<String,Long>()
        var total=0L;var planned=0L;var paidCount=0
        db.rawQuery("SELECT data,status FROM orders WHERE status IN ('WAITING','REVIEW','PAID')",null).use { c ->
            while(c.moveToNext()) {
                val o=JSONObject(Vault.open(c.getString(0)))
                val name=if(o.isNull("orderer")) "보내는 사람 미확인" else o.optString("orderer").trim().replace(Regex("\\s+")," ").ifBlank { "보내는 사람 미확인" }
                val customer=customers.getOrPut(name){ Customer() }
                customer.orders++
                val st=c.getString(1)
                if(st!="PAID") { planned+=o.optLong("price",0).coerceAtLeast(0);continue }
                val amount=o.optLong("paidAmount",0).coerceAtLeast(0)
                val day=o.optString("paidDate")
                val date=try { java.time.LocalDate.parse(day) } catch(_:Exception) { continue }
                val month=java.time.YearMonth.from(date).toString()
                daily[day]=(daily[day]?:0L)+amount
                monthly[month]=(monthly[month]?:0L)+amount
                total+=amount;paidCount++;customer.paid++;customer.amount+=amount
            }
        }
        val dailyRows=JSONArray()
        for(i in 6 downTo 0) {
            val d=today.minusDays(i.toLong())
            dailyRows.put(obj("label" to (d.monthValue.toString()+"/"+d.dayOfMonth),"date" to d.toString(),"amount" to (daily[d.toString()]?:0L)))
        }
        val monthlyRows=JSONArray()
        val current=java.time.YearMonth.from(today)
        for(i in 11 downTo 0) {
            val m=current.minusMonths(i.toLong())
            monthlyRows.put(obj("label" to m.toString(),"amount" to (monthly[m.toString()]?:0L)))
        }
        val ranked=JSONArray(customers.entries.sortedWith(compareByDescending<Map.Entry<String,Customer>>{it.value.amount}.thenByDescending{it.value.orders}.thenBy{it.key}).map {
            obj("name" to it.key,"orders" to it.value.orders,"paid" to it.value.paid,"amount" to it.value.amount)
        })
        return obj("today" to (daily[today.toString()]?:0L),"month" to (monthly[current.toString()]?:0L),"total" to total,"planned" to planned,"paidCount" to paidCount,"daily" to dailyRows,"monthly" to monthlyRows,"customers" to ranked).also {
            salesCacheKey=key;salesCache=it
        }
    }
    fun payment(id:String,confirm:Boolean,amount:Long=0,date:String="") {
        val db=writableDatabase;db.beginTransaction()
        try {
            val o=order(id) ?: error("Order not found")
            val status=o.getString("status")
            if(confirm) {
                require(status=="WAITING" && complete(o) && amount>=0)
                val d=java.time.LocalDate.parse(date)
                require(!d.isAfter(java.time.LocalDate.now(java.time.ZoneId.of("Asia/Seoul"))))
                o.put("paidAmount",amount);o.put("paidDate",d.toString())
            } else {
                require(status=="PAID")
                o.remove("paidAmount");o.remove("paidDate")
            }
            db.execSQL("UPDATE orders SET data=?,status=?,updated=? WHERE id=?",arrayOf<Any?>(Vault.seal(o.toString()),if(confirm) "PAID" else "WAITING",System.currentTimeMillis(),id))
            db.setTransactionSuccessful()
        } finally {db.endTransaction()}
    }
    fun commit(group:String,pending:List<JSONObject>,items:JSONArray,context:List<JSONObject> = emptyList()):Int {
        val db=writableDatabase;db.beginTransaction()
        var inserted=0
        try {
            // A deletion during an in-flight API call must never recreate an order.
            val stillPending=pending.all { m ->
                db.rawQuery("SELECT state FROM messages WHERE id=?",arrayOf(m.getString("id"))).use { c -> c.moveToFirst() && c.getString(0) in listOf("PENDING","FAILED") }
            }
            if(!stillPending) return 0
            val byId=pending.associateBy { it.getString("id") }
            val valid=byId.keys
            val contextById=context.associateBy { it.getString("id") }
            val nonOrders=mutableSetOf<String>()
            val orderIds=mutableSetOf<String>()
            val seen=mutableSetOf<String>()
            for(item in items.objects()) {
                val rawAction=item.getString("action")
                require(rawAction in listOf("ORDER","CHANGE","CANCEL","UNCERTAIN","NOT_ORDER"))
                val ids=item.getJSONArray("message_ids").let { a->(0 until a.length()).map { a.getString(it) } }
                require(ids.isNotEmpty() && ids.all { it in valid })
                seen.addAll(ids)
                if(rawAction=="NOT_ORDER") nonOrders.addAll(ids) else orderIds.addAll(ids)
                val manual=ids.any { byId.getValue(it).getString("source")=="MANUAL" }
                val action=if(manual && rawAction in listOf("NOT_ORDER","CHANGE","CANCEL")) "UNCERTAIN" else rawAction
                if(action=="NOT_ORDER") continue
                val references=item.optJSONArray("context_message_ids") ?: JSONArray()
                val contextIds=(0 until references.length()).map { references.getString(it) }.distinct()
                require(contextIds.all { it in contextById }) { "Invalid context message ID" }
                val originals=(ids.distinct().map { byId.getValue(it) }+contextIds.map { contextById.getValue(it) }).sortedBy { it.getLong("time") }
                val fields=item.optJSONObject("fields") ?: JSONObject()
                val data=obj("action" to action,"target" to item.optString("target",""),"sender" to byId.getValue(ids.first()).getString("sender"),"source" to byId.getValue(ids.first()).getString("source"),"message_ids" to JSONArray(ids),"reason" to (if(manual && rawAction!="ORDER") "수동 입력 · 확인 필요 · "+item.optString("reason") else item.optString("reason")),"originals" to JSONArray(originals))
                for(k in listOf("orderer","product","price","date","time","place","ribbon","notes")) data.put(k,fields.opt(k) ?: JSONObject.NULL)
                normalizeFields(data)
                val complete=complete(data)
                val status=if(action=="ORDER" && complete) "WAITING" else if(action=="CHANGE" || action=="CANCEL") "CHANGE_REVIEW" else "REVIEW"
                val id=digest(group+"|"+action+"|"+ids.sorted().joinToString(",")+"|"+fields.toString())
                val v=ContentValues().apply { put("id",id);put("grp",group);put("data",Vault.seal(data.toString()));put("status",status);put("created",System.currentTimeMillis());put("updated",System.currentTimeMillis()) }
                if(db.insertWithOnConflict("orders",null,v,SQLiteDatabase.CONFLICT_IGNORE)!=-1L) inserted++
                (ids+contextIds).distinct().forEach { db.execSQL("UPDATE messages SET pinned=1 WHERE id=?",arrayOf<Any?>(it)) }
            }
            require(seen==valid && nonOrders.intersect(orderIds).isEmpty()) { "Incomplete or contradictory message IDs" }
            valid.forEach { id-> val related=items.objects().filter { x-> val a=x.getJSONArray("message_ids"); (0 until a.length()).any { a.getString(it)==id } }
                val manual=byId.getValue(id).getString("source")=="MANUAL"
                val status=if(manual || related.any { it.getString("action")!="NOT_ORDER" }) "ORDER" else "NOT_ORDER"
                if(manual) db.delete("orders","id=? AND status='MANUAL_PENDING'",arrayOf(manualId(id)))
                db.execSQL("UPDATE messages SET state=?,error=NULL,attempts=0,retry_at=0 WHERE id=?",arrayOf<Any?>(status,id))
            }
            db.setTransactionSuccessful()
            return inserted
        } finally { db.endTransaction() }
    }
    private fun normalizeFields(o:JSONObject) {
        for(k in listOf("orderer","product","place","ribbon","notes")) if(!o.isNull(k) && (o.opt(k) !is String || o.optString(k).isBlank())) o.put(k,JSONObject.NULL)
        if(!o.isNull("price")) {
            val raw=o.opt("price").toString()
            val price=raw.toLongOrNull()
            o.put("price",if(price!=null && price>=0) price else JSONObject.NULL)
        }
        if(!o.isNull("date")) try { java.time.LocalDate.parse(o.getString("date")) } catch(_:Exception) { o.put("date",JSONObject.NULL) }
        if(!o.isNull("time")) try {
            require(Regex("([01][0-9]|2[0-3]):[0-5][0-9]").matches(o.getString("time")))
            java.time.LocalTime.parse(o.getString("time"))
        } catch(_:Exception) { o.put("time",JSONObject.NULL) }
    }
    private fun complete(o:JSONObject)=listOf("orderer","product","price","date","time","place","ribbon").all { !o.isNull(it) && o.optString(it).isNotBlank() }
    fun order(id:String):JSONObject? {
        readableDatabase.rawQuery("SELECT id,grp,data,status,created,updated FROM orders WHERE id=?",arrayOf(id)).use { c ->
            if(!c.moveToFirst()) return null
            return JSONObject(Vault.open(c.getString(2))).apply { put("id",c.getString(0));put("group",c.getString(1));put("status",c.getString(3));put("created",c.getLong(4));put("updated",c.getLong(5)) }
        }
    }
    fun edit(id:String,fields:JSONObject) {
        val old=order(id) ?: error("Order not found")
        require(old.getString("status") in listOf("WAITING","REVIEW"))
        for(k in listOf("orderer","product","price","date","time","place","ribbon","notes")) if(fields.has(k)) old.put(k,fields.get(k))
        normalizeFields(old)
        val status=if(complete(old)) "WAITING" else "REVIEW"
        writableDatabase.execSQL("UPDATE orders SET data=?,status=?,updated=? WHERE id=?",arrayOf<Any?>(Vault.seal(old.toString()),status,System.currentTimeMillis(),id))
    }
    fun review(id:String,approve:Boolean,target:String) {
        val db=writableDatabase;db.beginTransaction()
        try {
            val proposal=order(id) ?: error("Proposal not found")
            require(proposal.getString("status")=="CHANGE_REVIEW")
            val now=System.currentTimeMillis()
            if(approve) {
                val old=order(target) ?: error("Order not found")
                require(old.getString("group")==proposal.getString("group") && old.getString("status") in listOf("WAITING","REVIEW"))
                val cancel=proposal.getString("action")=="CANCEL"
                if(!cancel) for(k in listOf("orderer","product","price","date","time","place","ribbon","notes")) if(!proposal.isNull(k) && proposal.optString(k).isNotBlank()) old.put(k,proposal.get(k))
                val originals=((old.optJSONArray("originals") ?: JSONArray()).objects()+(proposal.optJSONArray("originals") ?: JSONArray()).objects()).distinctBy { it.getString("id") }.sortedBy { it.getLong("time") }
                old.put("originals",JSONArray(originals))
                old.put("message_ids",JSONArray(originals.map { it.getString("id") }))
                normalizeFields(old)
                val complete=complete(old)
                db.execSQL("UPDATE orders SET data=?,status=?,updated=? WHERE id=?",arrayOf<Any?>(Vault.seal(old.toString()),if(cancel) "CANCELLED" else if(complete) "WAITING" else "REVIEW",now,target))
            }
            db.execSQL("UPDATE orders SET status=?,updated=? WHERE id=?",arrayOf<Any?>(if(approve) "APPLIED" else "REJECTED",now,id))
            db.setTransactionSuccessful()
        } finally {db.endTransaction()}
    }
    fun deleteOrder(id:String) {
        val db=writableDatabase;db.beginTransaction()
        try {
            val o=order(id) ?: error("Order not found")
            val ids=o.optJSONArray("message_ids") ?: JSONArray()
            // Keep source IDs to deduplicate repeated Android notifications. Do not reanalyse deleted items.
            for(i in 0 until ids.length()) db.execSQL("UPDATE messages SET state='DISCARDED',error=NULL WHERE id=?",arrayOf<Any?>(ids.getString(i)))
            check(db.delete("orders","id=?",arrayOf(id))==1)
            db.setTransactionSuccessful()
        } finally { db.endTransaction() }
    }
    fun purge(days:Int) { writableDatabase.delete("messages","pinned=0 AND state IN ('NOT_ORDER','FILTERED','DISCARDED') AND ts<?",arrayOf((System.currentTimeMillis()-days*86400000L).toString())) }
    fun usage(input:Int,output:Int) {
        val day=java.time.LocalDate.now(java.time.ZoneId.of("Asia/Seoul")).toString()
        val db=writableDatabase;db.beginTransaction()
        try {db.execSQL("INSERT OR IGNORE INTO usage VALUES(?,0,0,0)",arrayOf<Any?>(day));db.execSQL("UPDATE usage SET input=input+?,output=output+?,calls=calls+1 WHERE day=?",arrayOf<Any?>(input,output,day));db.setTransactionSuccessful()} finally {db.endTransaction()}
    }
    fun usageList():JSONArray {
        val a=JSONArray();readableDatabase.rawQuery("SELECT * FROM usage ORDER BY day DESC LIMIT 31",null).use { c->while(c.moveToNext()) a.put(obj("day" to c.getString(0),"input" to c.getLong(1),"output" to c.getLong(2),"calls" to c.getLong(3))) };return a
    }
}
