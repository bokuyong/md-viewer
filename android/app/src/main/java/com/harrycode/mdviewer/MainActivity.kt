package com.harrycode.mdviewer

import android.Manifest
import android.content.ContentResolver
import android.content.Intent
import android.content.res.Configuration
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Looper
import android.os.SystemClock
import android.provider.DocumentsContract
import android.widget.Toast
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.core.content.FileProvider
import androidx.lifecycle.lifecycleScope
import com.harrycode.mdviewer.ui.AppRoot
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.io.File

sealed class Screen {
    data object Home : Screen()
    data class Folder(val treeUri: String, val dirId: String, val title: String) : Screen()
    data class Viewer(val doc: DocRef) : Screen()
}

class MainActivity : ComponentActivity() {
    lateinit var store: Store
        private set
    lateinit var viewer: ViewerController
        private set

    val stack = mutableStateListOf<Screen>()
    var themeSetting by mutableStateOf("system")
    var fontSize by mutableIntStateOf(16)

    // 홈 화면 데이터
    val recents = mutableStateListOf<Store.Recent>()
    val folders = mutableStateListOf<Store.SavedFolder>()
    val scanned = mutableStateListOf<File>()
    var scanning by mutableStateOf(false)
    var allFilesGranted by mutableStateOf(false)

    private val openDoc = registerForActivityResult(ActivityResultContracts.OpenDocument()) { uri ->
        if (uri != null) {
            takePersistable(uri)
            openUri(uri, SystemClock.uptimeMillis())
        }
    }

    private val openTree = registerForActivityResult(ActivityResultContracts.OpenDocumentTree()) { uri ->
        if (uri != null) {
            takePersistable(uri)
            lifecycleScope.launch {
                val name = withContext(Dispatchers.IO) { runCatching { Docs.treeName(this@MainActivity, uri) }.getOrDefault("폴더") }
                store.addFolder(Store.SavedFolder(uri.toString(), name))
                refreshHome()
                push(Screen.Folder(uri.toString(), DocumentsContract.getTreeDocumentId(uri), name))
            }
        }
    }

    private val requestRead = registerForActivityResult(ActivityResultContracts.RequestPermission()) { ok ->
        allFilesGranted = ok
        if (ok) scanAll()
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        val t0 = SystemClock.uptimeMillis()
        super.onCreate(savedInstanceState)
        enableEdgeToEdge()
        store = Store(this)
        themeSetting = store.theme
        fontSize = store.fontSize
        viewer = ViewerController(this, store, onOpenDoc = { openLinkedDoc(it) }, onResolved = { o, n -> onDocResolved(o, n) })
        viewer.effectiveTheme = effectiveTheme(isSystemDark())
        viewer.fontSize = fontSize

        val restored = savedInstanceState?.getString(STATE_STACK)?.let { restoreStack(it) }.orEmpty()
        val doc = if (savedInstanceState == null) docFromIntent(intent) else null
        if (savedInstanceState != null) android.util.Log.i("MdView", "restore stack=${restored.size}")
        if (restored.isNotEmpty()) {
            // 프로세스가 종료됐다가 복원된 경우: 내비게이션 스택과 보던 문서를 되살린다
            stack.addAll(restored)
            (restored.last() as? Screen.Viewer)?.let { viewer.open(it.doc, t0) }
            viewer.ensureWebView()
        } else if (doc != null) {
            // 외부 앱에서 열기: 파일 읽기·파싱(백그라운드)을 먼저 시작하고, 그동안 메인 스레드에서 WebView 준비
            stack.add(Screen.Viewer(doc))
            viewer.open(doc, t0)
            viewer.ensureWebView()
        } else {
            stack.add(Screen.Home)
            // 첫 화면을 먼저 그리고, 한가해지면 WebView를 미리 띄워 둔다
            Looper.myQueue().addIdleHandler { viewer.ensureWebView(); false }
        }
        refreshHome()
        setContent { AppRoot(this) }
    }

    override fun onSaveInstanceState(outState: Bundle) {
        super.onSaveInstanceState(outState)
        outState.putString(STATE_STACK, saveStack())
    }

