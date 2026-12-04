"""官网展示图导出：build/site_shots/*.png → site/public/img/shots/<页面>-<配色>-<宽度>.webp

用法：python tool/site_shots.py
截图由 test/site_shots_test.dart 生成（SITE_SHOTS=1 flutter test test/site_shots_test.dart），
这里只做缩到 600 / 900 宽 + 转 WebP：站点按屏幕 DPR 选图（srcset），
首屏那张课表图因此从 96 KB 的 JPEG 降到二十几 KB。
"""
import os

from PIL import Image

SRC = os.path.join("build", "site_shots")
DST = os.path.join("site", "public", "img", "shots")
WIDTHS = [600, 900]
PAGES = ["timetable", "ecard", "grades", "activities", "tools", "update"]
PALETTES = ["dark", "light"]

os.makedirs(DST, exist_ok=True)
for page in PAGES:
    for palette in PALETTES:
        src = os.path.join(SRC, f"{page}-{palette}.png")
        if not os.path.exists(src):
            print("skip", src)
            continue
        im = Image.open(src).convert("RGB")
        w, h = im.size
        for tw in WIDTHS:
            out = os.path.join(DST, f"{page}-{palette}-{tw}.webp")
            th = round(h * tw / w)
            im.resize((tw, th), Image.LANCZOS).save(out, "WEBP", quality=80, method=6)
            print(f"{out}  {tw}x{th}  {os.path.getsize(out) // 1024} KB")
