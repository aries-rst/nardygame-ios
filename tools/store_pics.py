"""Store pictures: a caption over real screenshots. store_pics.py <folder with shots> <Rubik-Bold.ttf>
A string in SHOTS is one whole screen; a list is several screens cut to the part with the board."""
import sys, os
from PIL import Image, ImageDraw, ImageFont, ImageChops
D, F = sys.argv[1], sys.argv[2]
P = [("bot", "short_{}_tournament", "#1B5E63", "A strong bot:\n4 levels", "Сильный бот:\n4 уровня"),
     ("home", "home_{}", "#8A5A14", "Five rule sets\nin one game", "Пять видов нард\nв одной игре"),
     ("themes", ["long_{}_wood", "plakoto_{}_iznik", "tavla_{}_mahogany", "fevga_{}_samarkand"], "#4B2A6B", "20 board\ndesigns", "20 досок\nна выбор"),
     ("human", "human_{}_walnut", "#1F3F7A", "Two players\non one phone", "Вдвоём\nна одном телефоне"),
     ("side", ["short_{}_walnut_land", "long_{}_wood_land", "daily_{}_suzani_land"], "#6A2F1C", "Portrait\nor landscape", "Вертикально\nили горизонтально"),
     ("daily", "daily_{}_suzani", "#7A1F33", "Puzzle\nof the Day", "Задача\nдня")]
def card(im, s, x, y, w, rad):
    h = round(w * s.height / s.width); s = s.resize((w, h), Image.LANCZOS); m = Image.new("L", (w * 2, h * 2), 0)
    ImageDraw.Draw(m).rounded_rectangle((0, 0, w * 2, h * 2), rad * 2, fill=255); m = m.resize((w, h), Image.LANCZOS)
    ImageDraw.Draw(im).rounded_rectangle((x - 12, y - 12, x + w + 12, y + h + 12), rad + 12, fill="#071317"); im.paste(s, (x, y), m)
def part(s):
    """the rows with the board and the lines around it, without the status bar and the back button"""
    top = round(s.height * .125); bg = s.getpixel((s.width // 2, s.height - 200)); b = s.crop((0, top, s.width, s.height - 120))
    d = ImageChops.difference(b, Image.new("RGB", b.size, bg)).convert("L").point(lambda v: 255 if v > 24 else 0).getbbox(); g = s.width // 28
    return s.crop((0, top + d[1] - g, s.width, top + d[3] + g))
for dev, W, H, fs, ty, top in (("phone", 1320, 2868, 124, 270, 500), ("ipad", 2064, 2752, 124, 230, 440)):
    for l, loc, k in (("en", "en-US", 3), ("ru", "ru", 4)):
        os.makedirs(f"store/{loc}/{dev}", exist_ok=True); n = 0
        for p in P:
            if p[0] == "side" and dev == "ipad": continue
            n += 1; q = [p[1]] if isinstance(p[1], str) else p[1]; ss = [Image.open(f"{D}/{dev}_{x.format(l)}.png").convert("RGB") for x in q]
            if p[0] == "side": ss = [s.rotate(90, expand=True) if s.height > s.width else s for s in ss]
            elif len(q) > 1: ss = [part(s) for s in ss]
            if p[0] == "home":  # up to the Premium button: Apple does not want prices in store pictures
                h0 = ss[0]; b = (0, .07, 1, .905) if dev == "phone" else (.16, .03, .84, .645); ss = [h0.crop((round(b[0] * h0.width), round(b[1] * h0.height), round(b[2] * h0.width), round(b[3] * h0.height)))]
            im = Image.new("RGB", (W, H), p[2]); d = ImageDraw.Draw(im); f = ImageFont.truetype(F, fs)
            d.multiline_text((W / 2, ty), p[k], font=f, fill="white", anchor="mm", align="center", spacing=20)
            if p[0] == "themes":  # two by two
                r = max(s.height / s.width for s in ss); w = min((W - 166) // 2, int((H - top - 146) / 2 / r)); h = round(w * r); y0 = top + (H - top - 90 - 2 * h - 56) // 2
                for i, s in enumerate(ss): card(im, s, (W - 2 * w - 56) // 2 + i % 2 * (w + 56), y0 + i // 2 * (h + 56), w, 40)
                im.save(f"store/{loc}/{dev}/{n:02d}_{p[0]}.jpg", quality=90); continue
            gap, room = 56, H - top - 90; r = sum(s.height / s.width for s in ss); w = min(W - 110, int((room - gap * (len(ss) - 1)) / r)); y = top + max(0, (room - round(w * r) - gap * (len(ss) - 1)) // 2)
            for s in ss: card(im, s, (W - w) // 2, y, w, 100 if p[0] in ("daily", "bot", "human") and dev == "phone" else 48); y += round(w * s.height / s.width) + gap
            im.save(f"store/{loc}/{dev}/{n:02d}_{p[0]}.jpg", quality=90)
