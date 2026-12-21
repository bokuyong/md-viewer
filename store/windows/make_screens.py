#!/usr/bin/env python3
"""Microsoft Store용 스크린샷(1920x1080) 생성.

Windows를 돌릴 수 없어서, 앱이 WebView2에 띄우는 것과 같은 페이지를
(core template + viewer.css/js + Windows 글꼴 보강 CSS + 같은 html 속성) 맥 Chrome headless로 그리고,
그 둘레에 Windows 11 창 틀(제목 표시줄·메뉴·찾기 막대·목차 팝업)을 HTML로 그린다.
창 틀과 메뉴 문구는 windows/src/main.cpp의 실제 문구와 같다.

사용법: python3 store/windows/make_screens.py
  (먼저 bash windows/tests/run_host_tests.sh 로 windows/build/host-test/test_page 를 빌드)
출력: store/windows/screenshots/*.png
"""
import html
import os
import re
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.normpath(os.path.join(HERE, '..', '..'))
WIN = os.path.join(ROOT, 'windows')
CORE = os.path.join(ROOT, 'core')
DOCS = os.path.join(HERE, 'screenshot_docs')
WORK = os.path.join(WIN, 'build', 'screens')
OUT = os.path.join(HERE, 'screenshots')
CHROME = '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome'
TEST_PAGE = os.path.join(WIN, 'build', 'host-test', 'test_page')
ICON = os.path.join(WIN, 'store', 'Assets', 'Square44x44Logo.targetsize-32.png')

# main.cpp LoadWebAssets()가 덧붙이는 Windows 글꼴 CSS와 동일
WIN_CSS = ('\nbody{font-family:-apple-system,BlinkMacSystemFont,"Segoe UI","Malgun Gothic","맑은 고딕",sans-serif}'
           'code{font-family:Consolas,"D2Coding",ui-monospace,monospace}\n')

SHOTS = [
    # 파일, 출력 이름, 테마, 페이지 안 동작(JS), 찾기 막대 문구, 목차 팝업 여부, 스크롤
    dict(doc='정부지원사업_비교.md', name='1_table', theme='', js='', find=None, toc=False),
    dict(doc='정부지원사업_비교.md', name='2_table_fullscreen', theme='',
         js="document.querySelector('.tbl-expand').click();", find=None, toc=False),
    dict(doc='프로젝트_가이드.md', name='3_toc', theme='', js='', find=None, toc=True),
    dict(doc='회의록.html', name='4_html', theme='', js='', find=None, toc=False),
    dict(doc='프로젝트_가이드.md', name='5_dark_find', theme='dark', js="mdview.find('단축키');", find=('단축키', '1 / 2'),
         toc=False),
]


def build_pages():
    os.makedirs(WORK, exist_ok=True)
    if not os.path.exists(TEST_PAGE):
        sys.exit('먼저 bash windows/tests/run_host_tests.sh 실행')
    docs = sorted({os.path.join(DOCS, s['doc']) for s in SHOTS})
    subprocess.run([TEST_PAGE, os.path.join(CORE, 'web'), WORK] + docs, check=True, stdout=subprocess.DEVNULL)


def headings(doc_path):
    out = []
    for line in open(doc_path, encoding='utf-8'):
        m = re.match(r'^(#{1,6})\s+(.*)', line)
        if m:
            out.append((len(m.group(1)), m.group(2).strip()))
    return out


def page_variant(shot):
    src = os.path.join(WORK, shot['doc'] + '.html')
    s = open(src, encoding='utf-8').read()
    # 앱과 같은 첫 화면 속성: theme class + 글자 크기 (main.cpp HtmlAttrs)
    attrs = ('class="theme-%s" ' % shot['theme'] if shot['theme'] else '') + 'style="--fs:16px"'
    s = s.replace('<html', '<html ' + attrs, 1)
    s = s.replace('</style>', WIN_CSS + '</style>', 1)
    if shot['js']:
        s = s.replace('</body>', '<script nonce="devpreview">%s</script></body>' % shot['js'], 1)
    dst = os.path.join(WORK, shot['name'] + '.page.html')
    open(dst, 'w', encoding='utf-8').write(s)
    return dst


