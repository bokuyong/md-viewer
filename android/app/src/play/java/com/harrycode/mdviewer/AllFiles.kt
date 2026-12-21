package com.harrycode.mdviewer

import android.content.Context
import android.content.Intent
import java.io.File

/** play 플레이버: 모든 파일 접근(MANAGE_EXTERNAL_STORAGE) 기능 없음. */
object AllFiles {
    const val SUPPORTED = false
    fun hasPermission(ctx: Context): Boolean = false
    fun needsRuntimePermission(): Boolean = false
    fun settingsIntent(ctx: Context): Intent? = null
    fun scan(onProgress: (Int) -> Unit = {}): List<File> = emptyList()
}
