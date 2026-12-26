"""One App Store picture, 2880 x 1800: a headline, the window, and the ring turned to its stop.
python3 compose.py RING.png WINDOW.png "Headline" OUT.png"""
import sys
from PIL import Image, ImageDraw, ImageFilter, ImageFont, ImageChops
ring, win, words, out = sys.argv[1:5]
W, H, WW, TOP = 2880, 1800, 1920, 250
import os; FONT = os.path.join(os.path.dirname(os.path.abspath(__file__)), 'BarlowSemiCondensed-SemiBold.ttf')
c = Image.new('RGB', (W, H), (9, 10, 12))
r = Image.open(ring).convert('RGB'); r = r.point(lambda v: int(255 * (v / 255) ** 1.12 * .94)); y = H - r.height
fade = Image.linear_gradient('L').resize((W, r.height)).point(lambda v: min(255, max(0, int((v - 40) * 3))))
c.paste(r, (0, y), fade)
w = Image.open(win).convert('RGBA'); box = w.getchannel('A').point(lambda v: 255 if v > 250 else 0).getbbox(); w = w.crop(box)
wh = round(WW * w.height / w.width); w = w.resize((WW, wh), Image.LANCZOS); x = (W - WW) // 2
rad = round(WW * .0125); m = Image.new('L', (WW * 2, wh * 2)); ImageDraw.Draw(m).rounded_rectangle((0, 0, WW * 2 - 1, wh * 2 - 1), rad * 2, fill=255)
m = ImageChops.darker(m.resize((WW, wh), Image.LANCZOS), w.getchannel('A'))
for blur, dy, dark in ((80, 50, .8), (16, 10, .6)):
    s = Image.new('L', (W // 4, H // 4)); s.paste(m.resize((WW // 4, wh // 4)), (x // 4, (TOP + dy) // 4))
    s = s.filter(ImageFilter.GaussianBlur(blur / 4)).resize((W, H), Image.BILINEAR).point(lambda v: int(v * dark)); c.paste((0, 0, 0), (0, 0), s)
c.paste(w.convert('RGB'), (x, TOP), m)
e = Image.new('L', (WW, wh)); ImageDraw.Draw(e).rounded_rectangle((0, 0, WW - 1, wh - 1), rad, outline=70, width=2); c.paste((255, 255, 255), (x, TOP), e)
d = ImageDraw.Draw(c); f = ImageFont.truetype(FONT, 124); d.text((W / 2, TOP / 2 + 4), words, font=f, fill=(244, 245, 246), anchor='mm')
c.save(out); print(c.size, TOP + wh)
