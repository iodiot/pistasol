"""Builds the App Store product page header (3840x1646) and search results asset (3840x2560).

    uv run --with pillow tools/creative_assets.py

A softened map of the city fills the background; the open iPhone Duo sits in the middle, where every crop keeps
it, with two iPhones beside it. No text: the App Store sets the name and subtitle over the header itself.
"""
from pathlib import Path

from PIL import Image, ImageDraw, ImageFilter

ROOT = Path(__file__).resolve().parent.parent
SHOTS = ROOT / "release/app-store/screenshots-1.0"
OUT = ROOT / "release/app-store/creative-assets-1.0"
LAND = (243, 230, 207)
INK = (43, 45, 92)
BEZEL = (24, 24, 30)


def background(size: tuple[int, int]) -> Image.Image:
    w, h = size
    city = Image.open(SHOTS / "iphone/03-city-map.png").convert("RGB")
    band = city.crop((0, 700, city.width, 2150))            # the map without the top bar and the slider
    scale = max(w / band.width, h / band.height) * 1.05
    band = band.resize((int(band.width * scale), int(band.height * scale)), Image.LANCZOS)
    left, top = (band.width - w) // 2, (band.height - h) // 2
    bg = band.crop((left, top, left + w, top + h)).filter(ImageFilter.GaussianBlur(26))
    bg = Image.blend(bg, Image.new("RGB", size, LAND), 0.35)
    # darken towards the edges so the devices stand out
    shade = Image.new("L", size, 0)
    d = ImageDraw.Draw(shade)
    steps = 60
    for i in range(steps):
        t = i / steps
        inset_x, inset_y = int(w * 0.5 * t), int(h * 0.5 * t)
        d.ellipse((-w * 0.25 + inset_x, -h * 0.4 + inset_y, w * 1.25 - inset_x, h * 1.4 - inset_y),
                  fill=int(185 * (1 - t)))
    shade = shade.filter(ImageFilter.GaussianBlur(80))
    dark = Image.new("RGB", size, (74, 50, 36))
    return Image.composite(dark, bg, shade)


def device(shot: Path, height: int, radius_frac: float, bezel_frac: float, island: bool = False,
           fold: bool = False) -> Image.Image:
    img = Image.open(shot).convert("RGB")
    if island:
        # the camera island, as on the phone (screenshots leave it out)
        d = ImageDraw.Draw(img)
        k = img.width / 1206
        d.rounded_rectangle((603 * k - 142 * k, 40 * k, 603 * k + 142 * k, 150 * k), 55 * k, fill=(0, 0, 0))
    if fold:
        # a faint crease down the middle of the unfolded screen
        overlay = Image.new("RGBA", img.size, (0, 0, 0, 0))
        d = ImageDraw.Draw(overlay)
        cx = img.width // 2
        for dx, a in ((0, 46), (-3, 22), (3, 22), (-7, 10), (7, 10)):
            d.line((cx + dx, 0, cx + dx, img.height), fill=(0, 0, 0, a), width=3)
        img = Image.alpha_composite(img.convert("RGBA"), overlay).convert("RGB")
    sh = height
    sw = int(img.width * sh / img.height)
    img = img.resize((sw, sh), Image.LANCZOS)
    bezel = int(min(sw, sh) * bezel_frac)
    W, H = sw + 2 * bezel, sh + 2 * bezel
    r = int(min(W, H) * radius_frac)
    out = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    frame = Image.new("L", (W, H), 0)
    ImageDraw.Draw(frame).rounded_rectangle((0, 0, W - 1, H - 1), r, fill=255)
    out.paste(Image.new("RGBA", (W, H), BEZEL + (255,)), (0, 0), frame)
    screen = Image.new("L", (sw, sh), 0)
    ImageDraw.Draw(screen).rounded_rectangle((0, 0, sw - 1, sh - 1), max(r - bezel, 8), fill=255)
    out.paste(img, (bezel, bezel), screen)
    return out


def place(canvas: Image.Image, item: Image.Image, cx: int, cy: int) -> None:
    x, y = cx - item.width // 2, cy - item.height // 2
    alpha = item.split()[3]
    pad = 120
    shadow = Image.new("L", (item.width + 2 * pad, item.height + 2 * pad), 0)
    shadow.paste(alpha.point(lambda a: int(a * 0.55)), (pad, pad + 40))
    shadow = shadow.filter(ImageFilter.GaussianBlur(45))
    canvas.paste(Image.new("RGB", shadow.size, (30, 20, 12)), (x - pad, y - pad), shadow)
    canvas.paste(item, (x, y), item)


def build(size: tuple[int, int], duo_h: int, phone_h: int, side: int, name: str) -> None:
    w, h = size
    canvas = background(size)
    duo = device(SHOTS / "duo/01-open.png", duo_h, 0.06, 0.025, fold=True)
    left = device(SHOTS / "iphone/02-sun-in-eyes-wind.png", phone_h, 0.12, 0.03, island=True)
    right = device(SHOTS / "iphone/03-city-map.png", phone_h, 0.12, 0.03, island=True)
    place(canvas, left, w // 2 - side, h // 2)
    place(canvas, right, w // 2 + side, h // 2)
    place(canvas, duo, w // 2, h // 2)
    OUT.mkdir(parents=True, exist_ok=True)
    canvas.save(OUT / name)
    print(OUT / name, canvas.size)


build((3840, 1646), duo_h=1060, phone_h=1240, side=1330, name="product-page-header-3840x1646.png")
build((3840, 2560), duo_h=1420, phone_h=1700, side=1480, name="search-results-3840x2560.png")
