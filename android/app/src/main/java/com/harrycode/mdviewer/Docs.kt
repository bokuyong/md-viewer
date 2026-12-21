package com.harrycode.mdviewer

import android.content.ContentResolver
import android.content.Context
import android.net.Uri
import android.os.Environment
import android.provider.DocumentsContract
import android.provider.OpenableColumns
import org.json.JSONObject
import java.io.File
import java.io.InputStream

/** 상대 경로(이미지·.md 링크)를 풀 수 있는 문서 폴더. */
sealed class FolderRef {
    /** 실제 파일 경로를 아는 경우(file://, full 플레이버 자동 검색 등) */
    data class Dir(val path: String, val root: String = path) : FolderRef()

    /** SAF 폴더 트리 안의 폴더 */
    data class Tree(val treeUri: String, val dirDocId: String) : FolderRef()

    fun toJson(): JSONObject = when (this) {
        is Dir -> JSONObject().put("k", "dir").put("p", path).put("r", root)
        is Tree -> JSONObject().put("k", "tree").put("t", treeUri).put("d", dirDocId)
    }

    companion object {
        fun fromJson(o: JSONObject?): FolderRef? = when (o?.optString("k")) {
            "dir" -> o.getString("p").let { Dir(it, o.optString("r", it)) }
            "tree" -> Tree(o.getString("t"), o.getString("d"))
            else -> null
        }
    }
}

/** 열 문서. uri가 없으면 공유받은 텍스트(text). */
data class DocRef(
    val uri: String?,
    val name: String,
    val folder: FolderRef? = null,
    val text: String? = null,
    /** 공유받은 텍스트가 HTML인 경우 등, 이름으로 판별할 수 없을 때 HTML로 강제 */
    val forceHtml: Boolean = false,
) {
    val key: String get() = uri ?: "text:${text?.hashCode()}"
}

object Docs {
    private const val EXT_AUTH = "com.android.externalstorage.documents"
    val MD_EXT = setOf("md", "markdown", "mdown", "mkd", "mkdn", "mdwn", "txt")
    val HTML_EXT = setOf("html", "htm", "xhtml")

    /** 확장자가 html/htm이면 마크다운 변환 없이 그대로 표시 */
    fun isHtmlName(name: String): Boolean {
        val dot = name.lastIndexOf('.')
        return dot > 0 && name.substring(dot + 1).lowercase() in HTML_EXT
    }

    fun isMdName(name: String): Boolean {
        val dot = name.lastIndexOf('.')
        val ext = if (dot > 0) name.substring(dot + 1).lowercase() else return false
        return ext in MD_EXT || ext in HTML_EXT
    }

    /** content URI의 MIME이 text/html인지 */
    fun isHtmlMime(ctx: Context, uri: Uri): Boolean = try {
        uri.scheme == ContentResolver.SCHEME_CONTENT && ctx.contentResolver.getType(uri)?.startsWith("text/html") == true
    } catch (_: Exception) {
        false
    }

    fun readBytes(ctx: Context, doc: DocRef): ByteArray {
        doc.text?.let { return it.toByteArray(Charsets.UTF_8) }
        val uri = Uri.parse(doc.uri)
        if (uri.scheme == ContentResolver.SCHEME_FILE) return File(uri.path!!).readBytes()
        return ctx.contentResolver.openInputStream(uri)?.use { it.readBytes() }
            ?: throw java.io.IOException("openInputStream null")
    }

    fun displayName(ctx: Context, uri: Uri): String {
        if (uri.scheme == ContentResolver.SCHEME_FILE) return File(uri.path ?: "").name
        try {
            ctx.contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use { c ->
                if (c.moveToFirst()) c.getString(0)?.let { if (it.isNotBlank()) return it }
            }
        } catch (_: Exception) {
        }
        return uri.lastPathSegment?.substringAfterLast('/') ?: "문서"
    }

