// mdview: iOS/Android 공용 마크다운 → HTML 변환 진입점.
// 내부적으로 cmark-gfm(표·취소선·자동링크·체크박스·tagfilter 확장)을 사용한다.
#ifndef MDVIEW_H
#define MDVIEW_H

#include <stddef.h>

#ifdef __cplusplus
extern "C" {
#endif

// md(UTF-8, 길이 len)를 HTML 조각으로 변환한다.
// 반환값은 malloc된 NUL 종료 문자열이며 mdview_free로 해제한다. 실패 시 NULL.
// raw HTML(<table colspan> 등)은 통과시키되, tagfilter 확장이 <script>/<iframe>/<style> 등을 무력화한다.
// 최종 방어선은 뷰어 페이지의 CSP(문서 내 스크립트·외부 요청 차단)다.
char *mdview_render(const char *md, size_t len, size_t *out_len);

void mdview_free(char *html);

#ifdef __cplusplus
}
#endif

#endif
