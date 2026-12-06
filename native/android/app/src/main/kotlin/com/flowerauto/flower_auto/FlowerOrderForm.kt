package com.flowerauto.flower_auto

import org.json.JSONObject

object FlowerOrderForm {
    val products=listOf("근조(특특대)","근조바구니(대)","용수바구니","축하3단","축하3단(특)","축하3단(특대)","축하(4단)","축하(5단)","축하오브제(기본)","축하오브제(생화)","축하(쌀화환10kg)","축하(쌀화환20kg)","축하3단(광역시)","축하오브제2단","축하오브제2단(생화)","축하3단(특특대)","근조3단","근조3단(특)","근조3단(특대)","근조(4단)","근조(5단)","근조바구니","근조(짱구2단)","근조오브제(기본)","근조(쌀화환10kg)","근조(쌀화환20kg)","근조3단(광역시)","근조오브제2단","스탠드1단(짱구1단)","근조3단(대)","스탠드2단(짱구2단)","근조(짱구1단)","용수바구니(특)","근조3단(특특대)","동양란","서양란","꽃바구니","꽃다발","과일바구니","관엽","분재")
    val fields=listOf("product","productDetail","quantity","price","originalAmount","settlementBase","settlementTotal","photoRequest","recipient","mobile","telephone","date","deliveryMode","time","place","addressDetail","messageType","ribbon","orderer","ribbonSender1","ribbonSender2","ribbonSender3","ribbonSender4","ribbonSender5","notes")
    private val numeric=setOf("quantity","price","originalAmount","settlementBase","settlementTotal")
    val messageTypes=listOf("카드만","리본만","카드+리본 모두")
    val modes=listOf("즉시발송","시간 지정")
    fun normalize(o:JSONObject,defaults:Boolean=true) {
        for(k in fields) {
            if(o.isNull(k)) continue
            if(k in numeric) {
                val n=o.opt(k).toString().toLongOrNull()
                o.put(k,if(n!=null && n>=0 && (k!="quantity" || n in 1L..10000L)) n else JSONObject.NULL)
            } else if(o.opt(k) !is String || o.optString(k).isBlank()) o.put(k,JSONObject.NULL)
            else o.put(k,o.getString(k).trim())
        }
        if(!o.isNull("product") && o.optString("product") !in products) {
            if(o.isNull("productDetail")) o.put("productDetail",o.optString("product"))
            o.put("product",JSONObject.NULL)
        }
        if(!o.isNull("date")) try { java.time.LocalDate.parse(o.getString("date")) } catch(_:Exception) { o.put("date",JSONObject.NULL) }
        if(!o.isNull("time")) try { require(Regex("([01][0-9]|2[0-3]):[0-5][0-9]").matches(o.getString("time")));java.time.LocalTime.parse(o.getString("time")) } catch(_:Exception) { o.put("time",JSONObject.NULL) }
        if(!o.isNull("deliveryMode") && o.optString("deliveryMode") !in modes) o.put("deliveryMode",JSONObject.NULL)
        if(!o.isNull("messageType") && o.optString("messageType") !in messageTypes) o.put("messageType",JSONObject.NULL)
        if(!o.isNull("photoRequest") && o.optString("photoRequest") !in listOf("요청","미요청")) o.put("photoRequest",JSONObject.NULL)
        if(defaults) {
            if(o.isNull("quantity")) o.put("quantity",1)
            if(o.isNull("messageType")) o.put("messageType","리본만")
            if(o.isNull("photoRequest")) o.put("photoRequest","미요청")
            if(o.isNull("deliveryMode") && !o.isNull("time")) o.put("deliveryMode","시간 지정")
        }
    }
    fun complete(o:JSONObject):Boolean {
        val required=listOf("orderer","product","quantity","recipient","mobile","date","place","deliveryMode","messageType")
        if(required.any { o.isNull(it) || o.optString(it).isBlank() }) return false
        if(o.optString("product") !in products || o.optLong("quantity",0)<=0 || o.optString("messageType") !in messageTypes || o.optString("deliveryMode") !in modes) return false
        if(o.optString("deliveryMode")=="시간 지정" && (o.isNull("time") || o.optString("time").isBlank())) return false
        if(o.optString("messageType")!="카드만" && (o.isNull("ribbon") || o.optString("ribbon").isBlank() || o.isNull("ribbonSender1") || o.optString("ribbonSender1").isBlank())) return false
        return true
    }
}
