#!/usr/bin/env python3
"""从现有品牌图标提取白色主体，使用 B 站官方 App 图标粉渐变生成全套安卓图标。"""
from pathlib import Path
from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parent.parent
SRC = ROOT / 'assets' / 'brand' / 'app_icon.png'

# 取自 B 站官方国际版 App 图标（App Store 正式素材）的纵向渐变采样
TOP = (255, 109, 158)      # #FF6D9E
BOTTOM = (255, 53, 117)    # #FF3575
ICON_MARK_RATIO = 0.58     # 白色主体宽度占圆角方形图标宽度
ADAPTIVE_VISIBLE_RATIO = 2 / 3  # Android 自适应图标可见区域 72dp / 108dp


def extract_mark(src: Path) -> Image.Image:
    """按行背景色还原白色主体的平滑 alpha，去掉粉色背景。"""
    im = Image.open(src).convert('RGB')
    # 裁掉圆角外区域，只保留粉底内部的标记
    margin = 56
    im = im.crop((margin, margin, im.width - margin, im.height - margin))
    w, h = im.size
    out = Image.new('RGBA', (w, h))
    src_px = im.load()
    dst_px = out.load()
    for y in range(h):
        bg_g = src_px[0, y][1]  # 每行最左侧为纯背景
        span = max(1, 255 - bg_g)
        for x in range(w):
            g = src_px[x, y][1]
            a = max(0.0, min(1.0, (g - bg_g) / span))
            # 去掉极低透明度噪点，避免背景边缘残留
            if a < 0.01:
                a = 0.0
            if a > 0:
                dst_px[x, y] = (255, 255, 255, int(round(a * 255)))
    bbox = out.split()[3].getbbox()
    return out.crop(bbox)


def gradient(w: int, h: int) -> Image.Image:
    im = Image.new('RGB', (w, h))
    px = im.load()
    for y in range(h):
        t = y / max(1, h - 1)
        c = tuple(int(round(TOP[i] + (BOTTOM[i] - TOP[i]) * t)) for i in range(3))
        for x in range(w):
            px[x, y] = c
    return im.convert('RGBA')


def rounded_mask(size: int, radius_ratio: float = 0.225) -> Image.Image:
    big = size * 2
    mask = Image.new('L', (big, big), 0)
    ImageDraw.Draw(mask).rounded_rectangle(
        [0, 0, big - 1, big - 1], radius=int(big * radius_ratio), fill=255
    )
    return mask.resize((size, size), Image.LANCZOS)


def make_rounded_icon(mark: Image.Image, size: int, mark_ratio: float = ICON_MARK_RATIO) -> Image.Image:
    # 2x 超采样后缩回，保持边缘干净
    s = size * 2
    bg = gradient(s, s)
    mw = int(round(s * mark_ratio))
    mh = int(round(mw * mark.height / mark.width))
    m = mark.resize((mw, mh), Image.LANCZOS)
    x = (s - mw) // 2
    y = (s - mh) // 2
    bg.alpha_composite(m, (x, y))
    bg.putalpha(rounded_mask(s))
    return bg.resize((size, size), Image.LANCZOS)


def make_adaptive_background(size: int) -> Image.Image:
    return gradient(size, size)


def make_adaptive_foreground(mark: Image.Image, size: int) -> Image.Image:
    s = size * 2
    canvas = Image.new('RGBA', (s, s), (0, 0, 0, 0))
    # 目标：白色主体宽度占「实际可见 2/3 画布」的同一比例
    mw = int(round(s * ICON_MARK_RATIO * ADAPTIVE_VISIBLE_RATIO))
    mh = int(round(mw * mark.height / mark.width))
    m = mark.resize((mw, mh), Image.LANCZOS)
    canvas.alpha_composite(m, ((s - mw) // 2, (s - mh) // 2))
    return canvas.resize((size, size), Image.LANCZOS)


def main() -> None:
    mark = extract_mark(SRC)
    # 应用内品牌图
    make_rounded_icon(mark, 512).save(SRC)
    # 启动页与桌面图标
    densities = {'mdpi': 1, 'hdpi': 1.5, 'xhdpi': 2, 'xxhdpi': 3, 'xxxhdpi': 4}
    for name, scale in densities.items():
        d = ROOT / 'android' / 'app' / 'src' / 'main' / 'res'
        legacy = int(48 * scale)
        icon = make_rounded_icon(mark, legacy)
        icon.save(d / f'mipmap-{name}' / 'ic_launcher.png')
        make_adaptive_background(legacy * 9 // 4).save(d / f'mipmap-{name}' / 'ic_launcher_background.png')
        make_adaptive_foreground(mark, legacy * 9 // 4).save(d / f'mipmap-{name}' / 'ic_launcher_foreground.png')
        make_rounded_icon(mark, int(96 * scale)).save(d / f'drawable-{name}' / 'splash_mark.png')
    print('brand icons generated with official gradient #FF6D9E -> #FF3575')


if __name__ == '__main__':
    main()