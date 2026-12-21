package com.harrycode.mdviewer

import android.content.Context
import android.util.Base64
import java.nio.charset.Charset
import java.security.SecureRandom

/**
 * core/web/template.html 조립기 (core/README "앱 연동 규칙 1").
 * template/css/js는 앱 시작 시 한 번 읽어 바이트 조각으로 메모리에 둔다.
 * 자리표시자는 template에서만 위치 기준으로 치환하므로, 문서 본문에 "{{NONCE}}" 같은 글자가 있어도 안전하다.
 */
object PageAssembler {
    private sealed class Piece {
        class Bytes(val b: ByteArray) : Piece()
        object Nonce : Piece()
        object Content : Piece()
    }

    @Volatile
    private var pieces: List<Piece>? = null
    private val random = SecureRandom()

    fun warm(ctx: Context) {
        load(ctx)
    }

    @Synchronized
    private fun load(ctx: Context): List<Piece> {
        pieces?.let { return it }
        val am = ctx.assets
        val template = am.open("template.html").use { String(it.readBytes(), Charsets.UTF_8) }
        val css = am.open("viewer.css").use { String(it.readBytes(), Charsets.UTF_8) }
        val js = am.open("viewer.js").use { String(it.readBytes(), Charsets.UTF_8) }
        val out = ArrayList<Piece>()
        val sb = StringBuilder()
        val re = Regex("""\{\{(NONCE|CSS|CONTENT|JS)\}\}""")
        var pos = 0
        for (m in re.findAll(template)) {
            sb.append(template, pos, m.range.first)
            when (m.groupValues[1]) {
                "CSS" -> sb.append(css)
                "JS" -> sb.append(js)
                "NONCE" -> { flush(sb, out); out.add(Piece.Nonce) }
                "CONTENT" -> { flush(sb, out); out.add(Piece.Content) }
            }
            pos = m.range.last + 1
        }
        sb.append(template, pos, template.length)
        flush(sb, out)
        pieces = out
        return out
    }

    private fun flush(sb: StringBuilder, out: MutableList<Piece>) {
        if (sb.isNotEmpty()) out.add(Piece.Bytes(sb.toString().toByteArray(Charsets.UTF_8)))
        sb.setLength(0)
    }

    fun newNonce(): String {
        val b = ByteArray(18)
        random.nextBytes(b)
        return Base64.encodeToString(b, Base64.NO_WRAP or Base64.NO_PADDING or Base64.URL_SAFE)
    }

    /**
     * @param htmlAttrs `<html` 태그에 덧붙일 속성(테마 class, 글자 크기). 첫 페인트부터 설정이 적용되어 깜빡임이 없다.
     */
    fun assemble(ctx: Context, content: ByteArray, htmlAttrs: String): String {
        val ps = load(ctx)
        val nonce = newNonce().toByteArray(Charsets.US_ASCII)
        val attrs = htmlAttrs.toByteArray(Charsets.UTF_8)
        var total = content.size + attrs.size
        for (p in ps) total += when (p) {
            is Piece.Bytes -> p.b.size
            Piece.Nonce -> nonce.size
            Piece.Content -> 0
        }
        val out = ByteArray(total)
        var o = 0
        var attrsDone = attrs.isEmpty()
        for (p in ps) {
            when (p) {
                is Piece.Bytes -> {
                    val b = p.b
                    val at = if (!attrsDone) indexOf(b, HTML_TAG) else -1
                    if (at >= 0) {
                        val cut = at + HTML_TAG.size
                        System.arraycopy(b, 0, out, o, cut); o += cut
                        System.arraycopy(attrs, 0, out, o, attrs.size); o += attrs.size
                        System.arraycopy(b, cut, out, o, b.size - cut); o += b.size - cut
                        attrsDone = true
                    } else {
                        System.arraycopy(b, 0, out, o, b.size); o += b.size
                    }
                }
                Piece.Nonce -> { System.arraycopy(nonce, 0, out, o, nonce.size); o += nonce.size }
                Piece.Content -> { System.arraycopy(content, 0, out, o, content.size); o += content.size }
            }
        }
        return String(out, 0, o, Charsets.UTF_8)
    }

    private val HTML_TAG = "<html".toByteArray(Charsets.US_ASCII)

    private fun indexOf(h: ByteArray, n: ByteArray): Int {
        outer@ for (i in 0..h.size - n.size) {
            for (j in n.indices) if (h[i + j] != n[j]) continue@outer
            return i
        }
        return -1
    }

    /** md 바이트를 UTF-8로 정규화: BOM 제거, UTF-16 BOM 변환, UTF-8이 아니면 CP949(EUC-KR)로 간주해 변환. */
    fun normalizeUtf8(src: ByteArray): ByteArray {
        if (src.size >= 3 && src[0] == 0xEF.toByte() && src[1] == 0xBB.toByte() && src[2] == 0xBF.toByte()) {
            return src.copyOfRange(3, src.size)
        }
        if (src.size >= 2 && ((src[0] == 0xFF.toByte() && src[1] == 0xFE.toByte()) || (src[0] == 0xFE.toByte() && src[1] == 0xFF.toByte()))) {
            return String(src, Charsets.UTF_16).toByteArray(Charsets.UTF_8)
        }
        if (isUtf8(src)) return src
        return try {
            val cs = runCatching { Charset.forName("x-windows-949") }.getOrElse { Charset.forName("EUC-KR") }
            String(src, cs).toByteArray(Charsets.UTF_8)
        } catch (_: Exception) {
            src // cmark의 VALIDATE_UTF8이 깨진 바이트를 U+FFFD로 바꿔 준다
        }
    }

    private fun isUtf8(b: ByteArray): Boolean = NativeRenderer.isUtf8(b, b.size)
}