    /** 문서 URI로부터 상대 경로를 풀 폴더를 최대한 찾아낸다. */
    fun guessFolder(ctx: Context, uri: Uri, savedTrees: List<String>): FolderRef? {
        if (uri.scheme == ContentResolver.SCHEME_FILE) return uri.path?.let { File(it).parent }?.let { FolderRef.Dir(it) }
        if (uri.scheme != ContentResolver.SCHEME_CONTENT) return null
        if (uri.authority == EXT_AUTH && DocumentsContract.isDocumentUri(ctx, uri)) {
            val docId = DocumentsContract.getDocumentId(uri)
            val dirId = if (docId.contains('/')) docId.substringBeforeLast('/') else docId.substringBefore(':') + ":"
            // 저장한 폴더(트리) 안에 있는 문서면 그 트리 권한으로 형제 파일을 연다
            for (t in savedTrees) {
                val tu = Uri.parse(t)
                if (tu.authority != EXT_AUTH) continue
                val rootId = DocumentsContract.getTreeDocumentId(tu)
                val prefix = if (rootId.endsWith(":")) rootId else "$rootId/"
                if (dirId == rootId || dirId.startsWith(prefix)) return FolderRef.Tree(t, dirId)
            }
            // 모든 파일 접근 권한(full 플레이버)이 있으면 실제 경로로
            if (AllFiles.hasPermission(ctx)) {
                extDocIdToFile(docId)?.parentFile?.let { return FolderRef.Dir(it.path) }
            }
        }
        if (AllFiles.hasPermission(ctx)) {
            // 내 파일 등 일부 제공자는 _data(실제 경로)를 알려준다
            try {
                ctx.contentResolver.query(uri, arrayOf("_data"), null, null, null)?.use { c ->
                    if (c.moveToFirst()) c.getString(0)?.let { p -> File(p).parent?.let { return FolderRef.Dir(it) } }
                }
            } catch (_: Exception) {
            }
        }
        return null
    }

    private fun extDocIdToFile(docId: String): File? {
        val vol = docId.substringBefore(':')
        val rel = docId.substringAfter(':', "")
        val root = if (vol.equals("primary", true)) Environment.getExternalStorageDirectory() else File("/storage/$vol")
        return File(root, rel)
    }

    /** 상대 경로 정규화. 루트 밖으로 나가면 null. */
    private fun normalize(baseSegs: List<String>, rel: String): List<String>? {
        val out = ArrayList(baseSegs)
        for (s in rel.split('/')) {
            when (s) {
                "", "." -> {}
                ".." -> if (out.isEmpty()) return null else out.removeAt(out.size - 1)
                else -> out.add(s)
            }
        }
        return out
    }

    /**
     * Dir 폴더 기준 상대 경로를 실제 파일로. 정규화 후 허용 루트(문서 폴더) 밖이면 null.
     * (../ 나 심볼릭 링크로 폴더 밖 파일을 읽는 경로 이탈 방지)
     */
    private fun dirFile(folder: FolderRef.Dir, rel: String): File? {
        if (rel.isEmpty() || rel.indexOf('\u0000') >= 0) return null
        val root = File(folder.root).canonicalFile
        val f = File(folder.path, rel).canonicalFile
        val rp = root.path.trimEnd('/') + "/"
        return if (f.path.startsWith(rp) && f.isFile) f else null
    }

    /** 폴더 기준 상대 경로(이미 한 번 디코딩된 값)를 열어 스트림 반환. 접근 불가·루트 밖이면 null. */
    fun openRelative(ctx: Context, folder: FolderRef, rel: String): InputStream? = try {
        when (folder) {
            is FolderRef.Dir -> dirFile(folder, rel)?.inputStream()
            is FolderRef.Tree -> resolveTreeUri(ctx, folder, rel)?.let { ctx.contentResolver.openInputStream(it) }
        }
    } catch (_: Exception) {
        null
    }

    fun resolveDoc(ctx: Context, folder: FolderRef, rel: String): DocRef? = try {
        when (folder) {
            is FolderRef.Dir -> dirFile(folder, rel)?.let { f ->
                DocRef(Uri.fromFile(f).toString(), f.name, FolderRef.Dir(f.parent!!, folder.root))
            }
            is FolderRef.Tree -> {
                val u = resolveTreeUri(ctx, folder, rel)
                if (u == null) null else {
                    val id = DocumentsContract.getDocumentId(u)
                    val dir = if (id.contains('/')) id.substringBeforeLast('/') else folder.dirDocId
                    DocRef(u.toString(), rel.substringAfterLast('/'), FolderRef.Tree(folder.treeUri, if (folder.isPathLike()) dir else folder.dirDocId))
                }
            }
        }
    } catch (_: Exception) {
        null
    }

