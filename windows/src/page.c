#include "page.h"

#include <stdlib.h>
#include <string.h>

typedef struct {
  char *p;
  size_t n, cap;
  int oom;
} buf_t;

static void put(buf_t *b, const char *s, size_t n) {
  if (b->oom || n == 0) return;
  if (b->n + n + 1 > b->cap) {
    size_t cap = b->cap ? b->cap : 4096;
    while (b->n + n + 1 > cap) cap *= 2;
    char *np = (char *)realloc(b->p, cap);
    if (!np) { b->oom = 1; return; }
    b->p = np; b->cap = cap;
  }
  memcpy(b->p + b->n, s, n);
  b->n += n;
  b->p[b->n] = 0;
}

static const char *find_mem(const char *h, size_t hn, const char *needle) {
  size_t nn = strlen(needle);
  if (nn == 0 || hn < nn) return NULL;
  for (size_t i = 0; i + nn <= hn; i++)
    if (h[i] == needle[0] && memcmp(h + i, needle, nn) == 0) return h + i;
  return NULL;
}

char *mv_build_page(mv_str tpl, mv_str css, mv_str js, mv_str content, const char *nonce,
                    const char *html_attrs, size_t *out_len) {
  buf_t b = {0};
  /* 최종 크기를 대략 알고 있으니 한 번에 잡는다(3MB base64 문서에서 재할당 방지). */
  size_t nonce_n = nonce ? strlen(nonce) : 0;
  size_t attrs_n = html_attrs ? strlen(html_attrs) : 0;
  b.cap = tpl.n + css.n + js.n + content.n + 2 * nonce_n + attrs_n + 64;
  b.p = (char *)malloc(b.cap);
  if (!b.p) return NULL;
  b.p[0] = 0;

  const char *p = tpl.p, *end = tpl.p + tpl.n;
  int html_done = (attrs_n == 0);
  while (p < end) {
    const char *open = find_mem(p, (size_t)(end - p), "{{");
    const char *html = html_done ? NULL : find_mem(p, (size_t)(end - p), "<html");
    if (html && (!open || html < open)) {
      put(&b, p, (size_t)(html - p) + 5);
      put(&b, " ", 1);
      put(&b, html_attrs, attrs_n);
      p = html + 5;
      html_done = 1;
      continue;
    }
    if (!open) { put(&b, p, (size_t)(end - p)); break; }
    put(&b, p, (size_t)(open - p));
    const char *close = find_mem(open, (size_t)(end - open), "}}");
    if (!close) { put(&b, open, (size_t)(end - open)); break; }
    size_t name_n = (size_t)(close - open - 2);
    const char *name = open + 2;
#define IS(lit) (name_n == sizeof(lit) - 1 && memcmp(name, lit, name_n) == 0)
    if (IS("NONCE")) put(&b, nonce, nonce_n);
    else if (IS("CSS")) put(&b, css.p, css.n);
    else if (IS("CONTENT")) put(&b, content.p, content.n);
    else if (IS("JS")) put(&b, js.p, js.n);
    else put(&b, open, (size_t)(close + 2 - open));
#undef IS
    p = close + 2;
  }
  if (b.oom) { free(b.p); return NULL; }
  if (out_len) *out_len = b.n;
  return b.p;
}

char *mv_patch_csp_img_src(mv_str tpl, const char *extra, size_t *out_len) {
  buf_t b = {0};
  const char *hit = find_mem(tpl.p, tpl.n, "img-src ");
  if (!hit) {
    put(&b, tpl.p, tpl.n);
  } else {
    size_t pre = (size_t)(hit - tpl.p) + 8;
    put(&b, tpl.p, pre);
    put(&b, extra, strlen(extra));
    put(&b, tpl.p + pre, tpl.n - pre);
  }
  if (b.oom || !b.p) { free(b.p); return NULL; }
  if (out_len) *out_len = b.n;
  return b.p;
}

static int lower(int c) { return (c >= 'A' && c <= 'Z') ? c + 32 : c; }

static int ieq_prefix(const char *s, const char *pre) {
  for (; *pre; s++, pre++)
    if (lower((unsigned char)*s) != *pre) return 0;
  return 1;
}

int mv_classify_link(const char *href) {
  if (!href || !*href) return 0;
  while (*href == ' ' || *href == '\t' || *href == '\n' || *href == '\r') href++;
  if (*href == '#') return 3;
  /* 스킴 판별: ^[A-Za-z][A-Za-z0-9+.-]*: */
  const char *q = href;
  if ((lower((unsigned char)*q) >= 'a' && lower((unsigned char)*q) <= 'z')) {
    q++;
    while ((*q >= 'a' && *q <= 'z') || (*q >= 'A' && *q <= 'Z') || (*q >= '0' && *q <= '9') ||
           *q == '+' || *q == '.' || *q == '-')
      q++;
    if (*q == ':') {
      size_t sn = (size_t)(q - href);
      if (sn == 1) return 0; /* C:\ 같은 드라이브 경로는 무시 */
      if ((sn == 4 && ieq_prefix(href, "http")) || (sn == 5 && ieq_prefix(href, "https")) ||
          (sn == 6 && ieq_prefix(href, "mailto")))
        return 1;
      return 0; /* javascript:, file:, data: 등 */
    }
  }
  if (href[0] == '/' && href[1] == '/') return 0; /* //host/x (프로토콜 상대) */
  if (href[0] == '\\') return 0;                  /* UNC 등 */
  /* 경로 부분(?/# 앞)이 .md/.markdown/.html/.htm 으로 끝나면 앱 안에서 연다 */
  size_t n = strcspn(href, "?#");
  static const char *const exts[] = {".md", ".markdown", ".mdown", ".mkd", ".html", ".htm"};
  for (size_t i = 0; i < sizeof exts / sizeof exts[0]; i++) {
    size_t en = strlen(exts[i]);
    if (n > en && ieq_prefix(href + n - en, exts[i])) return 2;
  }
  return 0;
}

void mv_nonce_hex(const unsigned char rnd[16], char out[33]) {
  static const char hx[] = "0123456789abcdef";
  for (int i = 0; i < 16; i++) {
    out[2 * i] = hx[rnd[i] >> 4];
    out[2 * i + 1] = hx[rnd[i] & 15];
  }
  out[32] = 0;
}

int mv_is_html_path(const char *path) {
  size_t n = path ? strlen(path) : 0;
  return (n > 5 && ieq_prefix(path + n - 5, ".html")) || (n > 4 && ieq_prefix(path + n - 4, ".htm"));
}
