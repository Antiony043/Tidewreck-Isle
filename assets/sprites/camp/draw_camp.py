"""Original camp pixel art, rebuilt with Python's standard library only."""

import argparse
from pathlib import Path


# Shared with the island's driftwood, field kit and fixed wooden interiors.
INK = "#293d37"
SHADOW = "#3d4b3d"
WOOD_DARK = "#584f39"
WOOD = "#80694b"
WOOD_LIGHT = "#a28c61"
WOOD_EDGE = "#c0aa77"
FIBER_DARK = "#68704b"
FIBER = "#929363"
ROPE = "#b9b28b"


class Canvas:
    """An integer raster, written as flat SVG runs without antialiased edges."""

    def __init__(self, width: int, height: int) -> None:
        self.width = width
        self.height = height
        self.pixels: dict[tuple[int, int], str] = {}

    def rect(self, x: int, y: int, width: int, height: int, color: str) -> None:
        for py in range(max(0, y), min(self.height, y + height)):
            for px in range(max(0, x), min(self.width, x + width)):
                self.pixels[px, py] = color

    def line(self, x1: int, y1: int, x2: int, y2: int, color: str) -> None:
        steps = max(abs(x2 - x1), abs(y2 - y1), 1)
        for step in range(steps + 1):
            self.rect(
                round(x1 + (x2 - x1) * step / steps),
                round(y1 + (y2 - y1) * step / steps), 1, 1, color,
            )

    def poly(self, points: list[tuple[int, int]], color: str) -> None:
        for y in range(max(0, min(p[1] for p in points)),
                       min(self.height, max(p[1] for p in points) + 1)):
            cuts = []
            for (x1, y1), (x2, y2) in zip(points, points[1:] + points[:1]):
                if (y1 <= y < y2) or (y2 <= y < y1):
                    cuts.append(x1 + (y - y1) * (x2 - x1) / (y2 - y1))
            cuts.sort()
            for start, end in zip(cuts[::2], cuts[1::2]):
                self.rect(round(start), y, round(end) - round(start) + 1, 1, color)

    def paste(self, other: "Canvas", x: int = 0, y: int = 0) -> None:
        for (px, py), color in other.pixels.items():
            self.rect(px + x, py + y, 1, 1, color)

    def save(self, destination: Path) -> None:
        runs: dict[str, list[str]] = {}
        for y in range(self.height):
            x = 0
            while x < self.width:
                color = self.pixels.get((x, y))
                end = x + 1
                while end < self.width and self.pixels.get((end, y)) == color:
                    end += 1
                if color:
                    runs.setdefault(color, []).append(f"M{x} {y}h{end - x}v1H{x}z")
                x = end
        parts = [f'<svg xmlns="http://www.w3.org/2000/svg" width="{self.width}" '
                 f'height="{self.height}" shape-rendering="crispEdges">']
        parts.extend(f'<path fill="{color}" d="{"".join(paths)}"/>'
                     for color, paths in runs.items())
        destination.write_text("\n".join(parts) + "\n</svg>\n", encoding="utf-8", newline="\n")


