package com.harrycode.mdviewer

import android.Manifest
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.provider.Settings
import java.io.File

/**
 * full 플레이버(갤럭시 스토어·APK): 저장소 전체를 훑어 .md 파일을 모은다.
 * Android 11+는 "모든 파일 접근"(MANAGE_EXTERNAL_STORAGE), 8~10은 READ_EXTERNAL_STORAGE.
 */
object AllFiles {
    const val SUPPORTED = true

    fun hasPermission(ctx: Context): Boolean =
        if (Build.VERSION.SDK_INT >= 30) Environment.isExternalStorageManager()
        else ctx.checkSelfPermission(Manifest.permission.READ_EXTERNAL_STORAGE) == PackageManager.PERMISSION_GRANTED

    /** true면 런타임 권한(READ_EXTERNAL_STORAGE) 요청, false면 settingsIntent로 설정 화면 */
    fun needsRuntimePermission(): Boolean = Build.VERSION.SDK_INT < 30

    fun settingsIntent(ctx: Context): Intent? {
        if (Build.VERSION.SDK_INT < 30) return null
        return Intent(Settings.ACTION_MANAGE_APP_ALL_FILES_ACCESS_PERMISSION, Uri.parse("package:${ctx.packageName}"))
    }

    private val SKIP_DIRS = setOf("Android", "LOST.DIR", "node_modules", ".thumbnails", ".Trash")

    /** 저장소 전체 .md·.html 목록(최근 수정 순). 숨김 폴더·Android/ 는 건너뛴다. */
    fun scan(onProgress: (Int) -> Unit = {}): List<File> {
        val out = ArrayList<File>()
        val roots = buildList {
            add(Environment.getExternalStorageDirectory())
            // SD 카드 등 다른 볼륨
            File("/storage").listFiles()?.forEach { v ->
                if (v.name != "emulated" && v.name != "self" && v.canRead()) add(v)
            }
        }
        val stack = ArrayDeque<Pair<File, Int>>()
        roots.forEach { stack.addLast(it to 0) }
        var dirs = 0
        while (stack.isNotEmpty()) {
            val (dir, depth) = stack.removeLast()
            val children = dir.listFiles() ?: continue
            if (++dirs % 50 == 0) onProgress(out.size)
            for (f in children) {
                val n = f.name
                if (n.startsWith(".")) continue
                if (f.isDirectory) {
                    if (depth < 12 && n !in SKIP_DIRS) stack.addLast(f to depth + 1)
                } else if (Docs.isMdName(n) && !n.endsWith(".txt", true)) {
                    out.add(f)
                }
            }
        }
        return out.sortedByDescending { it.lastModified() }
    }
}
