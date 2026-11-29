"""Draws the Mailbox app icon: hot gradient + white mailbox. Run: python3 make_icon.py <out_dir>"""
import json, os, sys
from PIL import Image, ImageDraw, ImageFilter

S = 4096  # draw big, then shrink for smooth edges


def lerp(a, b, t):
    return tuple(int(a[i] + (b[i] - a[i]) * t) for i in range(3))


def gradient(size):
    stops = [(0.0, (255, 176, 58)), (0.5, (255, 77, 109)), (1.0, (206, 30, 110))]
    small = 256
    img = Image.new("RGB", (small, small))
    px = img.load()
    for y in range(small):
        for x in range(small):
            t = (x + y) / (2 * (small - 1))
            for (t0, c0), (t1, c1) in zip(stops, stops[1:]):
                if t0 <= t <= t1:
                    px[x, y] = lerp(c0, c1, (t - t0) / (t1 - t0))
                    break
    img = img.resize((size, size), Image.BICUBIC)
    # Soft light from the top-left.
    glow = Image.new("L", (size, size), 0)
    ImageDraw.Draw(glow).ellipse((-size * 0.3, -size * 0.35, size * 0.75, size * 0.6), fill=90)
    glow = glow.filter(ImageFilter.GaussianBlur(size * 0.12))
    return Image.composite(Image.new("RGB", (size, size), (255, 236, 200)), img, glow)


def mailbox_mask(size):
    m = Image.new("L", (size, size), 0)
    d = ImageDraw.Draw(m)
    k = size / 4096
    def box(x0, y0, x1, y1):
        return (x0 * k, y0 * k, x1 * k, y1 * k)
    # Flag (raised) on the right.
    d.rounded_rectangle(box(2640, 1000, 2760, 1700), radius=60 * k, fill=255)
    d.rounded_rectangle(box(2700, 860, 3220, 1200), radius=70 * k, fill=255)
    # Post.
    d.rounded_rectangle(box(1880, 2450, 2160, 3260), radius=50 * k, fill=255)
    d.rounded_rectangle(box(1620, 3150, 2420, 3290), radius=60 * k, fill=255)
    # Body: rounded top, flatter bottom.
    d.rounded_rectangle(box(940, 1450, 2960, 2600), radius=560 * k, fill=255)
    d.rounded_rectangle(box(940, 2040, 2960, 2600), radius=110 * k, fill=255)
    # Door seam and handle cut out of the body.
    d.rounded_rectangle(box(1395, 1560, 1475, 2600), radius=40 * k, fill=0)
    d.rounded_rectangle(box(1060, 1960, 1290, 2060), radius=50 * k, fill=0)
    return m


def icon_square(size=1024):
    bg = gradient(S)
    mask = mailbox_mask(S)
    # Gentle shadow under the glyph.
    shadow = mask.filter(ImageFilter.GaussianBlur(S * 0.02))
    dark = Image.new("RGB", (S, S), (150, 20, 60))
    bg = Image.composite(dark, bg, shadow.point(lambda v: int(v * 0.35)).transform(
        (S, S), Image.AFFINE, (1, 0, 0, 0, 1, -int(S * 0.012))))
    bg.paste((255, 255, 255), (0, 0), mask)
    return bg.resize((size, size), Image.LANCZOS)


def icon_mac(size=1024):
    art = icon_square(S)
    canvas = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    inset = int(S * 100 / 1024)
    w = S - 2 * inset
    art = art.resize((w, w), Image.LANCZOS).convert("RGBA")
    rmask = Image.new("L", (w, w), 0)
    ImageDraw.Draw(rmask).rounded_rectangle((0, 0, w, w), radius=int(w * 0.225), fill=255)
    shadow = Image.new("L", (S, S), 0)
    ImageDraw.Draw(shadow).rounded_rectangle((inset, inset + S * 0.012, inset + w, inset + w + S * 0.012), radius=int(w * 0.225), fill=110)
    shadow = shadow.filter(ImageFilter.GaussianBlur(S * 0.015))
    canvas.paste((0, 0, 0, 255), (0, 0), shadow)
    canvas.paste(art, (inset, inset), rmask)
    return canvas.resize((size, size), Image.LANCZOS)


def main(out):
    os.makedirs(out, exist_ok=True)
    icon_square(1024).save(os.path.join(out, "icon-ios-1024.png"))
    mac = icon_mac(1024)
    images = [{"filename": "icon-ios-1024.png", "idiom": "universal", "platform": "ios", "size": "1024x1024"}]
    for pt in (16, 32, 128, 256, 512):
        for scale in (1, 2):
            px = pt * scale
            name = f"icon-mac-{pt}@{scale}x.png"
            mac.resize((px, px), Image.LANCZOS).save(os.path.join(out, name))
            images.append({"filename": name, "idiom": "mac", "scale": f"{scale}x", "size": f"{pt}x{pt}"})
    with open(os.path.join(out, "Contents.json"), "w") as f:
        json.dump({"images": images, "info": {"author": "xcode", "version": 1}}, f, indent=2)


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else "AppIcon.appiconset")