def firepit(lit: bool) -> Canvas:
    c = Canvas(32, 32)
    # An oval stone ring sits on the same cell center in both states.
    c.poly([(8, 16), (12, 13), (20, 13), (25, 17), (25, 21),
            (21, 25), (11, 25), (7, 21), (7, 18)], SHADOW)
    c.poly([(11, 15), (19, 14), (23, 17), (23, 21),
            (19, 23), (12, 23), (9, 20), (9, 17)], "#514838")
    c.poly([(12, 16), (19, 16), (22, 18), (20, 21), (11, 21),
            (10, 18)], "#383d32")
    # Two split, charred pieces of wood; cross-grain is deliberately not a plank.
    c.poly([(10, 17), (12, 16), (21, 20), (21, 22), (19, 22), (10, 18)], "#6e5438")
    c.line(12, 17, 19, 20, "#ab8955")
    c.rect(18, 20, 3, 1, "#302f2a")
    c.poly([(20, 16), (22, 17), (13, 22), (11, 21)], "#7a6040")
    c.line(20, 17, 13, 21, "#b29b69")
    c.rect(12, 20, 2, 1, "#33372d")
    c.rect(16, 18, 2, 2, "#30372e")
    # Individually shaped beach stones, with consistent northwest light.
    stones = [(10, 14, 4, 3, 0), (16, 13, 4, 3, 1),
              (21, 15, 4, 3, 2), (23, 19, 3, 3, 0),
              (19, 22, 4, 3, 2), (13, 23, 4, 3, 0),
              (8, 21, 4, 3, 1), (6, 17, 4, 3, 2)]
    for x, y, w, h, variant in stones:
        base = ["#858a76", "#757d6d", "#92947e"][variant]
        c.rect(x, y + 1, w, h - 1, "#505c4d")
        c.rect(x + 1, y, w - 1, h - 1, base)
        c.rect(x + 1, y, max(1, w - 2), 1, "#b8b69b")
        if variant == 1:
            c.rect(x + w - 1, y + 1, 1, 1, "#616b58")
    if lit:
        # This is the existing burning flag, never a perpetual pot or bonus fuel.
        c.poly([(11, 19), (11, 15), (13, 12), (14, 7), (16, 11),
                (18, 5), (19, 10), (21, 13), (21, 17), (19, 21),
                (15, 22)], "#b76036")
        c.poly([(12, 18), (13, 14), (15, 12), (15, 9), (17, 14),
                (19, 10), (19, 15), (20, 16), (18, 20), (15, 21)], "#dc8f41")
        c.poly([(14, 18), (15, 15), (16, 17), (18, 14),
                (18, 19), (16, 21), (14, 20)], "#eed18a")
        c.rect(17, 19, 1, 1, "#f5e3aa")
        c.rect(11, 20, 2, 1, "#bc6337")
        c.rect(20, 20, 1, 1, "#b55b32")
    else:
        c.rect(13, 18, 2, 1, "#a09d84")
        c.rect(17, 21, 2, 1, "#777f69")
    return c


def lean_to_floor() -> Canvas:
    c = Canvas(32, 32)
    # A permeable lash-bound pole base rather than an opaque room or new walls.
    c.rect(2, 2, 28, 28, SHADOW)
    c.rect(3, 3, 26, 26, "#6b7150")
    for y in range(4, 29, 3):
        c.rect(4, y, 24, 2, "#858058" if y % 2 else "#7a7851")
        c.rect(5 + y % 3, y, 7, 1, "#a19b68")
        c.rect(22, y + 1, 4, 1, "#555e42")
    # Rough poles and exposed bindings stay visible when the roof fades.
    for x in (1, 29):
        c.rect(x, 2, 2, 28, WOOD_DARK)
        c.rect(x, 3, 1, 25, WOOD_LIGHT)
    c.rect(2, 1, 28, 2, WOOD_DARK)
    c.rect(3, 1, 25, 1, WOOD_LIGHT)
    c.rect(2, 29, 28, 2, WOOD_DARK)
    c.rect(3, 29, 25, 1, WOOD_LIGHT)
    # South-left entrance remains visually open; the right-hand sleeping mat
    # lies across the pre-existing (1,1) local cell, without relocating it.
    c.rect(16, 6, 12, 22, "#4e583e")
    c.rect(17, 6, 10, 21, "#b2a374")
    c.rect(18, 7, 8, 19, "#a29465")
    for y in range(13, 26, 2):
        c.rect(18, y, 8, 1, "#c0b27f")
        for x in range(19 + y % 3, 26, 3):
            c.rect(x, y - 1, 1, 2, "#938861")
    c.rect(18, 7, 8, 5, "#c4b991")
    c.rect(19, 7, 6, 1, "#d1c59b")
    c.rect(18, 11, 8, 1, "#8f8963")
    c.rect(18, 25, 8, 1, "#d0bd87")
    for x, y in [(2, 2), (28, 2), (2, 28), (28, 28)]:
        c.rect(x, y, 2, 2, ROPE)
        c.rect(x, y + 1, 1, 1, "#8a8a64")
    # A few flat fibers at the open entry, never a container/tool prop.
    c.rect(6, 24, 5, 1, "#bdaf7b")
    c.rect(9, 21, 3, 1, "#a29d6b")
    return c


