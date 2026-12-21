/* 뷰어 페이지 조립 (core/README.md 연동 규칙 1번).
 * 플랫폼 독립 C라서 맥에서도 그대로 단위 테스트한다(tests/test_page.c). */
#ifndef MDV_PAGE_H
#define MDV_PAGE_H

#include <stddef.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef struct {
  const char *p;
  size_t n;
} mv_str;

/* template의 {{NONCE}} {{CSS}} {{CONTENT}} {{JS}}를 치환한 새 버퍼(malloc, NUL 종료)를 돌려준다.
 * - 템플릿만 스캔하므로 CONTENT/CSS/JS 안에 "{{...}}" 글자가 있어도 다시 치환되지 않는다.
 * - html_attrs가 있으면 첫 "<html" 바로 뒤에 " " + html_attrs를 넣는다
 *   (예: class="theme-dark" style="--fs:18px" → 첫 화면부터 테마·글자 크기 적용, 깜빡임 없음).
 * - 알 수 없는 {{X}}는 그대로 둔다. 실패(메모리) 시 NULL. */
char *mv_build_page(mv_str tpl, mv_str css, mv_str js, mv_str content, const char *nonce,
                    const char *html_attrs, size_t *out_len);

/* CSP의 "img-src " 바로 뒤에 extra(예: "'self' ")를 끼운 새 템플릿(malloc). 표식이 없으면 원본 복사. */
char *mv_patch_csp_img_src(mv_str tpl, const char *extra, size_t *out_len);

/* 문서 링크 href 분류 (core/README.md 규칙 5번).
 * 0 = 무시, 1 = OS로 넘김(http/https/mailto), 2 = 앱 안에서 여는 상대 경로 .md/.markdown/.html/.htm,
 * 3 = 문서 안 앵커(#...) */
int mv_classify_link(const char *href);

/* 경로(UTF-8)가 .html/.htm 이면 1 → mdview_render를 건너뛰고 그대로 {{CONTENT}}에 넣는다(core/README.md HTML 절). */
int mv_is_html_path(const char *path);

/* 16바이트 무작위값 → 32자 hex nonce. out은 33바이트 이상. */
void mv_nonce_hex(const unsigned char rnd[16], char out[33]);

#ifdef __cplusplus
}
#endif

#endif
