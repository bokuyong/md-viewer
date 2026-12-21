#include "mdview.h"

#include <pthread.h>
#include <stdlib.h>
#include <string.h>

#include "cmark-gfm.h"
#include "cmark-gfm-core-extensions.h"

static const char *const kExtensions[] = {
    "table", "strikethrough", "autolink", "tasklist", "tagfilter",
};

static pthread_once_t g_register_once = PTHREAD_ONCE_INIT;

static void register_extensions(void) { cmark_gfm_core_extensions_ensure_registered(); }

char *mdview_render(const char *md, size_t len, size_t *out_len) {
  // 여러 스레드가 동시에 처음 호출해도 확장 등록은 한 번만 일어난다.
  pthread_once(&g_register_once, register_extensions);

  // UNSAFE: raw HTML 표와 data: 이미지 URL을 살린다(기본값은 data:image 외 위험 URL만 막음).
  // FOOTNOTES: 각주 지원. VALIDATE_UTF8: 깨진 바이트로 인한 렌더 오류 방지.
  const int options = CMARK_OPT_UNSAFE | CMARK_OPT_FOOTNOTES |
                      CMARK_OPT_VALIDATE_UTF8 | CMARK_OPT_GITHUB_PRE_LANG;

  cmark_parser *parser = cmark_parser_new(options);
  if (!parser) return NULL;

  for (size_t i = 0; i < sizeof(kExtensions) / sizeof(kExtensions[0]); i++) {
    cmark_syntax_extension *ext = cmark_find_syntax_extension(kExtensions[i]);
    if (ext) cmark_parser_attach_syntax_extension(parser, ext);
  }

  cmark_parser_feed(parser, md, len);
  cmark_node *doc = cmark_parser_finish(parser);
  char *html = NULL;
  if (doc) {
    html = cmark_render_html(doc, options, cmark_parser_get_syntax_extensions(parser));
    cmark_node_free(doc);
  }
  cmark_parser_free(parser);

  if (html && out_len) *out_len = strlen(html);
  return html;
}

void mdview_free(char *html) { free(html); }
