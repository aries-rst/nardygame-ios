"""Store pictures: a caption over a screenshot. store_pics.py <folder with shots> <Rubik-Bold.ttf>"""
import sys, os
from PIL import Image, ImageDraw, ImageFont
D, F = sys.argv[1], sys.argv[2]
P = [("long", "wood", "#123A40", "Long Nardy:\nno hitting", "Длинные нарды:\nбез боя"), ("short", "tournament", "#5A2A1E", "Backgammon with\nthe doubling cube", "Короткие нарды\nс кубом удвоения"), ("home", "", "#0E5552", "Five rule sets\nin one game", "Пять видов нард\nв одной игре"),
     ("plakoto", "iznik", "#1F3F7A", "Plakoto, Fevga\nand Tavla", "Плакото, февга\nи тавла"), ("themes", "samarkand", "#7A4A12", "20 board\ndesigns", "20 досок\nна выбор"), ("daily", "suzani", "#7A1F33", "Puzzle\nof the Day", "Задача\nдня"), ("lobby", "", "#2A4A2C", "Play with\na friend nearby", "Игра с другом\nрядом")]
for dev, W, H, fs, ty, top, sw, rad in (("phone", 1320, 2868, 128, 300, 580, 1080, 110), ("ipad", 2064, 2752, 128, 270, 520, 1560, 48)):
    for l, loc, k in (("en", "en-US", 3), ("ru", "ru", 4)):
        os.makedirs(f"store/{loc}/{dev}", exist_ok=True)
        for n, p in enumerate(P):
            s = Image.open(f"{D}/{dev}_" + "_".join(x for x in (p[0], l, p[1]) if x) + ".png").convert("RGB")
            im = Image.new("RGB", (W, H), p[2]); d = ImageDraw.Draw(im); f = ImageFont.truetype(F, fs)
            d.multiline_text((W / 2, ty), p[k], font=f, fill="white", anchor="mm", align="center", spacing=22)
            h = round(sw * s.height / s.width); s = s.resize((sw, h), Image.LANCZOS)
            m = Image.new("L", (sw * 2, h * 2), 0); ImageDraw.Draw(m).rounded_rectangle((0, 0, sw * 2, h * 2), rad * 2, fill=255); m = m.resize((sw, h), Image.LANCZOS)
            x, y = (W - sw) // 2, top; d.rounded_rectangle((x - 16, y - 16, x + sw + 16, y + h + 16), rad + 16, fill="#071317"); im.paste(s, (x, y), m)
            im.save(f"store/{loc}/{dev}/{n + 1:02d}_{p[0]}.jpg", quality=90)