    /** 스택 직렬화. 공유받은 긴 텍스트는 Bundle 크기 제한을 피하려고 캐시 파일에 쓰고 경로만 남긴다. */
    private fun saveStack(): String {
        val arr = org.json.JSONArray()
        for (sc in stack) {
            val o = org.json.JSONObject()
            when (sc) {
                is Screen.Home -> o.put("t", "home")
                is Screen.Folder -> o.put("t", "folder").put("tree", sc.treeUri).put("dir", sc.dirId).put("title", sc.title)
                is Screen.Viewer -> {
                    val d = sc.doc
                    o.put("t", "viewer").put("n", d.name).put("h", d.forceHtml)
                    d.uri?.let { o.put("u", it) }
                    d.folder?.let { o.put("f", it.toJson()) }
                    d.text?.let { text ->
                        val f = File(cacheDir, "shared_${text.hashCode().toUInt()}.md")
                        try {
                            if (!f.exists()) f.writeText(text)
                            o.put("tf", f.path)
                        } catch (_: Exception) {
                            return@let
                        }
                    }
                }
            }
            arr.put(o)
        }
        return arr.toString()
    }

    private fun restoreStack(json: String): List<Screen> = try {
        val arr = org.json.JSONArray(json)
        (0 until arr.length()).mapNotNull { i ->
            val o = arr.getJSONObject(i)
            when (o.optString("t")) {
                "home" -> Screen.Home
                "folder" -> Screen.Folder(o.getString("tree"), o.getString("dir"), o.optString("title"))
                "viewer" -> {
                    val text = o.optString("tf").takeIf { it.isNotEmpty() }?.let { p ->
                        runCatching { File(p).readText() }.getOrNull() ?: return@mapNotNull null
                    }
                    val uri = o.optString("u").takeIf { it.isNotEmpty() }
                    if (uri == null && text == null) null
                    else Screen.Viewer(DocRef(uri, o.optString("n"), FolderRef.fromJson(o.optJSONObject("f")), text, o.optBoolean("h")))
                }
                else -> null
            }
        }
    } catch (_: Exception) {
        emptyList()
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        if (BuildConfig.DEBUG && intent.getBooleanExtra("mdv_debug_crash_renderer", false)) {
            viewer.debugCrashRenderer()
            return
        }
        val t0 = SystemClock.uptimeMillis()
        docFromIntent(intent)?.let { showDoc(it, t0) }
    }

    override fun onResume() {
        super.onResume()
        if (AllFiles.SUPPORTED) {
            val g = AllFiles.hasPermission(this)
            if (g && !allFilesGranted && scanned.isEmpty()) {
                allFilesGranted = true
                scanAll()
            }
            allFilesGranted = g
        }
    }

    override fun onStop() {
        super.onStop()
        viewer.saveScroll()
    }

    override fun onDestroy() {
        viewer.release()
        super.onDestroy()
    }

    private fun isSystemDark() =
        (resources.configuration.uiMode and Configuration.UI_MODE_NIGHT_MASK) == Configuration.UI_MODE_NIGHT_YES

    fun effectiveTheme(systemDark: Boolean): String = when (themeSetting) {
        "light" -> "light"
        "dark" -> "dark"
        else -> if (systemDark) "dark" else "light"
    }

    private fun docFromIntent(i: Intent?): DocRef? {
        i ?: return null
        when (i.action) {
            Intent.ACTION_VIEW -> {
                val uri = i.data ?: return null
                return DocRef(uri.toString(), "")
            }
            Intent.ACTION_SEND -> {
                @Suppress("DEPRECATION")
                val stream = if (Build.VERSION.SDK_INT >= 33) i.getParcelableExtra(Intent.EXTRA_STREAM, Uri::class.java)
                else i.getParcelableExtra(Intent.EXTRA_STREAM) as? Uri
                if (stream != null) return DocRef(stream.toString(), "")
                val text = i.getStringExtra(Intent.EXTRA_TEXT) ?: return null
                val title = i.getStringExtra(Intent.EXTRA_SUBJECT) ?: getString(R.string.shared_text)
                return DocRef(null, title, text = text, forceHtml = i.type?.startsWith("text/html") == true)
            }
        }
        return null
    }

    private fun takePersistable(uri: Uri) {
        try {
            contentResolver.takePersistableUriPermission(uri, Intent.FLAG_GRANT_READ_URI_PERMISSION)
        } catch (_: SecurityException) {
        }
    }

    fun openUri(uri: Uri, t0: Long) = showDoc(DocRef(uri.toString(), ""), t0)

    /** 외부에서 받은 문서 열기. 맨 위가 뷰어면 교체, 아니면 쌓는다. 이름·폴더는 컨트롤러가 읽기와 병렬로 채운다. */
    fun showDoc(doc: DocRef, t0: Long) {
        if (stack.lastOrNull() is Screen.Viewer) stack[stack.lastIndex] = Screen.Viewer(doc)
        else stack.add(Screen.Viewer(doc))
        viewer.open(doc, t0)
    }

