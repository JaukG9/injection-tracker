# Generates ../images/cover-1920x1080.jpg (16:9 landscape cover). Run from app/app: python tool/make_cover.py
import math
from PIL import Image, ImageDraw, ImageFont

S = 2
W, H = 1920 * S, 1080 * S
top, bot = (0x40, 0x79, 0xAA), (0x2C, 0x5F, 0x8A)

bg = Image.new("RGB", (W, H))
d = ImageDraw.Draw(bg)
for y in range(H):
    t = y / H
    d.line([(0, y), (W, y)], fill=tuple(round(a + (b - a) * t) for a, b in zip(top, bot)))
bg = bg.convert("RGBA")

cx, cy = 1410 * S, 540 * S
ov = Image.new("RGBA", (W, H), (0, 0, 0, 0))
o = ImageDraw.Draw(ov)
for r, a in ((430, 14), (320, 18)):
    o.ellipse([cx - r * S, cy - r * S, cx + r * S, cy + r * S], fill=(255, 255, 255, a))
R = 360 * S
for i in range(10):
    ang = math.radians(-72 + i * 36)
    px, py = cx + R * math.cos(ang), cy + R * math.sin(ang)
    rad = (32 if i in (2, 3, 7, 8) else 24) * S
    al = 200 if i in (2, 7) else 120
    o.ellipse([px - rad, py - rad, px + rad, py + rad], fill=(255, 255, 255, al))
bg = Image.alpha_composite(bg, ov)

# Syringe: same geometry as the app icon, but the hub trapezoid starts INSIDE the barrel
# at full barrel width, so it fills the rounded bottom corners and joins with no notch.
K = 3
C = Image.new("RGBA", (1024 * K, 1024 * K), (0, 0, 0, 0))
s = ImageDraw.Draw(C)
white, blue = (255, 255, 255, 255), (0x2C, 0x5F, 0x8A, 255)
X = 512
def rr(x1, y1, x2, y2, r, c=white): s.rounded_rectangle([(X + x1) * K, y1 * K, (X + x2) * K, y2 * K], r * K, fill=c)
def poly(pts, c=white): s.polygon([((X + x) * K, y * K) for x, y in pts], fill=c)
rr(-90, 175, 90, 225, 22)            # thumb rest
rr(-20, 215, 20, 330, 0)             # plunger rod
rr(-125, 317, 125, 371, 24)          # flange
rr(-92, 356, 92, 664, 34)            # barrel
for y in (418, 480, 542, 604):       # graduation ticks
    rr(-92, y, -34, y + 12, 0, blue)
poly([(-92, 630), (92, 630), (92, 664), (33, 710), (-33, 710), (-92, 664)])   # hub: full-width overlap into barrel, then taper
rr(-10, 700, 10, 812, 0)             # needle
poly([(-22, 810), (22, 810), (0, 846)])
s.ellipse([(X - 24) * K, 834 * K, (X + 24) * K, 882 * K], fill=white)  # tip dot
C = C.crop(C.getbbox())
C = C.rotate(40, resample=Image.BICUBIC, expand=True)
C = C.crop(C.getbbox())
target = 600 * S                      # longest side
f = target / max(C.size)
C = C.resize((round(C.width * f), round(C.height * f)), Image.LANCZOS)
sl = Image.new("RGBA", (W, H), (0, 0, 0, 0))
sl.paste(C, (round(cx - C.width / 2), round(cy - C.height / 2)))
bg = Image.alpha_composite(bg, sl)

img = bg.convert("RGB")
def font(size, bold=False):
    for n in (("segoeuib.ttf" if bold else "segoeui.ttf"), "arial.ttf"):
        try: return ImageFont.truetype(n, size * S)
        except OSError: pass
    return ImageFont.load_default()
t = ImageDraw.Draw(img)
def left(txt, base, f, fill):
    t.text((130 * S, base * S), txt, font=f, fill=fill, anchor="ls")
left("SiteCycle", 520, font(165, True), (255, 255, 255))
left("Injection Tracker", 640, font(78), (225, 236, 245))
left("Site rotation, dose logs, reminders", 725, font(44), (190, 210, 228))

img = img.resize((1920, 1080), Image.LANCZOS)
img.save("../images/cover-1920x1080.jpg", "JPEG", quality=95, optimize=True)
