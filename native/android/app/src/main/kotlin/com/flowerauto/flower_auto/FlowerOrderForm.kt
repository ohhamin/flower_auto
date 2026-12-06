package com.flowerauto.flower_auto

import org.json.JSONObject

object FlowerOrderForm {
    val productCodes=linkedMapOf("근조(특특대)" to 40,"근조바구니(대)" to 46,"용수바구니" to 47,"축하3단" to 1,"축하3단(특)" to 2,"축하3단(특대)" to 3,"축하(4단)" to 4,"축하(5단)" to 5,"축하오브제(기본)" to 6,"축하오브제(생화)" to 7,"축하(쌀화환10kg)" to 16,"축하(쌀화환20kg)" to 17,"축하3단(광역시)" to 31,"축하오브제2단" to 43,"축하오브제2단(생화)" to 44,"축하3단(특특대)" to 56,"근조3단" to 8,"근조3단(특)" to 9,"근조3단(특대)" to 10,"근조(4단)" to 11,"근조(5단)" to 12,"근조바구니" to 13,"근조(짱구2단)" to 14,"근조오브제(기본)" to 15,"근조(쌀화환10kg)" to 18,"근조(쌀화환20kg)" to 19,"근조3단(광역시)" to 32,"근조오브제2단" to 33,"스탠드1단(짱구1단)" to 41,"근조3단(대)" to 51,"스탠드2단(짱구2단)" to 53,"근조(짱구1단)" to 54,"용수바구니(특)" to 55,"근조3단(특특대)" to 57,"동양란" to 27,"서양란" to 23,"꽃바구니" to 24,"꽃다발" to 25,"과일바구니" to 28,"관엽" to 29,"분재" to 35)
    val products=productCodes.keys.toList()
    // Unresolved product is a WebView draft only; never save it as AI-confirmed data.
    fun draftProduct(o:JSONObject):String {
        val known=o.optString("product")
        if(known in productCodes) return known
        val context=listOf("productDetail","ribbon","notes","place").joinToString(" ") { if(o.isNull(it)) "" else o.optString(it) }
        val mourning=listOf("근조","장례","부고","빈소","명복","조문","상주").any { context.contains(it) }
        val celebration=listOf("축하","결혼","웨딩","예식","개업","축결혼","祝結婚","축발전","축개업").any { context.contains(it) }
        return if(celebration && !mourning) "축하3단" else "근조3단"
    }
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
