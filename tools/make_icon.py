#!/usr/bin/env python3
"""生成分层图标：LED 点阵风格的像素时钟。

用法：python3 tools/make_icon.py
输出：
  AppScope/resources/base/media/{foreground,background,app_icon}.png
  entry/src/main/resources/base/media/{foreground,background,app_icon,startIcon}.png
  docs/store/icon_1024.png（上架素材，已合成）
"""
import math
import os
from PIL import Image, ImageDraw

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
S = 1024          # 分层图标要求 1024×1024
GRID = 21         # 前景 21×21 个像素点
CELL = 36         # 每个像素点 36px，整块 756px（约占图标 74%）
GAP = 6

AMBER_TOP = (255, 186, 82)
AMBER_BOTTOM = (255, 140, 26)
WHITE = (234, 240, 250)
CYAN = (90, 200, 250)


def lerp(a, b, t):
    return tuple(int(round(a[i] + (b[i] - a[i]) * t)) for i in range(3))


def background():
    img = Image.new('RGBA', (S, S))
    d = ImageDraw.Draw(img)
    top, bottom = (30, 37, 54), (11, 14, 20)
    for y in range(S):
        d.line([(0, y), (S, y)], fill=lerp(top, bottom, y / (S - 1)) + (255,))
    # 暗色点阵底纹，像一块没点亮的 LED 屏（画在单独一层上再混合，否则会直接覆盖成白点）
    dots = Image.new('RGBA', (S, S), (0, 0, 0, 0))
    dd = ImageDraw.Draw(dots)
    step = 32
    for gy in range(step // 2, S, step):
        for gx in range(step // 2, S, step):
            dd.ellipse([gx - 5, gy - 5, gx + 5, gy + 5], fill=(255, 255, 255, 16))
    return Image.alpha_composite(img, dots)


def foreground():
    img = Image.new('RGBA', (S, S), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    c = GRID // 2
    pixels = {}
    # 中点画圆：单像素宽、八向对称的圆环
    r = 9
    x, y, err = r, 0, 1 - r
    while x >= y:
        for px, py in ((x, y), (y, x), (-y, x), (-x, y), (-x, -y), (-y, -x), (y, -x), (x, -y)):
            pixels[(c + px, c + py)] = lerp(AMBER_TOP, AMBER_BOTTOM, (c + py) / (GRID - 1))
        y += 1
        if err < 0:
            err += 2 * y + 1
        else:
            x -= 1
            err += 2 * (y - x) + 1
    # 12 / 3 / 6 / 9 点刻度
    for dx, dy in ((0, -7), (7, 0), (0, 7), (-7, 0)):
        pixels[(c + dx, c + dy)] = WHITE
    # 指针都走 45° 对角线，像素对齐不出锯齿：时针朝左上，分针朝右上
    for i in range(1, 5):
        pixels[(c - i, c - i)] = WHITE
    for i in range(1, 6):
        pixels[(c + i, c - i)] = CYAN
    pixels[(c, c)] = AMBER_TOP
    origin = (S - GRID * CELL) // 2
    for (x, y), color in pixels.items():
        x0 = origin + x * CELL + GAP // 2
        y0 = origin + y * CELL + GAP // 2
        d.rounded_rectangle([x0, y0, x0 + CELL - GAP, y0 + CELL - GAP], radius=6, fill=color + (255,))
    return img


def main():
    bg = background()
    fg = foreground()
    flat = Image.alpha_composite(bg, fg)
    for sub in ('AppScope/resources/base/media', 'entry/src/main/resources/base/media'):
        out = os.path.join(ROOT, sub)
        bg.save(os.path.join(out, 'background.png'))
        fg.save(os.path.join(out, 'foreground.png'))
        flat.convert('RGB').resize((512, 512), Image.LANCZOS).save(os.path.join(out, 'app_icon.png'))
    # 启动页图标：只放前景，底色由 start_window_background 提供
    fg.resize((512, 512), Image.LANCZOS).save(os.path.join(ROOT, 'entry/src/main/resources/base/media/startIcon.png'))
    store = os.path.join(ROOT, 'docs/store')
    os.makedirs(store, exist_ok=True)
    flat.convert('RGB').save(os.path.join(store, 'icon_1024.png'))
    flat.convert('RGB').resize((216, 216), Image.LANCZOS).save(os.path.join(store, 'icon_216.png'))


if __name__ == '__main__':
    main()
