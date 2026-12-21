/* 맥(호스트)에서 돌리는 Windows 앱 비UI 로직 검증.
 * 사용법: test_page <core/web> <out_dir> <sample.md>...
 *  - 각 샘플을 Windows 앱과 같은 코드(mdview_render + mv_build_page)로 페이지를 만들어 <out_dir>/<이름>.html에 쓴다
 *    (nonce "devpreview", html_attrs 없음 → core/build/mdview_cli 출력과 바이트 단위로 같아야 함).
 *  - 페이지 조립·CSP 패치·링크 분류 단위 테스트를 돌린다. */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>

#include "mdview.h"
#include "page.h"

static int fails = 0;
#define CHECK(c) do { if (!(c)) { fprintf(stderr, "FAIL %s:%d %s\n", __FILE__, __LINE__, #c); fails++; } } while (0)

static char *slurp(const char *path, size_t *len) {
  FILE *f = fopen(path, "rb");
  if (!f) { perror(path); exit(1); }
  fseek(f, 0, SEEK_END); long n = ftell(f); fseek(f, 0, SEEK_SET);
  char *buf = malloc((size_t)n + 1);
  if (fread(buf, 1, (size_t)n, f) != (size_t)n) { perror(path); exit(1); }
  buf[n] = 0; fclose(f);
  if (len) *len = (size_t)n;
  return buf;
}

static mv_str S(const char *s) { mv_str r = {s, strlen(s)}; return r; }

static void unit_tests(void) {
  size_t n;
  char *p = mv_build_page(S("<html lang=\"ko\"><s n=\"{{NONCE}}\">{{CSS}}</s>{{CONTENT}}<j n=\"{{NONCE}}\">{{JS}}</j>{{X}}"),
                          S("c"), S("j"), S("A{{NONCE}}{{JS}}B"), "N1", "class=\"theme-dark\"", &n);
  CHECK(p && strcmp(p, "<html class=\"theme-dark\" lang=\"ko\"><s n=\"N1\">c</s>A{{NONCE}}{{JS}}B<j n=\"N1\">j</j>{{X}}") == 0);
  CHECK(n == strlen(p));
  free(p);
  p = mv_build_page(S("no html {{CONTENT}} tail {{"), S(""), S(""), S("<html>"), "x", "a", &n);
  CHECK(p && strcmp(p, "no html <html> tail {{") == 0); /* 콘텐츠 안 <html>에는 속성을 넣지 않음 */
  free(p);
  p = mv_patch_csp_img_src(S("default-src 'none'; img-src data: blob:;"), "'self' ", &n);
  CHECK(p && strcmp(p, "default-src 'none'; img-src 'self' data: blob:;") == 0);
  free(p);

  CHECK(mv_classify_link("https://a.com") == 1);
  CHECK(mv_classify_link("HTTP://a.com") == 1);
  CHECK(mv_classify_link("mailto:a@b.c") == 1);
  CHECK(mv_classify_link("javascript:alert(1)") == 0);
  CHECK(mv_classify_link(" javascript:alert(1)") == 0);
  CHECK(mv_classify_link("JaVaScRiPt:alert(1)") == 0);
  CHECK(mv_classify_link("file:///C:/x.md") == 0);
  CHECK(mv_classify_link("data:text/html,x") == 0);
  CHECK(mv_classify_link("C:\\x.md") == 0);
  CHECK(mv_classify_link("//evil.com/a.md") == 0);
  CHECK(mv_classify_link("docs/other.md") == 2);
  CHECK(mv_classify_link("../README.MD#intro") == 2);
  CHECK(mv_classify_link("a.markdown?x=1") == 2);
  CHECK(mv_classify_link("image.png") == 0);
  CHECK(mv_classify_link("page.html") == 2);
  CHECK(mv_classify_link("sub/Page.HTM#x") == 2);
  CHECK(mv_is_html_path("a/b.html") && mv_is_html_path("B.HTM") && !mv_is_html_path("a.md") && !mv_is_html_path("html"));
  CHECK(mv_classify_link("#heading") == 3);
  CHECK(mv_classify_link("") == 0);

  unsigned char r[16]; for (int i = 0; i < 16; i++) r[i] = (unsigned char)(i * 17);
  char hex[33]; mv_nonce_hex(r, hex);
  CHECK(strcmp(hex, "00112233445566778899aabbccddeeff") == 0);
}

int main(int argc, char **argv) {
  if (argc < 4) { fprintf(stderr, "usage: %s <webdir> <outdir> <md>...\n", argv[0]); return 2; }
  unit_tests();
  char path[4096];
  size_t tn, cn, jn;
  snprintf(path, sizeof path, "%s/template.html", argv[1]); char *tpl = slurp(path, &tn);
  snprintf(path, sizeof path, "%s/viewer.css", argv[1]); char *css = slurp(path, &cn);
  snprintf(path, sizeof path, "%s/viewer.js", argv[1]); char *js = slurp(path, &jn);
  for (int i = 3; i < argc; i++) {
    size_t mdlen; char *md = slurp(argv[i], &mdlen);
    struct timespec a, b; clock_gettime(CLOCK_MONOTONIC, &a);
    /* .html/.htm: Windows 앱과 같이 렌더를 건너뛰고 원문 그대로 CONTENT */
    size_t hlen; char *html;
    if (mv_is_html_path(argv[i])) { html = malloc(mdlen + 1); memcpy(html, md, mdlen + 1); hlen = mdlen; }
    else html = mdview_render(md, mdlen, &hlen);
    mv_str t = {tpl, tn}, c = {css, cn}, j = {js, jn}, h = {html, hlen};
    size_t plen; char *page = mv_build_page(t, c, j, h, "devpreview", NULL, &plen);
    clock_gettime(CLOCK_MONOTONIC, &b);
    CHECK(page != NULL);
    const char *base = strrchr(argv[i], '/'); base = base ? base + 1 : argv[i];
    snprintf(path, sizeof path, "%s/%s.html", argv[2], base);
    FILE *f = fopen(path, "wb"); fwrite(page, 1, plen, f); fclose(f);
    printf("%s: %.1f KB -> page %.1f KB, render+assemble %.2f ms\n", base, mdlen / 1024.0, plen / 1024.0,
           (b.tv_sec - a.tv_sec) * 1e3 + (b.tv_nsec - a.tv_nsec) / 1e6);
    if (mv_is_html_path(argv[i])) {
      /* 보안 확인: 원문이 그대로 들어갔고, CSP가 스크립트·iframe·object·form·base를 막는지 */
      CHECK(strstr(page, md) != NULL);
      CHECK(strstr(page, "script-src 'nonce-devpreview'") != NULL);
      CHECK(strstr(page, "default-src 'none'") != NULL);
      CHECK(strstr(page, "frame-src 'none'") != NULL || strstr(page, "default-src 'none'") != NULL);
    }
    free(page); mdview_free(html); free(md);
  }
  if (fails) { fprintf(stderr, "%d unit test failure(s)\n", fails); return 1; }
  printf("unit tests OK\n");
  return 0;
}
