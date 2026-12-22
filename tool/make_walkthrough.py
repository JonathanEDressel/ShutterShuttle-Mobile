"""Builds the pictures for the in-app setup walkthrough: real screenshots, cropped to the part that matters, with an
orange ring around the thing to look at or tap.

    python tool/make_walkthrough.py --desktop ../ShutterShuttle --out assets/walkthrough --app flutter
    python tool/make_walkthrough.py --desktop ../ShutterShuttle --out ../ShutterShuttle-Expo/assets/walkthrough \
        --app expo --expo-shots <folder with expo_pair.png and expo_home.png>
"""

import argparse
import os

from PIL import Image, ImageDraw, ImageFilter

RING = (234, 88, 12)        # deep orange
GLOW = (245, 158, 11, 90)   # amber, see-through
BORDER = (240, 226, 204)
WIDTH = 900                 # every picture is this wide


def card(shot: Image.Image, crop: tuple, ring: tuple) -> Image.Image:
    """Crops [shot], scales it to WIDTH, rings [ring] (in the shot's own pixels) and frames it as a rounded card."""
    x0, y0, x1, y1 = crop
    part = shot.convert("RGB").crop(crop)
    scale = WIDTH / (x1 - x0)
    part = part.resize((WIDTH, round((y1 - y0) * scale)), Image.LANCZOS)
    rx0, ry0, rx1, ry1 = [(v - o) * scale for v, o in zip(ring, (x0, y0, x0, y0))]
    pad = 10

    over = Image.new("RGBA", part.size, (0, 0, 0, 0))
    d = ImageDraw.Draw(over)
    box = (rx0 - pad, ry0 - pad, rx1 + pad, ry1 + pad)
    radius = min(36, (box[3] - box[1]) / 2)
    d.rounded_rectangle(box, radius=radius, outline=GLOW, width=22)
    over = over.filter(ImageFilter.GaussianBlur(6))
    d = ImageDraw.Draw(over)
    d.rounded_rectangle(box, radius=radius, outline=RING + (255,), width=8)
    img = Image.alpha_composite(part.convert("RGBA"), over)

    # Rounded corners and a thin warm border.
    mask = Image.new("L", img.size, 0)
    ImageDraw.Draw(mask).rounded_rectangle((0, 0, img.width - 1, img.height - 1), radius=40, fill=255)
    out = Image.new("RGBA", img.size, (0, 0, 0, 0))
    out.paste(img, (0, 0), mask)
    ImageDraw.Draw(out).rounded_rectangle((1, 1, img.width - 2, img.height - 2), radius=40, outline=BORDER + (255,), width=3)
    return out


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--desktop", required=True, help="the ShutterShuttle desktop repo (for docs/screenshot.png)")
    ap.add_argument("--out", required=True)
    ap.add_argument("--app", choices=["flutter", "expo"], required=True)
    ap.add_argument("--expo-shots", help="folder with expo_pair.png and expo_home.png (phone screenshots)")
    a = ap.parse_args()
    os.makedirs(a.out, exist_ok=True)
    here = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))

    desk = Image.open(os.path.join(a.desktop, "docs", "screenshot.png"))       # 720 x 540
    pics = {
        "pc_qr": card(desk, (0, 0, 720, 440), (24, 96, 313, 418)),
        "pc_send": card(desk, (330, 0, 720, 230), (462, 30, 592, 62)),
    }
    if a.app == "flutter":
        shots = os.path.join(here, "store", "screenshots")
        pair = Image.open(os.path.join(shots, "android-1-pair.png"))
        home = Image.open(os.path.join(shots, "android-2-home.png"))
        pics["phone_scan"] = card(pair, (0, 1410, 1080, 1760), (260, 1450, 820, 1602))
        pics["phone_backup"] = card(home, (0, 380, 1080, 1280), (105, 1090, 975, 1225))
        pics["phone_auto"] = card(home, (0, 1300, 1080, 1720), (53, 1317, 1027, 1525))
    else:
        pair = Image.open(os.path.join(a.expo_shots, "expo_pair.png"))
        home = Image.open(os.path.join(a.expo_shots, "expo_home.png"))
        pics["phone_scan"] = card(pair, (0, 400, 1080, 1690), (68, 710, 1012, 1662))
        pics["phone_backup"] = card(home, (0, 540, 1080, 1320), (98, 825, 984, 980))

    for name, img in pics.items():
        path = os.path.join(a.out, f"{name}.png")
        img.save(path, optimize=True)
        print(path, img.size)


if __name__ == "__main__":
    main()
