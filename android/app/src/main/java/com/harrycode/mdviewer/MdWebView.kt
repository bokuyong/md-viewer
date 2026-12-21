package com.harrycode.mdviewer

import android.annotation.SuppressLint
import android.app.Activity
import android.content.Context
import android.content.MutableContextWrapper
import android.graphics.Color
import android.net.Uri
import android.os.Handler
import android.os.Looper
import android.util.Log
import android.view.ViewGroup
import android.webkit.ConsoleMessage
import android.webkit.JavascriptInterface
import android.webkit.RenderProcessGoneDetail
import android.webkit.WebChromeClient
import android.webkit.WebResourceRequest
import android.webkit.WebResourceResponse
import android.webkit.WebSettings
import android.webkit.WebView
import android.webkit.WebViewClient
import java.io.ByteArrayInputStream

/**
 * 문서 표시용 WebView. 보안 원칙:
 *  - 매니페스트에 INTERNET 권한 없음 + blockNetworkLoads
 *  - http/https 요청은 shouldInterceptRequest에서 빈 응답
 *  - 페이지 이동(shouldOverrideUrlLoading)은 전부 거부. 링크는 viewer.js가 브리지 `link`로 넘긴다.
 *  - 문서 속 스크립트는 template의 CSP(nonce)가 막는다.
 * 상대 경로 이미지: 기준 URL `mdview://doc/`의 하위 경로를 문서 폴더(FolderRef)에서 찾아 응답한다.
 */
@SuppressLint("SetJavaScriptEnabled", "ViewConstructor")
class MdWebView(ctx: MutableContextWrapper) : WebView(ctx) {

    interface Listener {
        fun onMessage(type: String, payload: Any?)
        fun onRendererGone()
    }

    @Volatile var listener: Listener? = null
    @Volatile var folder: FolderRef? = null
    var alive = true
        private set

    private val main = Handler(Looper.getMainLooper())

    init {
        settings.apply {
            javaScriptEnabled = true
            blockNetworkLoads = true
            allowFileAccess = false
            allowContentAccess = false
            domStorageEnabled = false
            javaScriptCanOpenWindowsAutomatically = false
            setSupportMultipleWindows(false)
            mediaPlaybackRequiresUserGesture = true
            cacheMode = WebSettings.LOAD_NO_CACHE
            textZoom = 100
            setSupportZoom(true)
            builtInZoomControls = true
            displayZoomControls = false
            loadWithOverviewMode = false
            useWideViewPort = true
            if (android.os.Build.VERSION.SDK_INT >= 26) safeBrowsingEnabled = false
        }
        isVerticalScrollBarEnabled = true
        setBackgroundColor(Color.TRANSPARENT)
        addJavascriptInterface(Bridge(), "MdviewBridge")
        webViewClient = Client()
        webChromeClient = object : WebChromeClient() {
            override fun onConsoleMessage(m: ConsoleMessage): Boolean {
                Log.d(TAG, "console[${m.messageLevel()}] ${m.message()}")
                return true
            }
        }
    }

    inner class Bridge {
        @JavascriptInterface
        fun postMessage(msg: String) {
            val o = try { org.json.JSONObject(msg) } catch (_: Exception) { return }
            val type = o.optString("type")
            val payload = o.opt("payload")
            main.post { listener?.onMessage(type, payload) }
        }
    }

    private inner class Client : WebViewClient() {
        override fun shouldOverrideUrlLoading(view: WebView, request: WebResourceRequest): Boolean = true

        @Deprecated("Deprecated in Java")
        override fun shouldOverrideUrlLoading(view: WebView, url: String): Boolean = true

        override fun shouldInterceptRequest(view: WebView, request: WebResourceRequest): WebResourceResponse? {
            val url = request.url
            // loadDataWithBaseURL의 본문 자체가 data: 요청으로 들어오므로 data:/about:은 통과
            if (url.scheme == "data" || url.scheme == "about") return null
            if (url.scheme == BASE_SCHEME && url.host == BASE_HOST) {
                // 인코딩된 경로를 정확히 한 번만 디코딩한다(%252e 같은 이중 인코딩이 ../ 로 풀리지 않게)
                val rel = Uri.decode(url.encodedPath?.trimStart('/').orEmpty())
                val mime = Docs.mimeOf(rel)
                val f = folder
                // 이미지 확장자만 제공
                if (rel.isNotEmpty() && f != null && mime.startsWith("image/")) {
                    val s = Docs.openRelative(context, f, rel)
                    if (s != null) return WebResourceResponse(mime, null, s)
                }
            }
            // 그 밖의 모든 요청(http/https/file/content/알 수 없는 스킴)은 빈 응답으로 차단
            return WebResourceResponse("text/plain", "utf-8", 404, "Blocked", emptyMap(), ByteArrayInputStream(ByteArray(0)))
        }

        override fun onRenderProcessGone(view: WebView, detail: RenderProcessGoneDetail): Boolean {
            Log.w(TAG, "renderer gone crash=${detail.didCrash()}")
            alive = false
            main.post { listener?.onRendererGone() }
            return true
        }
    }

    fun attachTo(activity: Activity) {
        (context as MutableContextWrapper).baseContext = activity
    }

    fun detachFromParent() {
        (parent as? ViewGroup)?.removeView(this)
    }

    companion object {
        const val TAG = "MdView"
        const val BASE_SCHEME = "mdview"
        const val BASE_HOST = "doc"
        const val BASE_URL = "mdview://doc/"
    }
}

/** 앱 시작 시 WebView를 미리 하나 만들어 두고(콜드 스타트 단축) 재사용한다. */
object WebViewPool {
    private var idle: MdWebView? = null

    private fun create(app: Context): MdWebView {
        val w = MdWebView(MutableContextWrapper(app))
        // 엔진·렌더러 프로세스를 미리 띄운다
        w.loadDataWithBaseURL(MdWebView.BASE_URL, "<!doctype html><html></html>", "text/html", "utf-8", null)
        return w
    }

    fun acquire(activity: Activity): MdWebView {
        val w = idle?.takeIf { it.alive } ?: create(activity.applicationContext)
        idle = null
        w.attachTo(activity)
        return w
    }

    fun release(w: MdWebView, app: Context) {
        w.listener = null
        w.folder = null
        w.detachFromParent()
        if (idle == null && w.alive) {
            (w.context as MutableContextWrapper).baseContext = app
            idle = w
        } else {
            w.destroy()
        }
    }
}