FRAME = r'''<!doctype html><html><head><meta charset="utf-8"><style>
html,body{margin:0;height:100%;overflow:hidden}
body{background:radial-gradient(ellipse at 30% 110%,#7aa7ff 0,#3e63e6 35%,#2a2f8f 70%,#1a1d4a 100%);
 font-family:"Segoe UI",-apple-system,"Apple SD Gothic Neo",sans-serif}
.win{position:absolute;left:96px;top:44px;width:1344px;height:776px;border-radius:8px;overflow:hidden;
 box-shadow:0 18px 60px rgba(0,0,0,.45),0 0 0 1px rgba(0,0,0,.25);background:@BG@;display:flex;flex-direction:column}
.title{height:32px;display:flex;align-items:center;background:@TITLEBG@;color:@TITLEFG@;font-size:12px;flex:none}
.title img{width:16px;height:16px;margin:0 10px 0 12px}
.title .t{flex:1}
.cap{width:46px;height:32px;display:flex;align-items:center;justify-content:center;font-size:12px;color:@TITLEFG@}
.menu{height:20px;display:flex;align-items:center;background:#fff;color:#000;font-size:12px;flex:none;border-bottom:1px solid #e6e6e6}
.menu span{padding:0 8px}
.find{height:36px;display:flex;align-items:center;background:#f0f0f0;flex:none;font-size:12px;gap:6px;padding:0 6px;border-bottom:1px solid #ddd}
.find .edit{width:254px;height:22px;border:1px solid #7a7a7a;background:#fff;display:flex;align-items:center;padding:0 4px;box-sizing:border-box}
.find .btn{width:30px;height:24px;border:1px solid #adadad;background:#e1e1e1;display:flex;align-items:center;justify-content:center;font-size:10px;box-sizing:border-box}
.find .cnt{margin-left:4px}
.find .x{margin-left:auto}
iframe{border:0;flex:1;width:100%;background:@BG@}
.pop{position:absolute;left:104px;top:96px;min-width:300px;background:#f9f9f9;border:1px solid #d6d6d6;border-radius:8px;
 box-shadow:0 8px 24px rgba(0,0,0,.22);padding:4px;font-size:13px;color:#1a1a1a}
.pop div{height:28px;line-height:28px;padding:0 28px 0 14px;border-radius:4px;white-space:pre}
.pop div.sel{background:#e5e5e5}
</style></head><body>
<div class="win">
 <div class="title"><img src="@ICON@"><span class="t">@TITLE@</span><span class="cap">&#x2014;</span><span class="cap">&#x25A2;</span><span class="cap">&#x2715;</span></div>
 <div class="menu"><span>파일(F)</span><span>보기(V)</span><span>목차(T)</span><span>도움말(H)</span></div>
 @FIND@
 <iframe src="@PAGE@"></iframe>
</div>
@POPUP@
</body></html>'''


def frame(shot, page_path):
    dark = shot['theme'] == 'dark'
    find_html = ''
    if shot['find']:
        q, cnt = shot['find']
        find_html = ('<div class="find"><div class="edit">%s</div><div class="btn">&#x25B2;</div><div class="btn">&#x25BC;</div>'
                     '<span class="cnt">%s</span><div class="btn x">&#x2715;</div></div>') % (html.escape(q), cnt)
    pop = ''
    if shot['toc']:
        items = headings(os.path.join(DOCS, shot['doc']))
        rows = []
        for i, (lv, text) in enumerate(items):
            cls = ' class="sel"' if i == 3 else ''
            rows.append('<div%s>%s%s</div>' % (cls, ' ' * (3 * (lv - 1)), html.escape(text)))
        pop = '<div class="pop">%s</div>' % ''.join(rows)
    s = FRAME
    for k, v in {
        '@BG@': '#0d1117' if dark else '#ffffff',
        '@TITLEBG@': '#202020' if dark else '#f3f3f3',
        '@TITLEFG@': '#ffffff' if dark else '#1a1a1a',
        '@ICON@': 'file://' + ICON,
        '@TITLE@': html.escape(shot['doc'] + ' - MD 뷰어'),
        '@FIND@': find_html,
        '@PAGE@': 'file://' + page_path,
        '@POPUP@': pop,
    }.items():
        s = s.replace(k, v)
    dst = os.path.join(WORK, shot['name'] + '.frame.html')
    open(dst, 'w', encoding='utf-8').write(s)
    return dst


def shoot(frame_path, out_png):
    # 1536x864 CSS px × 배율 1.25 = 1920x1080 (Windows 125% 배율과 같은 선명도)
    subprocess.run([CHROME, '--headless=new', '--disable-gpu', '--hide-scrollbars', '--allow-file-access-from-files',
                    '--force-device-scale-factor=1.25', '--window-size=1536,864', '--virtual-time-budget=4000',
                    '--screenshot=' + out_png, 'file://' + frame_path],
                   check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)


def main():
    os.makedirs(OUT, exist_ok=True)
    build_pages()
    for shot in SHOTS:
        out = os.path.join(OUT, shot['name'] + '.png')
        shoot(frame(shot, page_variant(shot)), out)
        print('ok', out)


if __name__ == '__main__':
    main()
