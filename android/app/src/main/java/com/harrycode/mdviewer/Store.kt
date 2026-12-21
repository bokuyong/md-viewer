package com.harrycode.mdviewer

import android.content.Context
import org.json.JSONArray
import org.json.JSONObject

/** 최근 문서·저장한 폴더·설정·문서별 스크롤 위치 (SharedPreferences, 기기 안에만 저장) */
class Store(ctx: Context) {
    private val p = ctx.getSharedPreferences("mdview", Context.MODE_PRIVATE)
    private val scroll = ctx.getSharedPreferences("mdview_scroll", Context.MODE_PRIVATE)

    data class Recent(val doc: DocRef, val time: Long)
    data class SavedFolder(val treeUri: String, val name: String)

    fun recents(): List<Recent> {
        val arr = JSONArray(p.getString("recents", "[]"))
        return (0 until arr.length()).mapNotNull { i ->
            val o = arr.optJSONObject(i) ?: return@mapNotNull null
            Recent(DocRef(o.getString("u"), o.getString("n"), FolderRef.fromJson(o.optJSONObject("f"))), o.optLong("t"))
        }
    }

    fun addRecent(doc: DocRef) {
        val uri = doc.uri ?: return
        val list = recents().filter { it.doc.uri != uri }.toMutableList()
        list.add(0, Recent(doc, System.currentTimeMillis()))
        saveRecents(list.take(MAX_RECENTS))
    }

    fun removeRecent(uri: String) {
        saveRecents(recents().filter { it.doc.uri != uri })
        scroll.edit().remove(uri).apply()
    }

    private fun saveRecents(list: List<Recent>) {
        val arr = JSONArray()
        for (r in list) {
            val o = JSONObject().put("u", r.doc.uri).put("n", r.doc.name).put("t", r.time)
            r.doc.folder?.let { o.put("f", it.toJson()) }
            arr.put(o)
        }
        p.edit().putString("recents", arr.toString()).apply()
    }

    fun folders(): List<SavedFolder> {
        val arr = JSONArray(p.getString("folders", "[]"))
        return (0 until arr.length()).mapNotNull { i ->
            arr.optJSONObject(i)?.let { SavedFolder(it.getString("u"), it.getString("n")) }
        }
    }

    fun addFolder(f: SavedFolder) {
        val list = folders().filter { it.treeUri != f.treeUri } + f
        saveFolders(list)
    }

    fun removeFolder(uri: String) = saveFolders(folders().filter { it.treeUri != uri })

    private fun saveFolders(list: List<SavedFolder>) {
        val arr = JSONArray()
        list.forEach { arr.put(JSONObject().put("u", it.treeUri).put("n", it.name)) }
        p.edit().putString("folders", arr.toString()).apply()
    }

    var fontSize: Int
        get() = p.getInt("font", 16)
        set(v) = p.edit().putInt("font", v).apply()

    /** "system" | "light" | "dark" */
    var theme: String
        get() = p.getString("theme", "system") ?: "system"
        set(v) = p.edit().putString("theme", v).apply()

    fun scrollOf(key: String): Float = scroll.getFloat(key, 0f)
    fun setScroll(key: String, r: Float) {
        if (r <= 0.001f) scroll.edit().remove(key).apply() else scroll.edit().putFloat(key, r).apply()
    }

    companion object {
        const val MAX_RECENTS = 50
    }
}
