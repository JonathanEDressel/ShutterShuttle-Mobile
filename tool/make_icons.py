"""Draws the app icons (same design as the desktop logo) for iOS, Android and the two app stores.

    python tool/make_icons.py        (needs Pillow)

iOS: full-bleed squares with no transparency (iOS rounds the corners itself).
Android: an adaptive icon (gradient background + camera foreground) plus classic icons for old launchers.
Stores: store/icon-512.png (Google Play), store/feature-graphic.png (Google Play, 1024x500).
"""

import json
import os

from PIL import Image, ImageDraw, ImageFilter, ImageFont

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
S = 1024
AMBER_TOP = (251, 191, 36)
AMBER_BOTTOM = (234, 88, 12)
INK = (31, 41, 55)
CREAM = (255, 248, 238)


def gradient(w: int, h: int) -> Image.Image:
    g = Image.new("RGBA", (w, h))
    d = ImageDraw.Draw(g)
    for y in range(h):
        t = y / max(1, h - 1)
        d.line([(0, y), (w, y)], fill=tuple(int(a + (b - a) * t) for a, b in zip(AMBER_TOP, AMBER_BOTTOM)) + (255,))
    return g


def artwork() -> Image.Image:
    """The speed lines and the camera, on transparency (1024x1024, same placement as the desktop logo)."""
    img = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    for y, x0, length in ((430, 110, 210), (540, 70, 250), (650, 130, 190)):
        d.rounded_rectangle([x0, y - 26, x0 + length, y + 26], radius=26, fill=CREAM)
    cam = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    cd = ImageDraw.Draw(cam)
    cd.rounded_rectangle([340, 360, 900, 760], radius=80, fill=CREAM)
    cd.rounded_rectangle([470, 290, 660, 400], radius=40, fill=CREAM)
    cd.ellipse([500, 430, 760, 690], fill=INK)
    cd.ellipse([550, 480, 710, 640], fill=AMBER_BOTTOM)
    cd.ellipse([585, 505, 640, 560], fill=CREAM)
    cd.rounded_rectangle([780, 400, 850, 440], radius=18, fill=AMBER_TOP)
    cam = cam.rotate(8, resample=Image.BICUBIC, center=(620, 525))
    img.alpha_composite(cam)
    return img


def full_bleed(size: int, art: Image.Image) -> Image.Image:
    img = gradient(S, S)
    img.alpha_composite(art)
    return img.convert("RGB").resize((size, size), Image.LANCZOS)


def rounded(size: int, art: Image.Image) -> Image.Image:
    img = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    mask = Image.new("L", (S, S), 0)
    ImageDraw.Draw(mask).rounded_rectangle([24, 24, S - 24, S - 24], radius=220, fill=255)
    img.paste(gradient(S, S), (0, 0), mask)
    img.alpha_composite(art)
    return img.resize((size, size), Image.LANCZOS)


def main() -> None:
    art = artwork()

    # iOS
    iconset = os.path.join(ROOT, "ios", "Runner", "Assets.xcassets", "AppIcon.appiconset")
    contents = json.load(open(os.path.join(iconset, "Contents.json"), encoding="utf-8"))
    for entry in contents["images"]:
        if "filename" not in entry:
            continue
        pts = float(entry["size"].split("x")[0])
        scale = int(entry["scale"].rstrip("x"))
        full_bleed(round(pts * scale), art).save(os.path.join(iconset, entry["filename"]))

    # Android
    res = os.path.join(ROOT, "android", "app", "src", "main", "res")
    for folder, px in (("mdpi", 48), ("hdpi", 72), ("xhdpi", 96), ("xxhdpi", 144), ("xxxhdpi", 192)):
        out = os.path.join(res, f"mipmap-{folder}")
        os.makedirs(out, exist_ok=True)
        rounded(px, art).save(os.path.join(out, "ic_launcher.png"))
        layer = round(px * 108 / 48)                       # adaptive layers are 108dp
        gradient(layer, layer).save(os.path.join(out, "ic_launcher_background.png"))
        fg = Image.new("RGBA", (S, S), (0, 0, 0, 0))
        inner = round(S * 0.70)                            # keep the camera inside the 72dp safe zone
        fg.alpha_composite(art.resize((inner, inner), Image.LANCZOS), ((S - inner) // 2, (S - inner) // 2))
        fg.resize((layer, layer), Image.LANCZOS).save(os.path.join(out, "ic_launcher_foreground.png"))
    anydpi = os.path.join(res, "mipmap-anydpi-v26")
    os.makedirs(anydpi, exist_ok=True)
    with open(os.path.join(anydpi, "ic_launcher.xml"), "w", encoding="utf-8") as f:
        f.write('<?xml version="1.0" encoding="utf-8"?>\n'
                '<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">\n'
                '    <background android:drawable="@mipmap/ic_launcher_background" />\n'
                '    <foreground android:drawable="@mipmap/ic_launcher_foreground" />\n'
                '    <monochrome android:drawable="@mipmap/ic_launcher_foreground" />\n'
                '</adaptive-icon>\n')

    # Store artwork
    store = os.path.join(ROOT, "store")
    os.makedirs(store, exist_ok=True)
    full_bleed(512, art).save(os.path.join(store, "icon-512.png"))
    full_bleed(1024, art).save(os.path.join(store, "icon-1024.png"))
    fg = gradient(1024, 500)
    logo = rounded(300, art)
    shadow = Image.new("RGBA", fg.size, (0, 0, 0, 0))
    ImageDraw.Draw(shadow).rounded_rectangle([92, 122, 372, 402], radius=64, fill=(120, 40, 0, 110))
    fg.alpha_composite(shadow.filter(ImageFilter.GaussianBlur(18)))
    fg.alpha_composite(logo, (80, 100))
    d = ImageDraw.Draw(fg)
    try:
        bold = ImageFont.truetype("segoeuib.ttf", 74)
        reg = ImageFont.truetype("segoeui.ttf", 36)
    except OSError:
        bold = reg = ImageFont.load_default()
    d.text((420, 150), "ShutterShuttle", font=bold, fill=(255, 255, 255))
    d.text((424, 250), "Back up your photos to\nyour own PC. No cloud.", font=reg, fill=CREAM, spacing=8)
    fg.convert("RGB").save(os.path.join(store, "feature-graphic.png"))
    print("icons written")


if __name__ == "__main__":
    main()
