package com.harrycode.mdviewer

import android.app.Application

class MdApp : Application() {
    override fun onCreate() {
        super.onCreate()
        // 템플릿·CSS·JS 읽기와 네이티브 라이브러리 로드를 백그라운드에서 미리
        Thread({
            runCatching { PageAssembler.warm(this) }
            runCatching { NativeRenderer.warm() }
        }, "mdv-warm").apply { priority = Thread.NORM_PRIORITY }.start()
    }
}