def lean_to_roof() -> Canvas:
    c = Canvas(32, 32)
    # Complete independent canopy layer. No alpha, collision or cover logic.
    for x in (2, 28):
        c.rect(x, 3, 2, 27, INK)
        c.rect(x, 4, 2, 25, WOOD)
        c.rect(x, 5, 1, 23, WOOD_LIGHT)
        c.rect(x, 25, 2, 2, ROPE)
    c.poly([(4, 2), (26, 2), (31, 18), (30, 22),
            (1, 22), (1, 18)], WOOD_DARK)
    c.poly([(5, 3), (25, 3), (29, 19), (2, 19)], FIBER_DARK)
    # Overlapping bundles form the sloping woven plane; strands are clipped
    # to that actual plane, keeping the open southern face unpainted.
    surface = Canvas(32, 32)
    surface.poly([(5, 3), (25, 3), (29, 19), (2, 19)], FIBER)
    shades = ["#aba775", "#999b68", "#838c5a"]
    lights = ["#c1b984", "#b0ab76", "#9ba16c"]
    darks = ["#8a8c5c", "#757f51", "#66754c"]
    for (x, y) in tuple(surface.pixels):
        # Staggered leaf bundles overlap in three uneven courses. Each
        # bundle has a separate rib and a dark split at its tapered end.
        course = (y - 3) // 6
        strand = (x + course * 3 + (y - 3) // 3) % 5
        surface.pixels[x, y] = shades[course]
        if (y - 3) % 6 == 5 and strand < 3:
            surface.pixels[x, y] = darks[course]
        elif strand == 0:
            surface.pixels[x, y] = lights[course]
        elif strand == 4:
            surface.pixels[x, y] = darks[course]
        elif (x + y * 3) % 19 == 0:
            surface.pixels[x, y] = lights[course]
    c.paste(surface)
    c.poly([(24, 3), (26, 3), (30, 19), (27, 19)], "#66754c")
    c.line(5, 4, 2, 18, "#bec08a")
    c.line(26, 5, 30, 19, "#4e6041")
    # A high back beam, a thick eave with an unlit underside and exposed
    # front posts/diagonal braces give the lean-to volume above its floor.
    c.rect(3, 1, 25, 3, WOOD_DARK)
    c.rect(4, 1, 22, 1, WOOD_EDGE)
    c.rect(4, 3, 23, 2, WOOD_DARK)
    c.rect(5, 3, 20, 1, WOOD_LIGHT)
    c.rect(1, 20, 30, 3, WOOD_DARK)
    c.rect(2, 20, 27, 1, WOOD_LIGHT)
    c.rect(3, 22, 25, 1, "#434d36")
    c.line(3, 26, 8, 21, WOOD_DARK)
    c.line(3, 25, 7, 21, WOOD_LIGHT)
    c.line(28, 26, 23, 21, WOOD_DARK)
    c.line(28, 25, 24, 21, WOOD_LIGHT)
    for x in (5, 14, 24):
        c.rect(x, 3, 1, 2, ROPE)
        c.rect(x, 19, 1, 3, ROPE)
    for x in (3, 9, 19, 27):
        c.rect(x, 18, 2, 2, "#9ba16c")
        c.rect(x, 19, 1, 1, "#7a8557")
    return c


def chest(opened: bool) -> Canvas:
    c = Canvas(24, 24)
    c.rect(3, 20, 19, 2, SHADOW)
    # The base and its contact edge do not move between the two lid states.
    c.rect(2, 12, 20, 9, INK)
    c.rect(3, 13, 18, 7, WOOD)
    c.rect(3, 14, 17, 1, WOOD_LIGHT)
    c.rect(3, 17, 18, 1, WOOD_DARK)
    c.rect(4, 18, 15, 1, "#947951")
    c.rect(4, 20, 3, 1, WOOD_DARK)
    c.rect(17, 20, 3, 1, WOOD_DARK)
    c.rect(4, 15, 4, 1, "#65583e")
    c.rect(14, 19, 4, 1, "#b29360")
    if opened:
        c.poly([(3, 2), (20, 2), (22, 10), (20, 12), (3, 12), (1, 10)], INK)
        c.poly([(4, 3), (19, 3), (20, 9), (3, 9)], WOOD)
        c.rect(4, 3, 15, 1, WOOD_EDGE)
        c.rect(4, 5, 15, 1, "#6b593e")
        c.rect(4, 8, 15, 1, WOOD_DARK)
        c.rect(5, 4, 4, 1, WOOD_LIGHT)
        c.rect(13, 6, 5, 1, WOOD_LIGHT)
        c.rect(6, 3, 2, 7, "#929580")
        c.rect(17, 3, 2, 7, "#929580")
        c.rect(6, 3, 1, 6, ROPE)
        c.rect(17, 3, 1, 6, ROPE)
        # The empty, shadowed interior says only 'open', never 'contains loot'.
        c.rect(3, 10, 18, 6, WOOD_DARK)
        c.rect(4, 11, 16, 4, "#303b30")
        c.rect(5, 13, 14, 2, "#484c37")
        c.rect(3, 15, 18, 1, WOOD_EDGE)
        c.rect(4, 10, 16, 1, "#b49b6a")
    else:
        c.poly([(4, 6), (19, 6), (22, 10), (22, 15),
                (2, 15), (2, 10)], INK)
        c.poly([(4, 7), (19, 7), (21, 10), (21, 13), (3, 13), (3, 10)], WOOD_LIGHT)
        c.rect(5, 7, 13, 1, WOOD_EDGE)
        c.rect(3, 10, 18, 1, WOOD)
        c.rect(4, 12, 16, 1, "#b59a68")
        c.rect(3, 14, 18, 1, WOOD_DARK)
        c.rect(9, 8, 5, 1, "#8b7653")
        c.rect(11, 11, 4, 1, "#756344")
        for x in (6, 17):
            c.rect(x, 7, 2, 7, "#8b917b")
            c.rect(x, 8, 1, 5, ROPE)
    for x in (6, 17):
        c.rect(x, 16, 2, 4, "#868b72")
        c.rect(x, 16, 1, 3, ROPE)
    # A wooden toggle and knotted fiber follow the six-wood/one-rope recipe.
    c.rect(10, 15, 4, 2, WOOD_DARK)
    c.rect(11, 14, 2, 3, ROPE)
    c.rect(10, 15, 4, 1, WOOD_EDGE)
    return c


def artworks() -> dict[str, Canvas]:
    fire_atlas = Canvas(64, 32)
    fire_atlas.paste(firepit(False))
    fire_atlas.paste(firepit(True), 32)
    chest_atlas = Canvas(48, 24)
    chest_atlas.paste(chest(False))
    chest_atlas.paste(chest(True), 24)
    return {
        "firepit.svg": fire_atlas,
        "lean_to_floor.svg": lean_to_floor(),
        "lean_to_roof.svg": lean_to_roof(),
        "camp_chest.svg": chest_atlas,
    }


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output-dir", type=Path, default=Path(__file__).parent)
    args = parser.parse_args()
    args.output_dir.mkdir(parents=True, exist_ok=True)
    for name, canvas in artworks().items():
        canvas.save(args.output_dir / name)
        print(f"{name}: {canvas.width}x{canvas.height}")


if __name__ == "__main__":
    main()
