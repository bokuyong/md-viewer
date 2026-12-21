# MSIX 시각 자산 + exe 아이콘 생성. 원본: ../../store/icon/full.png(전체), fg.png(투명 배경 문서 아이콘)
# 사용법: python3 windows/store/make_assets.py  →  windows/store/Assets/*.png, windows/res/app.ico
import os
from PIL import Image, ImageDraw

HERE = os.path.dirname(os.path.abspath(__file__))
ICON = os.path.normpath(os.path.join(HERE, '..', '..', 'store', 'icon'))
OUT = os.path.join(HERE, 'Assets')
os.makedirs(OUT, exist_ok=True)

full = Image.open(os.path.join(ICON, 'full.png')).convert('RGBA')
fg = Image.open(os.path.join(ICON, 'fg.png')).convert('RGBA')
bbox = fg.getchannel('A').point(lambda a: 255 if a > 40 else 0).getbbox()
doc = fg.crop(bbox)  # 그림자 포함 문서 모양만

def rounded(img, size, radius_ratio=0.18):
    im = img.resize((size, size), Image.LANCZOS)
    m = Image.new('L', (size, size), 0)
    ImageDraw.Draw(m).rounded_rectangle((0, 0, size - 1, size - 1), radius=int(size * radius_ratio), fill=255)
    out = Image.new('RGBA', (size, size), (0, 0, 0, 0))
    out.paste(im, (0, 0), m)
    return out

def doc_on(size_w, size_h, scale, bg=None):
    """투명(또는 그라데이션 bg) 캔버스 가운데에 문서 아이콘."""
    canvas = full.resize((size_w, size_h), Image.LANCZOS) if bg == 'gradient' else Image.new('RGBA', (size_w, size_h), (0, 0, 0, 0))
    if bg == 'gradient':
        # full.png는 정사각형이라 늘리지 말고 배경색 그라데이션만 새로 그린다
        canvas = Image.new('RGBA', (size_w, size_h))
        a, b = (59, 91, 255), (108, 59, 230)
        px = canvas.load()
        for x in range(size_w):
            for y in range(size_h):
                t = (x / max(1, size_w - 1) + y / max(1, size_h - 1)) / 2
                px[x, y] = tuple(int(a[i] + (b[i] - a[i]) * t) for i in range(3)) + (255,)
    h = int(min(size_w, size_h) * scale)
    w = int(doc.width * h / doc.height)
    d = doc.resize((w, h), Image.LANCZOS)
    canvas.alpha_composite(d, ((size_w - w) // 2, (size_h - h) // 2))
    return canvas

def save(img, name):
    img.save(os.path.join(OUT, name))

# 매니페스트가 직접 가리키는 파일(리소스 PRI 없이도 쓰이는 기본 이름) — 선언 크기 그대로
save(rounded(full, 44), 'Square44x44Logo.png')
save(rounded(full, 150, 0.12), 'Square150x150Logo.png')
save(doc_on(310, 150, 0.78, 'gradient'), 'Wide310x150Logo.png')
save(rounded(full, 50), 'StoreLogo.png')
save(doc_on(620, 300, 0.62), 'SplashScreen.png')  # 배경색은 매니페스트 SplashScreen BackgroundColor
# 고해상도/작업 표시줄용 변형(makepri로 resources.pri를 만들면 자동 선택됨)
for s in (100, 200, 400):
    k = s / 100
    save(rounded(full, int(44 * k)), f'Square44x44Logo.scale-{s}.png')
    save(rounded(full, int(150 * k), 0.12), f'Square150x150Logo.scale-{s}.png')
    save(doc_on(int(310 * k), int(150 * k), 0.78, 'gradient'), f'Wide310x150Logo.scale-{s}.png')
    save(rounded(full, int(50 * k)), f'StoreLogo.scale-{s}.png')
    save(doc_on(int(620 * k), int(300 * k), 0.62), f'SplashScreen.scale-{s}.png')
for t in (16, 24, 32, 48, 256):
    save(rounded(full, t), f'Square44x44Logo.targetsize-{t}.png')
    save(doc_on(t, t, 0.96), f'Square44x44Logo.targetsize-{t}_altform-unplated.png')
    save(doc_on(t, t, 0.96), f'Square44x44Logo.targetsize-{t}_altform-lightunplated.png')

# exe 아이콘(포터블판과 패키지판 공통): 둥근 전체 아이콘
ico = os.path.normpath(os.path.join(HERE, '..', 'res', 'app.ico'))
rounded(full, 256).save(ico, sizes=[(16, 16), (20, 20), (24, 24), (32, 32), (40, 40), (48, 48), (64, 64), (128, 128), (256, 256)])
print('assets ->', OUT, '\nico ->', ico)
