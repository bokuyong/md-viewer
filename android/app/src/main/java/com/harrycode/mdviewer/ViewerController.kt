package com.harrycode.mdviewer

import android.content.ActivityNotFoundException
import android.content.Intent
import android.net.Uri
import android.os.Process
import android.os.SystemClock
import android.util.Log
import android.widget.Toast
import androidx.activity.ComponentActivity
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.lifecycle.lifecycleScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.async
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import org.json.JSONArray

/**
 * 문서 하나를 읽고(IO) → 파싱·조립(Default) → WebView에 로드하는 흐름과 뷰어 상태를 관리.
 * WebView 생성(메인 스레드)과 파일 읽기·파싱(백그라운드)이 겹쳐 진행되어 콜드 스타트가 짧아진다.
 */
class ViewerController(
    private val activity: ComponentActivity,
    private val store: Store,
    private val onOpenDoc: (DocRef) -> Unit,
    private val onResolved: (DocRef, DocRef) -> Unit,
) : MdWebView.Listener {

    data class TocItem(val level: Int, val text: String, val id: String)

    // Compose 상태: 렌더러가 죽어 새 WebView로 바뀌면 화면(AndroidView)이 다시 붙도록
    var web by mutableStateOf<MdWebView?>(null)
        private set
    /** WebView가 교체될 때마다 증가 — ViewerScreen에서 AndroidView의 key로 사용 */
    var webGeneration by mutableIntStateOf(0)
        private set

    var current by mutableStateOf<DocRef?>(null)
        private set
    var loading by mutableStateOf(false)
        private set
    var error by mutableStateOf<String?>(null)
        private set
    var ready by mutableStateOf(false)
        private set
    var findTotal by mutableIntStateOf(0)
        private set
    var findIndex by mutableIntStateOf(-1)
        private set

    private var modalOpen = false
    private var loadJob: Job? = null
    private var t0 = 0L
    private var tRead = 0L
    private var tParse = 0L
    @Volatile private var ioMs = 0L
    @Volatile private var renderMs = 0L
    @Volatile private var normMs = 0L
    @Volatile private var isHtml = false
    @Volatile private var assembleMs = 0L
    private var tLoad = 0L
    private var bytes = 0
    private var pendingHtml: String? = null
    var effectiveTheme: String = "light"
    var fontSize: Int = store.fontSize

    fun ensureWebView(): MdWebView {
        web?.let { if (it.alive) return it }
        val w = WebViewPool.acquire(activity)
        w.listener = this
        w.setBackgroundColor(if (effectiveTheme == "dark") 0xFF0D1117.toInt() else 0xFFFFFFFF.toInt())
        web = w
        webGeneration++
        pendingHtml?.let { loadIntoWeb(it) }
        return w
    }

    fun release() {
        web?.let { WebViewPool.release(it, activity.applicationContext) }
        web = null
    }

    /** @param startUptime 인텐트를 받은 시각(SystemClock.uptimeMillis) — ready까지 시간 측정용 */
    fun open(doc: DocRef, startUptime: Long = SystemClock.uptimeMillis()) {
        saveScroll()
        loadJob?.cancel()
        current = doc
        loading = true
        ready = false
        error = null
        modalOpen = false
        findTotal = 0
        findIndex = -1
        t0 = startUptime
        val attrs = htmlAttrs()
        loadJob = activity.lifecycleScope.launch {
            try {
                // 이름·상대경로 폴더 조회와 파일 읽기를 병렬로
                val (resolved, raw) = coroutineScope {
                    val r = async(Dispatchers.IO) {
                        resolve(doc).also { d ->
                            isHtml = d.forceHtml || Docs.isHtmlName(d.name) ||
                                (d.uri != null && Docs.isHtmlMime(activity, Uri.parse(d.uri)))
                        }
                    }
                    val b = async(Dispatchers.IO) {
                        val t = SystemClock.uptimeMillis()
                        Docs.readBytes(activity, doc).also { ioMs = SystemClock.uptimeMillis() - t }
                    }
                    r.await() to b.await()
                }
                tRead = SystemClock.uptimeMillis() - t0
                if (resolved != doc) {
                    current = resolved
                    onResolved(doc, resolved)
                }
                val html = withContext(Dispatchers.Default) {
                    val tp = SystemClock.uptimeMillis()
                    val md = PageAssembler.normalizeUtf8(raw)
                    val tn = SystemClock.uptimeMillis()
                    normMs = tn - tp
                    // HTML 문서는 변환 없이 본문 그대로 {{CONTENT}}에 (보안은 template CSP가 담당)
                    val frag = if (isHtml) md else NativeRenderer.render(md, md.size) ?: throw IllegalStateException("render null")
                    val tr = SystemClock.uptimeMillis()
                    renderMs = tr - tn
                    PageAssembler.assemble(activity, frag, attrs).also { assembleMs = SystemClock.uptimeMillis() - tr }
                }
                bytes = raw.size
                tParse = SystemClock.uptimeMillis() - t0 - tRead
                if (resolved.uri != null) store.addRecent(resolved)
                val w = web
                if (w != null && w.alive) loadIntoWeb(html) else pendingHtml = html
            } catch (e: kotlinx.coroutines.CancellationException) {
                throw e
            } catch (e: Exception) {
                Log.w(MdWebView.TAG, "open failed: ${doc.uri}", e)
                loading = false
                error = activity.getString(R.string.error_open)
            } catch (e: OutOfMemoryError) {
                loading = false
                error = activity.getString(R.string.error_render)
            }
        }
    }

    private fun resolve(doc: DocRef): DocRef {
        val u = doc.uri ?: return doc
        if (doc.name.isNotEmpty() && doc.folder != null) return doc
        val uri = Uri.parse(u)
        val name = doc.name.ifEmpty { Docs.displayName(activity, uri) }
        val folder = doc.folder ?: Docs.guessFolder(activity, uri, store.folders().map { it.treeUri })
        return DocRef(u, name, folder, doc.text, doc.forceHtml)
    }

    private fun loadIntoWeb(html: String) {
        pendingHtml = null
        val w = web ?: return
        w.folder = current?.folder
        tLoad = SystemClock.uptimeMillis() - t0
        w.loadDataWithBaseURL(MdWebView.BASE_URL, html, "text/html", "utf-8", null)
    }

    private fun htmlAttrs(): String = " class=\"theme-$effectiveTheme\" style=\"--fs:${fontSize}px\""

    override fun onMessage(type: String, payload: Any?) {
        when (type) {
            "ready" -> {
                val now = SystemClock.uptimeMillis()
                val total = now - t0
                val sinceProcess = now - Process.getStartUptimeMillis()
                Log.i(
                    "MdvTiming",
                    "ready name=${current?.name} bytes=$bytes html=$isHtml io=${ioMs}ms utf8=${normMs}ms render=${renderMs}ms assemble=${assembleMs}ms " +
                        "loadStart@${tLoad}ms intent→ready=${total}ms process→ready=${sinceProcess}ms info=$payload"
                )
                loading = false
                ready = true
                web?.clearHistory()
                applyTheme(effectiveTheme)
                applyFontSize(fontSize)
                val key = current?.key
                if (key != null) {
                    val r = store.scrollOf(key)
                    if (r > 0f) js("mdview.restoreScroll($r)")
                }
            }
            "link" -> onLink(payload as? String ?: return)
            "modal" -> modalOpen = payload == true
        }
    }

    private var crashCount = 0
    private var crashKey: String? = null

    override fun onRendererGone() {
        web?.let { it.listener = null; it.detachFromParent(); it.destroy() }
        web = null
        ready = false
        val doc = current
        // 같은 문서에서 렌더러가 계속 죽으면 무한 재시도하지 않고 오류 표시
        if (doc?.key == crashKey) crashCount++ else { crashKey = doc?.key; crashCount = 1 }
        ensureWebView()
        if (doc != null) {
            if (crashCount <= 2) open(doc) else {
                loading = false
                error = activity.getString(R.string.error_render)
            }
        }
    }

    /** 디버그 전용: 렌더러 크래시 복구 경로 시험용 */
    fun debugCrashRenderer() {
        if (BuildConfig.DEBUG) web?.loadUrl("chrome://crash")
    }

    private fun onLink(href: String) {
        val scheme = href.substringBefore(':', "").lowercase()
        if (scheme == "http" || scheme == "https" || scheme == "mailto") {
            try {
                activity.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(href)).addCategory(Intent.CATEGORY_BROWSABLE))
            } catch (_: ActivityNotFoundException) {
                Toast.makeText(activity, R.string.no_app, Toast.LENGTH_SHORT).show()
            }
            return
        }
        if (scheme.isNotEmpty() && !href.startsWith("./") && !href.startsWith("../")) return // javascript: 등 무시
        // 상대 경로 .md 링크 → 같은 앱에서 열기
        val path = Uri.decode(href.substringBefore('#').substringBefore('?'))
        val folder = current?.folder ?: return
        if (!Docs.isMdName(path)) return
        activity.lifecycleScope.launch {
            val doc = withContext(Dispatchers.IO) { Docs.resolveDoc(activity, folder, path) }
            if (doc != null) onOpenDoc(doc)
        }
    }

    fun js(code: String, cb: ((String?) -> Unit)? = null) {
        val w = web
        if (w == null) {
            cb?.invoke(null)
            return
        }
        w.evaluateJavascript(code) { cb?.invoke(it) }
    }

    /** 뒤로가기: 먼저 mdview.back()으로 모달을 닫아 보고, 닫은 게 없으면 onNotHandled */
    fun back(onNotHandled: () -> Unit) {
        if (!ready) return onNotHandled()
        js("mdview.back()") { r -> if (r != "true") onNotHandled() }
    }

    fun saveScroll() {
        val key = current?.key ?: return
        if (!ready) return
        js("mdview.scrollRatio()") { r -> r?.toFloatOrNull()?.let { store.setScroll(key, it) } }
    }

    fun toc(cb: (List<TocItem>) -> Unit) {
        js("mdview.toc()") { r ->
            val list = try {
                // evaluateJavascript 결과는 JSON 인코딩된 문자열 → 한 번 풀면 toc JSON
                val s = JSONArray("[$r]").getString(0)
                val arr = JSONArray(s)
                (0 until arr.length()).map {
                    val o = arr.getJSONObject(it)
                    TocItem(o.getInt("level"), o.getString("text"), o.getString("id"))
                }
            } catch (_: Exception) {
                emptyList()
            }
            cb(list)
        }
    }

    fun scrollTo(id: String) = js("mdview.scrollTo(${jsStr(id)})")

    fun find(q: String) {
        if (q.isEmpty()) { clearFind(); return }
        js("mdview.find(${jsStr(q)})") { r ->
            findTotal = r?.toIntOrNull() ?: 0
            findIndex = if (findTotal > 0) 0 else -1
        }
    }

    fun findNext() = js("mdview.findNext()") { r -> findIndex = r?.toIntOrNull() ?: -1 }
    fun findPrev() = js("mdview.findPrev()") { r -> findIndex = r?.toIntOrNull() ?: -1 }
    fun clearFind() {
        findTotal = 0; findIndex = -1
        js("mdview.clearFind()")
    }

    fun applyTheme(t: String) {
        effectiveTheme = t
        web?.setBackgroundColor(if (t == "dark") 0xFF0D1117.toInt() else 0xFFFFFFFF.toInt())
        if (ready) js("mdview.setTheme('$t')")
    }

    fun applyFontSize(px: Int) {
        fontSize = px
        if (ready) js("mdview.setFontSize($px)")
    }

    private fun jsStr(s: String): String = org.json.JSONObject.quote(s)
}
