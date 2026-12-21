package com.harrycode.mdviewer

/** cmark-gfm(core/mdview) JNI 바인딩. 입출력 모두 UTF-8 바이트(UTF-16 변환 왕복 없음). */
object NativeRenderer {
    init {
        System.loadLibrary("mdview_jni")
    }

    /** md UTF-8 바이트의 앞 [len]바이트를 HTML 조각(UTF-8)으로 변환. 실패 시 null. */
    // core/mdview.c의 확장 등록(static 플래그)이 스레드 안전하지 않아 직렬화한다
    @JvmStatic
    @Synchronized
    external fun render(input: ByteArray, len: Int): ByteArray?

    /** UTF-8로 올바른 바이트열인지(네이티브, 수 MB도 1ms대) */
    @JvmStatic
    external fun isUtf8(input: ByteArray, len: Int): Boolean

    /** 앱 시작 시 라이브러리 로드와 확장 등록을 미리 해 둔다. */
    fun warm() {
        val b = "# a\n|a|\n|-|\n|b|\n".toByteArray()
        render(b, b.size)
    }
}
