# Google Play 그래픽 이미지(1024x500) 생성: python3 make_feature_graphic.py
from PIL import Image, ImageDraw, ImageFont
import os
here = os.path.dirname(os.path.abspath(__file__))
W, H = 1024, 500
img = Image.new('RGB', (W, H))
d = ImageDraw.Draw(img)
# 아이콘과 같은 파랑→보라 대각 그라데이션
for y in range(H):
    for x in range(0, W, 4):
        t = (x / W * 0.6 + y / H * 0.4)
        c = (int(59 + (108 - 59) * t), int(91 + (58 - 91) * t), int(255 - (255 - 232) * t))
        d.line([(x, y), (x + 3, y)], fill=c)
icon = Image.open(os.path.join(here, '..', 'icon', 'fg.png')).convert('RGBA')
# fg는 안전영역 여백이 있으므로 문서 부분만 잘라 크게
bbox = icon.getbbox()
doc = icon.crop(bbox)
s = 330 / doc.height
doc = doc.resize((int(doc.width * s), 330), Image.LANCZOS)
img.paste(doc, (90, (H - doc.height) // 2), doc)
def font(size, bold=True):
    for p in ['/System/Library/Fonts/AppleSDGothicNeo.ttc']:
        try:
            return ImageFont.truetype(p, size, index=6 if bold else 0)
        except Exception:
            pass
    return ImageFont.load_default()
tx = 90 + doc.width + 60
d.text((tx, 150), 'MD 뷰어', font=font(92), fill='white')
d.text((tx, 270), '마크다운 파일 바로 열기', font=font(44, False), fill=(232, 236, 255))
d.text((tx, 335), '표 · base64 이미지 · 무료 · 오프라인', font=font(30, False), fill=(200, 208, 255))
img.save(os.path.join(here, 'feature-graphic.png'), optimize=True)
print('ok')
