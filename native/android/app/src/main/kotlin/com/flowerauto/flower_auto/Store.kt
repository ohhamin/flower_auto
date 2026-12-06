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

class Config(c:Context) {
    private val p=c.getSharedPreferences("flower_settings",Context.MODE_PRIVATE)
    val key get()=p.getString("key",null)?.let { Vault.open(it) } ?: ""
    val model get()=p.getString("model","gpt-4.1-mini")!!
    val days get()=p.getInt("days",7)
    val wait get()=p.getInt("wait",60)
    val local get()=p.getBoolean("local",false)
    val ai get()=p.getBoolean("ai",false)
    val consent get()=p.getBoolean("consent",false)
    val kakao get()=p.getBoolean("kakao",true)
    val sms get()=p.getBoolean("sms",true)
    fun public()=obj("hasKey" to p.contains("key"),"model" to model,"days" to days,"wait" to wait,"local" to local,"ai" to ai,"consent" to consent,"kakao" to kakao,"sms" to sms)
    fun save(j:JSONObject) {
        val e=p.edit()
        if(j.has("key") && j.optString("key").isNotBlank()) e.putString("key",Vault.seal(j.getString("key").trim()))
        if(j.optBoolean("clearKey")) e.remove("key")
        if(j.has("model")) e.putString("model",j.getString("model").trim().ifEmpty { "gpt-4.1-mini" })
        if(j.has("days")) e.putInt("days",j.getInt("days").coerceIn(1,365))
        if(j.has("wait")) e.putInt("wait",j.getInt("wait").coerceIn(10,600))
        for(k in listOf("local","ai","consent","kakao","sms")) if(j.has(k)) e.putBoolean(k,j.getBoolean(k))
        e.commit()
    }
}
class Store private constructor(c:Context):SQLiteOpenHelper(c,"flower.db",null,1) {
    companion object {
        @Volatile private var instance:Store?=null
        fun get(c:Context)=instance ?: synchronized(this) { instance ?: Store(c.applicationContext).also { instance=it } }
    }
    override fun onConfigure(db:SQLiteDatabase) { db.enableWriteAheadLogging(); db.setForeignKeyConstraintsEnabled(true) }
    override fun onCreate(db:SQLiteDatabase) {
        db.execSQL("CREATE TABLE messages(id TEXT PRIMARY KEY, grp TEXT NOT NULL, source TEXT NOT NULL, sender TEXT NOT NULL, body TEXT NOT NULL, ts INTEGER NOT NULL, received INTEGER NOT NULL, state TEXT NOT NULL DEFAULT 'PENDING', error TEXT, pinned INTEGER NOT NULL DEFAULT 0)")
        db.execSQL("CREATE INDEX msg_group ON messages(grp,ts)")
        db.execSQL("CREATE INDEX msg_queue ON messages(state,received)")
        db.execSQL("CREATE TABLE orders(id TEXT PRIMARY KEY, grp TEXT NOT NULL, data TEXT NOT NULL, status TEXT NOT NULL, created INTEGER NOT NULL, updated INTEGER NOT NULL)")
        db.execSQL("CREATE INDEX order_group ON orders(grp,updated)")
        db.execSQL("CREATE TABLE usage(day TEXT PRIMARY KEY, input INTEGER NOT NULL, output INTEGER NOT NULL, calls INTEGER NOT NULL)")
    }
    override fun onUpgrade(db:SQLiteDatabase,old:Int,new:Int) { error("Migration required") }
    fun ingest(id:String,group:String,source:String,sender:String,body:String,ts:Long,manual:Boolean=false):Boolean {
        if(body.isBlank()) return false
        val now=System.currentTimeMillis()
        val v=ContentValues().apply { put("id",id);put("grp",group);put("source",source);put("sender",Vault.seal(sender));put("body",Vault.seal(body));put("ts",ts);put("received",if(manual) now-601000 else now) }
        return writableDatabase.insertWithOnConflict("messages",null,v,SQLiteDatabase.CONFLICT_IGNORE)!=-1L
    }
    fun messages(where:String="1",args:Array<String> = emptyArray(),limit:Int=100):JSONArray {
        val a=JSONArray()
        readableDatabase.rawQuery("SELECT id,grp,source,sender,body,ts,received,state,error FROM messages WHERE "+where+" ORDER BY ts DESC, id DESC LIMIT "+limit,args).use { c ->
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
    fun ready(wait:Int):List<String> {
        val now=System.currentTimeMillis();val a=mutableListOf<String>()
        readableDatabase.rawQuery("SELECT grp FROM messages WHERE state IN ('PENDING','FAILED') GROUP BY grp HAVING MAX(received)<=? OR MIN(received)<=? ORDER BY MIN(received) LIMIT 12",arrayOf((now-wait*1000L).toString(),(now-600000L).toString())).use { c->while(c.moveToNext()) a.add(c.getString(0)) }
        return a
    }
    fun pending(group:String)=messages("grp=? AND state IN ('PENDING','FAILED')",arrayOf(group),50)
    fun fail(ids:List<String>,why:String) {
        val db=writableDatabase;db.beginTransaction()
        try { ids.forEach { db.execSQL("UPDATE messages SET state='FAILED',error=? WHERE id=?",arrayOf(why,it)) };db.setTransactionSuccessful() } finally { db.endTransaction() }
    }
    fun commit(group:String,pending:List<JSONObject>,items:JSONArray) {
        val db=writableDatabase;db.beginTransaction()
        try {
            val byId=pending.associateBy { it.getString("id") }
            val valid=byId.keys
            val seen=mutableSetOf<String>()
            for(item in items.objects()) {
                val action=item.getString("action")
                require(action in listOf("ORDER","CHANGE","CANCEL","UNCERTAIN","NOT_ORDER"))
                val ids=item.getJSONArray("message_ids").let { a->(0 until a.length()).map { a.getString(it) } }
                require(ids.isNotEmpty() && ids.all { it in valid })
                seen.addAll(ids)
                if(action=="NOT_ORDER") continue
                val fields=item.optJSONObject("fields") ?: JSONObject()
                val data=obj("action" to action,"target" to item.optString("target",""),"sender" to pending.first().getString("sender"),"source" to pending.first().getString("source"),"message_ids" to JSONArray(ids),"reason" to item.optString("reason"),"originals" to JSONArray(ids.map { byId.getValue(it) }))
                for(k in listOf("product","price","date","time","place","ribbon","notes")) data.put(k,fields.opt(k) ?: JSONObject.NULL)
                val complete=listOf("product","price","date","time","place","ribbon").all { !data.isNull(it) && data.optString(it).isNotBlank() }
                val status=if(action=="ORDER" && complete) "WAITING" else if(action=="CHANGE" || action=="CANCEL") "CHANGE_REVIEW" else "REVIEW"
                val id=digest(group+"|"+action+"|"+ids.sorted().joinToString(",")+"|"+fields.toString())
                val v=ContentValues().apply { put("id",id);put("grp",group);put("data",Vault.seal(data.toString()));put("status",status);put("created",System.currentTimeMillis());put("updated",System.currentTimeMillis()) }
                db.insertWithOnConflict("orders",null,v,SQLiteDatabase.CONFLICT_IGNORE)
                ids.forEach { db.execSQL("UPDATE messages SET pinned=1 WHERE id=?",arrayOf(it)) }
            }
            require(seen==valid) { "Incomplete message IDs" }
            valid.forEach { id-> val related=items.objects().filter { x-> val a=x.getJSONArray("message_ids"); (0 until a.length()).any { a.getString(it)==id } }
                val status=if(related.any { it.getString("action")!="NOT_ORDER" }) "ORDER" else "NOT_ORDER"
                db.execSQL("UPDATE messages SET state=?,error=NULL WHERE id=?",arrayOf(status,id))
            }
            db.setTransactionSuccessful()
        } finally { db.endTransaction() }
    }
    fun edit(id:String,fields:JSONObject) {
        val old=orders(limit=5000).objects().firstOrNull { it.getString("id")==id } ?: error("Order not found")
        require(old.getString("status") in listOf("WAITING","REVIEW"))
        for(k in listOf("product","price","date","time","place","ribbon","notes")) if(fields.has(k)) old.put(k,fields.get(k))
        val status=if(listOf("product","price","date","time","place","ribbon").all { !old.isNull(it) && old.optString(it).isNotBlank() }) "WAITING" else "REVIEW"
        writableDatabase.execSQL("UPDATE orders SET data=?,status=?,updated=? WHERE id=?",arrayOf(Vault.seal(old.toString()),status,System.currentTimeMillis(),id))
    }
    fun review(id:String,approve:Boolean,target:String) {
        val db=writableDatabase;db.beginTransaction()
        try {
            val all=orders(limit=5000).objects()
            val proposal=all.first { it.getString("id")==id && it.getString("status")=="CHANGE_REVIEW" }
            val now=System.currentTimeMillis()
            if(approve) {
                val old=all.first { it.getString("id")==target && it.getString("group")==proposal.getString("group") && it.getString("status") in listOf("WAITING","REVIEW") }
                val cancel=proposal.getString("action")=="CANCEL"
                if(!cancel) for(k in listOf("product","price","date","time","place","ribbon","notes")) if(!proposal.isNull(k) && proposal.optString(k).isNotBlank()) old.put(k,proposal.get(k))
                val complete=listOf("product","price","date","time","place","ribbon").all { !old.isNull(it) && old.optString(it).isNotBlank() }
                db.execSQL("UPDATE orders SET data=?,status=?,updated=? WHERE id=?",arrayOf(Vault.seal(old.toString()),if(cancel) "CANCELLED" else if(complete) "WAITING" else "REVIEW",now,target))
            }
            db.execSQL("UPDATE orders SET status=?,updated=? WHERE id=?",arrayOf(if(approve) "APPLIED" else "REJECTED",now,id))
            db.setTransactionSuccessful()
        } finally {db.endTransaction()}
    }
    fun purge(days:Int) { writableDatabase.delete("messages","pinned=0 AND state='NOT_ORDER' AND ts<?",arrayOf((System.currentTimeMillis()-days*86400000L).toString())) }
    fun usage(input:Int,output:Int) {
        val day=java.time.LocalDate.now().toString()
        val db=writableDatabase;db.beginTransaction()
        try {db.execSQL("INSERT OR IGNORE INTO usage VALUES(?,0,0,0)",arrayOf(day));db.execSQL("UPDATE usage SET input=input+?,output=output+?,calls=calls+1 WHERE day=?",arrayOf(input,output,day));db.setTransactionSuccessful()} finally {db.endTransaction()}
    }
    fun usageList():JSONArray {
        val a=JSONArray();readableDatabase.rawQuery("SELECT * FROM usage ORDER BY day DESC LIMIT 31",null).use { c->while(c.moveToNext()) a.put(obj("day" to c.getString(0),"input" to c.getLong(1),"output" to c.getLong(2),"calls" to c.getLong(3))) };return a
    }
}