    private fun FolderRef.Tree.isPathLike() = Uri.parse(treeUri).authority == EXT_AUTH

    private fun resolveTreeUri(ctx: Context, folder: FolderRef.Tree, rel: String): Uri? {
        val tree = Uri.parse(folder.treeUri)
        if (folder.isPathLike()) {
            // 외부 저장소 제공자는 문서 ID가 "primary:Download/a/b.md"처럼 경로 형태라 문자열로 계산 가능
            val rootId = DocumentsContract.getTreeDocumentId(tree)
            val vol = folder.dirDocId.substringBefore(':') + ":"
            val baseSegs = folder.dirDocId.substringAfter(':').split('/').filter { it.isNotEmpty() }
            val segs = normalize(baseSegs, rel) ?: return null
            val id = vol + segs.joinToString("/")
            if (!(id == rootId || id.startsWith(if (rootId.endsWith(":")) rootId else "$rootId/"))) return null
            return DocumentsContract.buildDocumentUriUsingTree(tree, id)
        }
        // 그 외 제공자: 하위 방향으로만 이름을 따라 내려간다
        var dirId = folder.dirDocId
        val segs = rel.split('/').filter { it.isNotEmpty() && it != "." }
        if (segs.any { it == ".." }) return null
        for ((i, s) in segs.withIndex()) {
            val child = findChild(ctx, tree, dirId, s) ?: return null
            if (i == segs.lastIndex) return DocumentsContract.buildDocumentUriUsingTree(tree, child)
            dirId = child
        }
        return null
    }

    private fun findChild(ctx: Context, tree: Uri, dirId: String, name: String): String? {
        val q = DocumentsContract.buildChildDocumentsUriUsingTree(tree, dirId)
        ctx.contentResolver.query(
            q, arrayOf(DocumentsContract.Document.COLUMN_DOCUMENT_ID, DocumentsContract.Document.COLUMN_DISPLAY_NAME),
            null, null, null
        )?.use { c ->
            while (c.moveToNext()) if (c.getString(1) == name) return c.getString(0)
        }
        return null
    }

    data class Entry(val docId: String, val name: String, val isDir: Boolean, val modified: Long, val size: Long)

    /** SAF 트리 폴더의 하위 폴더 + md 파일 목록 */
    fun listTree(ctx: Context, treeUri: String, dirId: String): List<Entry> {
        val tree = Uri.parse(treeUri)
        val q = DocumentsContract.buildChildDocumentsUriUsingTree(tree, dirId)
        val out = ArrayList<Entry>()
        ctx.contentResolver.query(
            q, arrayOf(
                DocumentsContract.Document.COLUMN_DOCUMENT_ID,
                DocumentsContract.Document.COLUMN_DISPLAY_NAME,
                DocumentsContract.Document.COLUMN_MIME_TYPE,
                DocumentsContract.Document.COLUMN_LAST_MODIFIED,
                DocumentsContract.Document.COLUMN_SIZE,
            ), null, null, null
        )?.use { c ->
            while (c.moveToNext()) {
                val name = c.getString(1) ?: continue
                if (name.startsWith(".")) continue
                val isDir = c.getString(2) == DocumentsContract.Document.MIME_TYPE_DIR
                if (!isDir && !isMdName(name)) continue
                out.add(Entry(c.getString(0), name, isDir, c.getLong(3), c.getLong(4)))
            }
        }
        return out.sortedWith(compareBy<Entry>({ !it.isDir }, { it.name.lowercase() }))
    }

    fun treeName(ctx: Context, treeUri: Uri): String {
        val doc = DocumentsContract.buildDocumentUriUsingTree(treeUri, DocumentsContract.getTreeDocumentId(treeUri))
        return displayName(ctx, doc)
    }

    fun mimeOf(path: String): String = when (path.substringAfterLast('.', "").lowercase()) {
        "png" -> "image/png"
        "jpg", "jpeg" -> "image/jpeg"
        "gif" -> "image/gif"
        "webp" -> "image/webp"
        "svg" -> "image/svg+xml"
        "bmp" -> "image/bmp"
        "avif" -> "image/avif"
        "ico" -> "image/x-icon"
        else -> "application/octet-stream"
    }
}
