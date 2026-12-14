#!/usr/bin/env python3
"""BOSS 怒吼聲波環貼圖：白色環帶＋透明背景（alpha 通道成形），CC0 原創。

★ 踩過的坑（迭代收斂記錄）：
 1. 舊版「灰底黑環」alpha 全 255——Alpha 混合下整片不透明平鋪地面。
    環形必須靠 alpha 通道成形。
 2. 環帶不能太細：環擴張到半徑 6m 級別時，幾 px 的細線投到地面只剩
    幾公分，俯角鏡頭肉眼不可見。
 3. 環帶不能太淡：實測 alpha 峰值只有 ~190 的寬柔環，在黃沙地上
    完全看不見（截圖 0 個橙色像素）。正解＝環帶中心 alpha 255 實心、
    一條明确的主環＋外缘一道高光，而不是三層低 alpha 柔光疊加。
 輸出 assets/textures/fx/roar_ring.png
"""
from pathlib import Path

from PIL import Image, ImageFilter

OUT = Path(__file__).resolve().parent.parent / "assets/textures/fx/roar_ring.png"
SIZE = 256


def gen() -> None:
    cx = cy = SIZE / 2.0
    alpha = bytearray(SIZE * SIZE)
    # 徑向 alpha 剖面（r 為歸一化半徑 0..1）：
    #   r < 0.30      全透明（環心留空）
    #   0.30 -> 0.44  主環：0.34 起快速爬升，0.37-0.42 保持 255 實心
    #   0.44 -> 0.47  外缘高光的尾巴（柔化 3px）
    #   其餘          全透明
    for y in range(SIZE):
        dy = (y + 0.5 - cy) / cx
        row = y * SIZE
        for x in range(SIZE):
            dx = (x + 0.5 - cx) / cx
            r = (dx * dx + dy * dy) ** 0.5
            if r < 0.30 or r > 0.47:
                continue
            if r < 0.37:
                a = (r - 0.30) / 0.07
            elif r <= 0.42:
                a = 1.0
            else:
                a = 1.0 - (r - 0.42) / 0.05
            alpha[row + x] = max(0, min(255, int(a * 255)))
    img = Image.frombytes("L", (SIZE, SIZE), bytes(alpha))
    img = img.filter(ImageFilter.GaussianBlur(1.2))  # 只消鋸齒，不糊掉環帶
    rgb = Image.new("RGB", (SIZE, SIZE), (255, 255, 255))
    rgba = Image.merge("RGBA", (*rgb.split(), img))
    OUT.parent.mkdir(parents=True, exist_ok=True)
    rgba.save(OUT)
    print(f"wrote {OUT}")


if __name__ == "__main__":
    gen()
