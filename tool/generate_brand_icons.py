#!/usr/bin/env python3
"""从 C3 定稿 Logo 提取白色主体，重绘 B 站官方粉渐变背景并生成全套安卓图标。"""
from pathlib import Path
from PIL import Image, ImageDraw, ImageFont

ROOT = Path(__file__).resolve().parent.parent
SRC = ROOT.parent / 'logo-review' / 'logo候选B-品牌深粉-F26183.png'
TOP = (255, 92, 173)      # #FF5CAD 取自 B 站官方新版桌面图标上部
BOTTOM = (255, 27, 147)   # #FF1B93 取自官方图标下部
ICON_MARK_RATIO = 0.58    # 白色主体宽度占圆角方形图标宽度
ADAPTIVE_VISIBLE_RATIO = 2 / 3  # Android 自适应图标可见区域 72dp / 108dp


def extract_mark(src: Path) -> Image.Image:
    """按绿色通道还原白色主体的平滑 alpha，去掉原粉色背景。"""
    im = Image.open(src).convert('RGB')
    # 源图圆角外有一圈白底；裁到粉底内部再提取，避免把画布白边当成主体
    im = im.crop((100, 100, 930, 930))
    w, h = im.size
    out = Image.new('RGBA', (w, h))
    src_px = im.load()
    dst_px = out.load()
    for y in range(h):
        for x in range(w):
            r, g, b = src_px[x, y]
            # 背景 G≈85~110，白色 G=255；线性还原抗锯齿边缘透明度
            a = max(0.0, min(1.0, (g - 115.0) / 135.0))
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


def save_review(mark: Image.Image) -> None:
    old = Image.open(SRC).convert('RGBA').resize((340, 340), Image.LANCZOS)
    new = make_rounded_icon(mark, 340)
    out = Image.new('RGB', (1200, 440), (255, 255, 255))
    out.paste(old, (30, 20), old)
    out.paste(new, (430, 20), new)
    attach = Path.home() / '.doubao' / 'agent_mode' / 'workspace' / '.sessions' / '38459827896380162' / 'attachments' / 'attachment_1797854331_0'
    if attach.exists():
        shot = Image.open(attach).convert('RGB')
        crop = shot.crop((26, 38, 184, 194)).resize((340, 340), Image.LANCZOS)
        out.paste(crop, (830, 20))
    font = ImageFont.truetype('/usr/share/fonts/opentype/noto/NotoSansCJK-Regular.ttc', 27)
    d = ImageDraw.Draw(out)
    d.text((92, 382), '旧版 #F26183', font=font, fill=(60, 60, 60))
    d.text((442, 382), '新版官方粉渐变', font=font, fill=(60, 60, 60))
    d.text((886, 382), 'B 站官方参考', font=font, fill=(60, 60, 60))
    out.save(ROOT.parent / 'logo-review' / 'Logo呼吸感审核对比.png')


def main() -> None:
    mark = extract_mark(SRC)
    master = make_rounded_icon(mark, 1024)
    (ROOT.parent / 'logo-review' / 'logo候选C-新B站粉-呼吸感-1024.png').parent.mkdir(parents=True, exist_ok=True)
    master.save(ROOT.parent / 'logo-review' / 'logo候选C-新B站粉-呼吸感-1024.png')
    save_review(mark)
    # 应用内品牌图
    make_rounded_icon(mark, 512).save(ROOT / 'assets' / 'brand' / 'app_icon.png')
    # 启动页圆形/圆角方形标识
    densities = {'mdpi': 1, 'hdpi': 1.5, 'xhdpi': 2, 'xxhdpi': 3, 'xxxhdpi': 4}
    for name, scale in densities.items():
        d = ROOT / 'android' / 'app' / 'src' / 'main' / 'res'
        legacy = int(48 * scale)
        icon = make_rounded_icon(mark, legacy)
        icon.save(d / f'mipmap-{name}' / 'ic_launcher.png')
        make_adaptive_background(legacy * 9 // 4).save(d / f'mipmap-{name}' / 'ic_launcher_background.png')
        make_adaptive_foreground(mark, legacy * 9 // 4).save(d / f'mipmap-{name}' / 'ic_launcher_foreground.png')
        make_rounded_icon(mark, int(96 * scale)).save(d / f'drawable-{name}' / 'splash_mark.png')
    print('brand icons generated from', SRC)


if __name__ == '__main__':
    main()
