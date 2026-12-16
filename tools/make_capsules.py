#!/usr/bin/env python3
"""從 1080p store 截圖合成 Steam 膠囊圖與頁面背景（純 Pillow，無網路素材）。

規格（Steam 官方）：
  capsule_616x353  主視覺（cap）
  capsule_460x215  橫版（small capsule）
  capsule_374x448  直式海報（vertical capsule）
  background_1438x810  頁面背景

用法：python3 tools/make_capsules.py
輸入：store/screenshot_boss_slam.png、store/screenshot_mages.png
輸出：store/capsule_*.png、store/background_1438x810.png
"""
from pathlib import Path

from PIL import Image, ImageDraw, ImageFilter, ImageFont

STORE = Path(__file__).resolve().parent.parent / "store"
TITLE_ZH = "聖戰遺蹟"
TITLE_EN = "WAR RPG SLICE"


def _font(size: int) -> ImageFont.FreeTypeFont:
    # macOS 內建繁體中文字型（系統自帶，免下載，授權為 Apple 系統字型）
    for p in (
        "/System/Library/Fonts/PingFang.ttc",
        "/System/Library/Fonts/Supplemental/Arial Unicode.ttf",
        "/System/Library/Fonts/Hiragino Sans GB.ttc",
    ):
        try:
            return ImageFont.truetype(p, size)
        except OSError:
            continue
    return ImageFont.load_default()


def _cover_crop(img: Image.Image, w: int, h: int, bias_y: float = 0.5) -> Image.Image:
    """等比放大後以 bias_y（0=頂 0.5=中 1=底）為垂直重心裁切滿版。"""
    scale = max(w / img.width, h / img.height)
    sw, sh = round(img.width * scale), round(img.height * scale)
    resized = img.resize((sw, sh), Image.LANCZOS)
    x = (sw - w) // 2
    y = round((sh - h) * bias_y)
    return resized.crop((x, y, x + w, y + h))


def _paint_over(img: Image.Image) -> Image.Image:
    """抹 HUD 的正確路徑＝「源圖重拍」而不是後製貼補：實測翻轉/平移補丁
    在模糊图上全是明顯縫隙。做法：把原 1080p 截圖頂部（BOSS 血條列）與
    左側（鍵位說明列）先換成「同一張圖乾淨列」的平鋪再裁切，裁切之後
    所有補丁都在畫面外或被縮到不明顯。"""
    out = img.copy()
    w, h = out.size
    # 頂部 0~0.085h（BOSS 血條＋任務列）→ 用 y=0.115h 的天空單列平鋪。
    # getpixel 在模糊後會滲色（實測踩雷）→ 取整列平均色
    def _row_avg(y: int, x0: float, x1: float):
        col = out.crop((int(w * x0), y, int(w * x1), y + 1)).resize((1, 1))
        return col.getpixel((0, 0))
    sky = _row_avg(int(h * 0.115), 0.3, 0.7)
    top = Image.new("RGBA", (w, int(h * 0.085)), sky)
    out.paste(top, (0, 0))
    # 左上紅藍條 0~0.075h、x 0~0.16w → 同一天空色
    out.paste(Image.new("RGBA", (int(w * 0.16), int(h * 0.075)), sky), (0, 0))
    # 左側鍵位說明 y 0.5~0.72h、x 0~0.15w → 用同高度 x 0.6~0.75w 的
    # 純沙地塊平移（該區在這兩張圖都是空地），模糊融邊
    patch = out.crop((int(w * 0.6), int(h * 0.5), int(w * 0.75), int(h * 0.72)))
    patch = patch.resize((int(w * 0.15), int(h * 0.22)), Image.BILINEAR)
    out.paste(patch.filter(ImageFilter.GaussianBlur(4)), (0, int(h * 0.5)))
    return out


def _title_block(draw: ImageDraw.ImageDraw, w: int, y: int,
                 zh: int, en: int, center_x=None) -> None:
    cx = center_x if center_x is not None else w // 2
    zf, ef = _font(zh), _font(en)
    tb = draw.textbbox((0, 0), TITLE_ZH, font=zf)
    tw, th = tb[2] - tb[0], tb[3] - tb[1]
    # 陰影 → 亮字，淺色場景上也讀得到
    for dx, dy in ((2, 3), (-1, 2)):
        draw.text((cx - tw // 2 + dx, y + dy), TITLE_ZH, font=zf, fill=(10, 8, 6, 220))
    draw.text((cx - tw // 2, y), TITLE_ZH, font=zf, fill=(255, 240, 214, 255))
    eb = draw.textbbox((0, 0), TITLE_EN, font=ef)
    ew = eb[2] - eb[0]
    draw.text((cx - ew // 2, y + th + 10), TITLE_EN, font=ef, fill=(240, 200, 120, 255))


def _bottom_shade(img: Image.Image, h_frac: float) -> None:
    w, h = img.size
    shade = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    d = ImageDraw.Draw(shade)
    hh = int(h * h_frac)
    for i in range(hh):
        a = int(170 * i / max(hh - 1, 1))
        d.line([(0, h - hh + i), (w, h - hh + i)], fill=(8, 6, 10, a))
    img.alpha_composite(shade)


def main() -> None:
    slam = Image.open(STORE / "screenshot_boss_slam.png").convert("RGBA")
    mages = Image.open(STORE / "screenshot_mages.png").convert("RGBA")

    # 1) 主視覺 616x353：BOSS 衝鋒圖、重心偏下（BOSS 在畫面中下部），
    #    先抹 HUD 再底部漸層壓字
    cap = _paint_over(_cover_crop(slam, 616, 353, bias_y=0.55))
    _bottom_shade(cap, 0.5)
    _title_block(ImageDraw.Draw(cap), 616, 353 - 108, 54, 20)
    cap.convert("RGB").save(STORE / "capsule_616x353.png")

    # 2) 橫版 460x215：同圖更緊，字再小一號
    small = _paint_over(_cover_crop(slam, 460, 215, bias_y=0.55))
    _bottom_shade(small, 0.55)
    _title_block(ImageDraw.Draw(small), 460, 215 - 74, 38, 15)
    small.convert("RGB").save(STORE / "capsule_460x215.png")

    # 3) 直式 374x448：用法師團戰圖（縱向元素多），抹 HUD 後頂部壓字
    vert = _paint_over(_cover_crop(mages, 374, 448, bias_y=0.45))
    top = Image.new("RGBA", vert.size, (0, 0, 0, 0))
    td = ImageDraw.Draw(top)
    hh = int(448 * 0.42)
    for i in range(hh):
        a = int(160 * (hh - i) / max(hh - 1, 1))
        td.line([(0, i), (374, i)], fill=(8, 6, 10, a))
    vert.alpha_composite(top)
    _title_block(ImageDraw.Draw(vert), 374, 34, 44, 17)
    vert.convert("RGB").save(STORE / "capsule_374x448.png")

    # 4) 頁面背景 1438x810：法師團戰圖輕微模糊（前景不搶內容區）＋抹 HUD
    bg = _paint_over(_cover_crop(mages, 1438, 810, bias_y=0.5))
    bg = bg.filter(ImageFilter.GaussianBlur(2))
    bg.convert("RGB").save(STORE / "background_1438x810.png")

    for f in ("capsule_616x353.png", "capsule_460x215.png",
              "capsule_374x448.png", "background_1438x810.png"):
        im = Image.open(STORE / f)
        print(f, im.size)


if __name__ == "__main__":
    main()
