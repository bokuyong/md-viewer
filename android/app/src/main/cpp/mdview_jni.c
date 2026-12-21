// 얇은 JNI 래퍼: UTF-8 바이트 → HTML 조각 UTF-8 바이트.
// String(UTF-16) 왕복을 피하려고 입출력 모두 byte[]로 주고받는다.
#include <jni.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>

#include "mdview.h"

JNIEXPORT jbyteArray JNICALL
Java_com_harrycode_mdviewer_NativeRenderer_render(JNIEnv *env, jclass clazz, jbyteArray input, jint len) {
  (void)clazz;
  if (input == NULL || len < 0) return NULL;
  jbyte *md = (*env)->GetByteArrayElements(env, input, NULL);
  if (md == NULL) return NULL;
  size_t out_len = 0;
  char *html = mdview_render((const char *)md, (size_t)len, &out_len);
  (*env)->ReleaseByteArrayElements(env, input, md, JNI_ABORT);
  if (html == NULL) return NULL;
  jbyteArray out = (*env)->NewByteArray(env, (jsize)out_len);
  if (out != NULL) (*env)->SetByteArrayRegion(env, out, 0, (jsize)out_len, (const jbyte *)html);
  mdview_free(html);
  return out;
}

// UTF-8 유효성 검사(ASCII는 8바이트씩 건너뜀). CP949 등 다른 인코딩 판별용.
JNIEXPORT jboolean JNICALL
Java_com_harrycode_mdviewer_NativeRenderer_isUtf8(JNIEnv *env, jclass clazz, jbyteArray input, jint len) {
  (void)clazz;
  if (input == NULL || len < 0) return JNI_FALSE;
  jbyte *buf = (*env)->GetPrimitiveArrayCritical(env, input, NULL);
  if (buf == NULL) return JNI_FALSE;
  const unsigned char *s = (const unsigned char *)buf;
  size_t n = (size_t)len, i = 0;
  jboolean ok = JNI_TRUE;
  while (i < n) {
    if (i + 8 <= n) {
      uint64_t w;
      memcpy(&w, s + i, 8);
      if ((w & 0x8080808080808080ULL) == 0) { i += 8; continue; }
    }
    unsigned char c = s[i];
    if (c < 0x80) { i++; continue; }
    size_t k;
    if (c >= 0xC2 && c <= 0xDF) k = 2;
    else if (c >= 0xE0 && c <= 0xEF) k = 3;
    else if (c >= 0xF0 && c <= 0xF4) k = 4;
    else { ok = JNI_FALSE; break; }
    if (i + k > n) { ok = JNI_FALSE; break; }
    for (size_t j = 1; j < k; j++) if ((s[i + j] & 0xC0) != 0x80) { ok = JNI_FALSE; break; }
    if (!ok) break;
    i += k;
  }
  (*env)->ReleasePrimitiveArrayCritical(env, input, buf, JNI_ABORT);
  return ok;
}
