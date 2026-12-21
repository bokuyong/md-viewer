// 데스크톱 검증용: md 파일을 앱과 똑같은 템플릿으로 HTML 페이지로 만들고 변환 시간을 출력한다.
// 사용법: mdview_cli <web폴더> <입력.md> <출력.html>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <strings.h>
#include <time.h>

#include "mdview.h"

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

static void put_until(FILE *out, const char **p, const char *marker) {
  const char *hit = strstr(*p, marker);
  if (!hit) { fprintf(stderr, "template marker missing: %s\n", marker); exit(1); }
  fwrite(*p, 1, (size_t)(hit - *p), out);
  *p = hit + strlen(marker);
}

int main(int argc, char **argv) {
  if (argc != 4) { fprintf(stderr, "usage: %s <webdir> <in.md> <out.html>\n", argv[0]); return 2; }
  char path[4096];
  snprintf(path, sizeof path, "%s/template.html", argv[1]); char *tpl = slurp(path, NULL);
  snprintf(path, sizeof path, "%s/viewer.css", argv[1]);   char *css = slurp(path, NULL);
  snprintf(path, sizeof path, "%s/viewer.js", argv[1]);    char *js = slurp(path, NULL);
  size_t mdlen; char *md = slurp(argv[2], &mdlen);

  struct timespec a, b;
  clock_gettime(CLOCK_MONOTONIC, &a);
  // .html/.htm은 변환 없이 그대로 넣는다(core/README.md "HTML 파일 보기" 규칙)
  size_t plen = strlen(argv[2]);
  int is_html = (plen > 5 && strcasecmp(argv[2] + plen - 5, ".html") == 0) ||
                (plen > 4 && strcasecmp(argv[2] + plen - 4, ".htm") == 0);
  size_t hlen; char *html = is_html ? strdup(md) : mdview_render(md, mdlen, &hlen);
  if (is_html) hlen = mdlen;
  clock_gettime(CLOCK_MONOTONIC, &b);
  if (!html) { fprintf(stderr, "render failed\n"); return 1; }
  double ms = (b.tv_sec - a.tv_sec) * 1e3 + (b.tv_nsec - a.tv_nsec) / 1e6;

  FILE *out = fopen(argv[3], "wb");
  const char *nonce = "devpreview";
  const char *p = tpl;
  // 템플릿 순서: NONCE, CSS, CONTENT, NONCE, JS
  put_until(out, &p, "{{NONCE}}"); fputs(nonce, out);
  put_until(out, &p, "{{CSS}}"); fputs(css, out);
  put_until(out, &p, "{{CONTENT}}"); fwrite(html, 1, hlen, out);
  put_until(out, &p, "{{NONCE}}"); fputs(nonce, out);
  put_until(out, &p, "{{JS}}"); fputs(js, out);
  fputs(p, out); fclose(out);

  printf("%s: md %.1f KB -> html %.1f KB, render %.2f ms\n", argv[2], mdlen / 1024.0, hlen / 1024.0, ms);
  mdview_free(html);
  return 0;
}
