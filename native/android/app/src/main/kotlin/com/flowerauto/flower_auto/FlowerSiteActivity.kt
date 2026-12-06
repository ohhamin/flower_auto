package com.flowerauto.flower_auto

import android.app.Activity
import android.app.AlertDialog
import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.net.http.SslError
import android.os.Bundle
import android.os.Message
import android.view.View
import android.view.ViewGroup
import android.webkit.CookieManager
import android.webkit.SslErrorHandler
import android.webkit.WebChromeClient
import android.webkit.WebResourceRequest
import android.webkit.WebSettings
import android.webkit.WebView
import android.webkit.WebViewClient
import android.widget.Button
import android.widget.FrameLayout
import android.widget.LinearLayout
import android.widget.HorizontalScrollView
import android.widget.Toast
import org.json.JSONObject

class FlowerSiteActivity:Activity() {
    companion object {
        private const val HOST="xn--js0b539d.net"
        private const val BASE="https://"+HOST
        private const val ORDER=BASE+"/index.php?mid=order1"
    }
    private lateinit var area:FrameLayout
    private lateinit var main:WebView
    private var popup:WebView?=null
    private var order:JSONObject?=null
    private var autoFilled=false
    private var filling=false
    private val fillScript by lazy { assets.open("flower_autofill.js").bufferedReader().use { it.readText() } }
    private fun allowed(u:Uri):Boolean {
        return u.scheme.equals("https",true) && (u.host.equals(HOST,true) || u.host.equals("꽃팡.net",true)) && (u.port==-1 || u.port==443) && u.userInfo==null
    }
    private fun toast(s:String)=Toast.makeText(this,s,Toast.LENGTH_SHORT).show()
    override fun onCreate(savedInstanceState:Bundle?) {
        super.onCreate(savedInstanceState)
        actionBar?.hide()
        autoFilled=savedInstanceState?.getBoolean("autoFilled",false) ?: false
        order=try { Store.get(this).order(intent.getStringExtra("orderId").orEmpty()) } catch(_:Exception) { null }
        val column=LinearLayout(this).apply { orientation=LinearLayout.VERTICAL }
        val bar=LinearLayout(this).apply { orientation=LinearLayout.HORIZONTAL }
        fun button(text:String,action:()->Unit) { bar.addView(Button(this).apply { this.text=text;setAllCaps(false);setOnClickListener { action() } }) }
        button("닫기"){ if(popup!=null) closePopup() else finish() }
        button("자동 입력"){ fillCurrent(true) }
        button("본부발주"){ closePopup();main.loadUrl(ORDER) }
        button("주문정보"){ showOrderFields() }
        button("폼 구조"){ copyFormStructure() }
        button("외부 브라우저"){ try { startActivity(Intent(Intent.ACTION_VIEW,Uri.parse(ORDER))) } catch(_:Exception) { toast("브라우저를 열 수 없습니다.") } }
        column.addView(HorizontalScrollView(this).apply { isHorizontalScrollBarEnabled=false;addView(bar) })
        area=FrameLayout(this)
        column.addView(area,LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT,0,1f))
        setContentView(column)
        column.setOnApplyWindowInsetsListener { v,insets ->
            v.setPadding(insets.systemWindowInsetLeft,insets.systemWindowInsetTop,insets.systemWindowInsetRight,insets.systemWindowInsetBottom)
            insets.consumeSystemWindowInsets()
        }
        column.requestApplyInsets()
        CookieManager.getInstance().setAcceptCookie(true)
        main=createWeb(false)
        area.addView(main,FrameLayout.LayoutParams(-1,-1))
        if(savedInstanceState==null || main.restoreState(savedInstanceState)==null) main.loadUrl(ORDER)
    }
    private fun createWeb(child:Boolean):WebView {
        val w=WebView(this)
        w.settings.apply {
            javaScriptEnabled=true
            domStorageEnabled=true
            allowFileAccess=false
            allowContentAccess=false
            mixedContentMode=WebSettings.MIXED_CONTENT_NEVER_ALLOW
            javaScriptCanOpenWindowsAutomatically=false
            setSupportMultipleWindows(!child)
            setSupportZoom(true)
            builtInZoomControls=true
            displayZoomControls=false
            useWideViewPort=true
            loadWithOverviewMode=true
        }
        CookieManager.getInstance().setAcceptThirdPartyCookies(w,false)
        w.webViewClient=object:WebViewClient() {
            override fun shouldOverrideUrlLoading(view:WebView,request:WebResourceRequest):Boolean {
                if(!request.isForMainFrame) return false
                if(allowed(request.url)) return false
                toast("꽃팡 HTTPS 이외의 이동은 차단됩니다.")
                return true
            }
            override fun onPageStarted(view:WebView,url:String,favicon:android.graphics.Bitmap?) {
                // Extra guard for unexpected top-level navigation.
                if(url!="about:blank" && !allowed(Uri.parse(url))) view.stopLoading()
            }
            override fun onPageFinished(view:WebView,url:String) {
                CookieManager.getInstance().flush()
                if(view===main && !autoFilled && allowed(Uri.parse(url))) {
                    view.postDelayed({ if(!isFinishing && !isDestroyed && view.url==url && popup==null && !autoFilled) fillCurrent(false) },800)
                }
            }
            override fun onReceivedSslError(view:WebView,handler:SslErrorHandler,error:SslError) {
                handler.cancel()
                toast("꽃팡 HTTPS 인증서 오류로 연결을 중단했습니다.")
            }
        }
        w.webChromeClient=object:WebChromeClient() {
            override fun onCreateWindow(view:WebView,isDialog:Boolean,isUserGesture:Boolean,resultMsg:Message):Boolean {
                if(child || !isUserGesture || !allowed(Uri.parse(view.url.orEmpty()))) return false
                closePopup()
                val next=createWeb(true)
                popup=next
                main.visibility=View.INVISIBLE
                area.addView(next,FrameLayout.LayoutParams(-1,-1))
                val transport=resultMsg.obj as WebView.WebViewTransport
                transport.webView=next
                resultMsg.sendToTarget()
                return true
            }
            override fun onCloseWindow(window:WebView) {
                if(window===popup) closePopup()
            }
        }
        return w
    }
    private fun closePopup() {
        val w=popup ?: return
        popup=null
        area.removeView(w)
        w.stopLoading()
        w.destroy()
        main.visibility=View.VISIBLE
        CookieManager.getInstance().flush()
    }
    private fun copy(text:String) {
        val clip=ClipData.newPlainText("FlowerAuto",text)
        if(android.os.Build.VERSION.SDK_INT>=33) clip.description.extras=android.os.PersistableBundle().apply { putBoolean("android.content.extra.IS_SENSITIVE",true) }
        (getSystemService(Context.CLIPBOARD_SERVICE) as ClipboardManager).setPrimaryClip(clip)
        toast("복사했습니다.")
    }
    private fun showOrderFields() {
        val o=order ?: run { toast("주문정보가 없습니다.");return }
        val labels=linkedMapOf("product" to "상품명","productDetail" to "상세 상품명","quantity" to "수량","price" to "고객 주문금액","originalAmount" to "원청액","recipient" to "받는 분","mobile" to "휴대폰","telephone" to "전화번호","date" to "배달일","deliveryMode" to "배달 방식","time" to "요청시간","place" to "배송지 검색어","addressDetail" to "상세 장소","messageType" to "메시지 종류","ribbon" to "경조사어","ribbonSender1" to "리본글 1","ribbonSender2" to "리본글 2","ribbonSender3" to "리본글 3","ribbonSender4" to "리본글 4","ribbonSender5" to "리본글 5","notes" to "요청사항")
        val rows=labels.entries.filter { !o.isNull(it.key) && o.optString(it.key).isNotBlank() }
        if(rows.isEmpty()) { toast("입력된 정보가 없습니다.");return }
        AlertDialog.Builder(this).setTitle("발주 정보 · 항목을 눌러 복사")
            .setItems(rows.map { it.value+" : "+o.optString(it.key) }.toTypedArray()) { _,i -> copy(o.optString(rows[i].key)) }
            .setNegativeButton("닫기",null).show()
    }
    private fun fillCurrent(explicit:Boolean) {
        val o=order ?: run { if(explicit) toast("주문정보가 없습니다.");return }
        val w=popup ?: main
        val url=w.url.orEmpty()
        val u=Uri.parse(url)
        if(!allowed(u) || filling) return
        // Do not expose credentials, original messages, sales amounts or other orders.
        val keys=listOf("productDetail","quantity","originalAmount","photoRequest","recipient","mobile","telephone","date","deliveryMode","time","addressDetail","messageType","ribbon","ribbonSender1","ribbonSender2","ribbonSender3","ribbonSender4","ribbonSender5","notes","place")
        val data=JSONObject()
        keys.forEach { key -> if(!o.isNull(key) && o.optString(key).isNotBlank()) data.put(key,o.optString(key)) }
        val js=try { "("+fillScript+")(JSON.parse("+JSONObject.quote(data.toString())+"),"+explicit+")" } catch(_:Exception) { if(explicit) toast("자동 입력 모듈을 읽지 못했습니다.");return }
        filling=true
        w.evaluateJavascript(js) { raw ->
            filling=false
            if(isDestroyed || isFinishing || w.url!=url) return@evaluateJavascript
            val report=try { JSONObject(raw ?: "{}") } catch(_:Exception) { JSONObject() }
            val screen=report.optString("screen")
            if(screen!="order" && screen!="address") {
                if(explicit) toast("본부발주 또는 배송지 검색 화면에서 실행해주세요.")
                return@evaluateJavascript
            }
            if(screen=="order" && w===main && report.optInt("filled",0)>0) autoFilled=true
            val done=report.optJSONArray("done") ?: org.json.JSONArray()
            val skipped=report.optJSONArray("skipped") ?: org.json.JSONArray()
            fun list(a:org.json.JSONArray)=(0 until a.length()).map { a.getString(it) }.joinToString(", ")
            if(explicit) AlertDialog.Builder(this)
                .setTitle("자동 입력 결과")
                .setMessage("입력 완료: "+done.length()+"개\n"+list(done)+"\n\n직접 확인: "+list(skipped)+"\n\n상품과 배송지를 선택하고 결제액을 확인해주세요. 자동 발주는 하지 않습니다.")
                .setPositiveButton("확인",null).show()
            else if(done.length()>0) toast("자동 입력 "+done.length()+"개 · 나머지는 직접 확인")
        }
    }
    private fun copyFormStructure() {
        val w=popup ?: main
        val u=Uri.parse(w.url.orEmpty())
        val form=allowed(u)
        if(!form) { toast("본부발주 또는 배송지 검색 화면에서 실행하세요.");return }
        // Only inspect a recognized order or address screen, never login or account screens.
        val script="""(()=>{const text=(document.body?.innerText||'').replace(/\s/g,'');if(!((text.includes('배송지')&&text.includes('경조사어')&&text.includes('발주하기'))||(text.includes('도로명주소')&&text.includes('지번주소')&&text.includes('검색'))))return null;return Array.from(document.querySelectorAll('input,select,textarea,button')).filter(e=>!['hidden','password'].includes((e.type||'').toLowerCase())).map(e=>({tag:e.tagName,type:e.type||'',id:e.id||'',name:e.name||'',label:Array.from(e.labels||[]).map(x=>(x.innerText||'').trim()).join(' ').slice(0,80)})).slice(0,250)})()"""
        w.evaluateJavascript(script) { result ->
            if(result==null || result=="null") toast("폼 정보를 읽지 못했습니다.") else copy(result)
        }
    }
    @Deprecated("Deprecated in Java")
    override fun onBackPressed() {
        val p=popup
        if(p!=null) { if(p.canGoBack()) p.goBack() else closePopup() }
        else if(main.canGoBack()) main.goBack() else finish()
    }
    override fun onSaveInstanceState(outState:Bundle) { outState.putBoolean("autoFilled",autoFilled);main.saveState(outState);super.onSaveInstanceState(outState) }
    override fun onPause() { CookieManager.getInstance().flush();super.onPause() }
    override fun onDestroy() {
        closePopup()
        area.removeView(main)
        main.stopLoading()
        main.destroy()
        super.onDestroy()
    }
}
