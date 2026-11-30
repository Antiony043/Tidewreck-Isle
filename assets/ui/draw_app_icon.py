"""Generate the Tidewreck Isle shortcut icon from original pixel geometry."""

from __future__ import annotations

import struct
from pathlib import Path

from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parent
PREVIEW = ROOT / "tidewreck_isle_preview.png"
BASE = 64
SIZES = (16, 24, 32, 48, 64, 128, 256)

BG = (16, 37, 44, 255)
SKY = (21, 52, 61, 255)
SEA = (22, 64, 78, 255)
SEA_LIGHT = (48, 106, 122, 255)
BORDER = (232, 199, 131, 255)
DARK = (7, 24, 29, 255)
SAND = (181, 173, 124, 255)
SAND_SHADOW = (112, 102, 73, 255)
GRASS = (87, 115, 91, 255)
GRASS_DARK = (62, 86, 70, 255)
TOWER = (208, 204, 170, 255)
LIGHT = (255, 231, 160, 255)
BUOY_RED = (216, 86, 65, 255)
BUOY_WHITE = (232, 226, 198, 255)
MOON = (232, 199, 131, 255)


def render_base() -> Image.Image:
    image = Image.new("RGBA", (BASE, BASE), (0, 0, 0, 0))
    draw = ImageDraw.Draw(image, "RGBA")
    draw.rounded_rectangle((2, 2, 61, 61), radius=10, fill=BG, outline=BORDER, width=2)
    draw.rectangle((5, 5, 58, 31), fill=SKY)
    draw.rectangle((5, 32, 58, 58), fill=SEA)

    # Moon and sparse night cloud strokes.
    draw.rectangle((47, 10, 52, 15), fill=MOON)
    draw.rectangle((46, 11, 53, 14), fill=MOON)
    draw.rectangle((11, 14, 19, 15), fill=(66, 103, 112, 255))
    draw.rectangle((14, 12, 20, 13), fill=(66, 103, 112, 255))

    # Sea bands and wave marks.
    draw.rectangle((5, 35, 58, 36), fill=SEA_LIGHT)
    for x, y, length in ((8, 45, 8), (18, 52, 12), (39, 40, 10), (39, 56, 14)):
        draw.rectangle((x, y, x + length, y), fill=SEA_LIGHT)

    # Island silhouette: beach, grass shelf and shadowed shore.
    draw.polygon(
        [(7, 43), (16, 34), (28, 32), (40, 34), (57, 43), (53, 50), (13, 50)],
        fill=SAND,
    )
    draw.polygon(
        [(15, 39), (24, 34), (38, 34), (49, 40), (42, 42), (20, 42)],
        fill=GRASS,
    )
    draw.polygon([(13, 47), (53, 47), (57, 50), (10, 50)], fill=SAND_SHADOW)
    draw.polygon([(20, 42), (42, 42), (45, 45), (18, 45)], fill=GRASS_DARK)

    # Beacon tower, lamp and restrained light cones.
    draw.polygon([(21, 22), (31, 22), (29, 18), (23, 18)], fill=DARK)
    draw.rectangle((23, 22, 29, 38), fill=TOWER)
    draw.rectangle((24, 19, 28, 22), fill=LIGHT)
    draw.rectangle((25, 25, 27, 30), fill=DARK)
    draw.rectangle((26, 13, 27, 18), fill=TOWER)
    draw.rectangle((25, 11, 28, 13), fill=LIGHT)
    draw.rectangle((21, 38, 31, 40), fill=(80, 70, 52, 255))
    draw.polygon([(28, 17), (45, 10), (42, 15), (30, 20)], fill=(232, 199, 131, 35))
    draw.polygon([(29, 21), (49, 24), (47, 29), (31, 23)], fill=(232, 199, 131, 24))

    # Red/white rescue buoy anchored beside the island.
    draw.rectangle((47, 40, 50, 44), fill=BUOY_RED)
    draw.rectangle((47, 44, 50, 47), fill=BUOY_WHITE)
    draw.rectangle((46, 47, 51, 49), fill=DARK)
    draw.rectangle((48, 37, 49, 40), fill=DARK)
    draw.rectangle((45, 39, 52, 40), fill=BUOY_RED)

    # Foam at the foreground edge.
    draw.rectangle((7, 52, 18, 52), fill=(123, 166, 168, 255))
    draw.rectangle((47, 51, 56, 51), fill=(123, 166, 168, 255))
    return image


def png_bytes(image: Image.Image) -> bytes:
    from io import BytesIO

    buffer = BytesIO()
    image.save(buffer, format="PNG", optimize=True)
    return buffer.getvalue()


def write_ico(path: Path, images: list[Image.Image]) -> None:
    header = struct.pack("<HHH", 0, 1, len(images))
    payloads = [png_bytes(image) for image in images]
    offset = 6 + 16 * len(images)
    entries = []
    for image, payload in zip(images, payloads, strict=True):
        width = 0 if image.width == 256 else image.width
        height = 0 if image.height == 256 else image.height
        entries.append(
            struct.pack(
                "<BBBBHHII",
                width,
                height,
                0,
                0,
                1,
                32,
                len(payload),
                offset,
            )
        )
        offset += len(payload)
    path.write_bytes(header + b"".join(entries) + b"".join(payloads))


def main() -> None:
    base = render_base()
    images = [base.resize((size, size), Image.Resampling.NEAREST) for size in SIZES]
    PREVIEW.parent.mkdir(parents=True, exist_ok=True)
    images[-1].save(PREVIEW)
    write_ico(ROOT / "tidewreck_isle.ico", images)
    print(f"Wrote {ROOT / 'tidewreck_isle.ico'} and {PREVIEW}")


if __name__ == "__main__":
    main()