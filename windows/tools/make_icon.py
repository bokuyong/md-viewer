# 앱 아이콘(res/app.ico) 생성: 둥근 사각형 + "MD" + 아래 화살표. python3 tools/make_icon.py
import os, sys
from PIL import Image, ImageDraw, ImageFont
here = os.path.dirname(os.path.abspath(__file__))
out = os.path.join(here, '..', 'res', 'app.ico')
S = 256
img = Image.new('RGBA', (S, S), (0, 0, 0, 0))
d = ImageDraw.Draw(img)
d.rounded_rectangle((8, 8, S - 8, S - 8), radius=52, fill=(9, 105, 218, 255))
font = None
for f in ['/System/Library/Fonts/Supplemental/Arial Bold.ttf', '/Library/Fonts/Arial Bold.ttf',
          '/System/Library/Fonts/Helvetica.ttc']:
    if os.path.exists(f):
        font = ImageFont.truetype(f, 112); break
if font is None:
    font = ImageFont.load_default()
d.text((S // 2, 112), 'MD', font=font, fill='white', anchor='mm')
# 아래 화살표(마크다운 다운 아이콘 느낌)
d.polygon([(96, 168), (160, 168), (128, 212)], fill='white')
d.rectangle((116, 150, 140, 170), fill='white')
img.save(out, sizes=[(16, 16), (24, 24), (32, 32), (48, 48), (64, 64), (128, 128), (256, 256)])
print('wrote', os.path.normpath(out))
