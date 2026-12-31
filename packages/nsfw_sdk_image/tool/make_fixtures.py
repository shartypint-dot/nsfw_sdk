"""Makes harmless test images and what Python produces from them.

Run from packages/nsfw_sdk_image: python3 tool/make_fixtures.py
"""
import io
import json
import pathlib
import random

from PIL import Image, ImageDraw, ImageOps

OUT = pathlib.Path("test/fixtures")
random.seed(7)


def scene(w, h):
    """Gradients, shapes and fine lines."""
    r = Image.linear_gradient("L").resize((w, h))
    g = r.transpose(Image.Transpose.ROTATE_180)
    b = Image.radial_gradient("L").resize((w, h))
    image = Image.merge("RGB", (r, g, b))
    draw = ImageDraw.Draw(image)
    for _ in range(40):
        x, y = random.randrange(w), random.randrange(h)
        box = (x, y, x + random.randrange(1, w // 2 + 2), y + random.randrange(1, h // 2 + 2))
        color = tuple(random.randrange(256) for _ in range(3))
        draw.ellipse(box, fill=color) if _ % 2 else draw.line(box, fill=color, width=1)
    return image


def expected(data):
    image = ImageOps.exif_transpose(Image.open(io.BytesIO(data))).convert("RGB")
    return image.resize((384, 384), Image.Resampling.BILINEAR)


cases = []


def add(name, data, lossy):
    (OUT / name).write_bytes(data)
    expected(data).save(OUT / f"{name}.expected.png", optimize=True)
    cases.append({"file": name, "lossy": lossy})


def encode(image, fmt, **options):
    buffer = io.BytesIO()
    image.save(buffer, fmt, **options)
    return buffer.getvalue()


for name, size in {
    "large": (640, 480), "tall": (90, 400), "small": (50, 37),
    "exact": (384, 384), "portrait": (480, 640), "wide": (400, 90), "one_side": (384, 501), "dot": (1, 1),
}.items():
    add(f"{name}.png", encode(scene(*size), "PNG", optimize=True), False)

add("photo_444.jpg", encode(scene(500, 375), "JPEG", quality=92, subsampling=0), True)
add("photo_420.jpg", encode(scene(500, 375), "JPEG", quality=80, subsampling=2), True)
add("gray.jpg", encode(scene(300, 200).convert("L"), "JPEG", quality=90), True)
add("lossless.webp", encode(scene(320, 240), "WEBP", lossless=True), False)
add("plain.bmp", encode(scene(120, 90), "BMP"), False)

# The same upright picture, stored in each of the eight EXIF orientations.
upright = scene(96, 64)
for orientation in range(1, 9):
    exif = Image.Exif()
    exif[0x0112] = orientation
    add(f"orient{orientation}.jpg",
        encode(upright, "JPEG", quality=95, subsampling=0, exif=exif), True)

(OUT / "cases.json").write_text(json.dumps(cases, indent=1))

# Extra inputs for behaviour tests.
clear = Image.new("RGBA", (8, 8), (255, 0, 0, 0))
(OUT / "transparent.png").write_bytes(encode(clear, "PNG"))
frames = [Image.new("RGB", (40, 40), (i * 12, 0, 0)) for i in range(20)]
(OUT / "animated.gif").write_bytes(
    encode(frames[0], "GIF", save_all=True, append_images=frames[1:], duration=50))
for fmt in ("PNG", "WEBP"):
    options = {"lossless": True} if fmt == "WEBP" else {}
    (OUT / f"animated.{fmt.lower()}").write_bytes(
        encode(frames[0], fmt, save_all=True, append_images=frames[1:4], duration=50, **options))