    /** 문서 안 상대 경로 .md 링크: 쌓아서 뒤로가기로 돌아올 수 있게 */
    fun openLinkedDoc(doc: DocRef) {
        stack.add(Screen.Viewer(doc))
        viewer.open(doc, SystemClock.uptimeMillis())
    }

    /** 컨트롤러가 이름·폴더를 채운 뒤 내비게이션 스택의 항목도 갱신 */
    fun onDocResolved(old: DocRef, new: DocRef) {
        val idx = stack.indexOfLast { it is Screen.Viewer && it.doc == old }
        if (idx >= 0) stack[idx] = Screen.Viewer(new)
    }

    fun push(s: Screen) {
        stack.add(s)
    }

    fun pop() {
        if (stack.size <= 1) {
            finish()
            return
        }
        val top = stack.removeAt(stack.lastIndex)
        if (top is Screen.Viewer) viewer.saveScroll()
        val now = stack.last()
        if (now is Screen.Viewer && viewer.current?.key != now.doc.key) viewer.open(now.doc)
        if (now is Screen.Home) refreshHome()
    }

    fun refreshHome() {
        recents.clear(); recents.addAll(store.recents())
        folders.clear(); folders.addAll(store.folders())
    }

    fun pickFile() {
        try {
            openDoc.launch(arrayOf("text/*", "text/html", "application/octet-stream"))
        } catch (_: Exception) {
            Toast.makeText(this, R.string.no_app, Toast.LENGTH_SHORT).show()
        }
    }

    fun pickFolder() {
        Toast.makeText(this, R.string.folder_hint, Toast.LENGTH_LONG).show()
        try {
            openTree.launch(null)
        } catch (_: Exception) {
            Toast.makeText(this, R.string.no_app, Toast.LENGTH_SHORT).show()
        }
    }

    fun removeFolder(f: Store.SavedFolder) {
        try {
            contentResolver.releasePersistableUriPermission(Uri.parse(f.treeUri), Intent.FLAG_GRANT_READ_URI_PERMISSION)
        } catch (_: Exception) {
        }
        store.removeFolder(f.treeUri)
        refreshHome()
    }

    fun removeRecent(r: Store.Recent) {
        r.doc.uri?.let { store.removeRecent(it) }
        refreshHome()
    }

    fun requestAllFiles() {
        if (AllFiles.needsRuntimePermission()) {
            requestRead.launch(Manifest.permission.READ_EXTERNAL_STORAGE)
        } else {
            AllFiles.settingsIntent(this)?.let {
                try {
                    startActivity(it)
                } catch (_: Exception) {
                    startActivity(Intent(android.provider.Settings.ACTION_MANAGE_ALL_FILES_ACCESS_PERMISSION))
                }
            }
        }
    }

    fun scanAll() {
        if (scanning) return
        scanning = true
        lifecycleScope.launch {
            val list = withContext(Dispatchers.IO) { AllFiles.scan() }
            scanned.clear(); scanned.addAll(list)
            scanning = false
        }
    }

    fun openScanned(f: File) {
        showDoc(DocRef(Uri.fromFile(f).toString(), f.name, FolderRef.Dir(f.parent ?: "/")), SystemClock.uptimeMillis())
    }

    fun setTheme(t: String) {
        themeSetting = t
        store.theme = t
    }

    fun setFont(px: Int) {
        fontSize = px
        store.fontSize = px
        viewer.applyFontSize(px)
    }

    fun share(doc: DocRef) {
        val send = Intent(Intent.ACTION_SEND)
        if (doc.uri == null) {
            send.type = "text/plain"
            send.putExtra(Intent.EXTRA_TEXT, doc.text)
        } else {
            var uri = Uri.parse(doc.uri)
            if (uri.scheme == ContentResolver.SCHEME_FILE) {
                uri = try {
                    FileProvider.getUriForFile(this, "$packageName.files", File(uri.path!!))
                } catch (_: Exception) {
                    return
                }
            }
            send.type = "text/markdown"
            send.putExtra(Intent.EXTRA_STREAM, uri)
            send.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        }
        startActivity(Intent.createChooser(send, getString(R.string.share)))
    }

    companion object {
        private const val STATE_STACK = "mdv_stack"
    }
}
