"""Original top-down thermal facilities; standard-library integer pixel source."""

import argparse
from pathlib import Path

from draw_camp import (
    Canvas, FIBER_DARK, INK, ROPE, SHADOW, WOOD, WOOD_DARK, WOOD_EDGE, WOOD_LIGHT,
)

STONE = "#818773"
STONE_LIGHT = "#b0b19a"
STONE_DARK = "#56614f"
CLAY = "#927a59"
CLAY_LIGHT = "#b19b70"
IRON = "#69776c"
IRON_LIGHT = "#9ca493"
IRON_DARK = "#404e45"
COPPER = "#b18a57"
COPPER_LIGHT = "#d0ae75"
EMBER = "#bd693c"
HOT = "#e6ab57"
SMOKE = "#a7ab94"


def stone(c: Canvas, x: int, y: int, w: int, h: int) -> None:
    c.poly([(x + 1, y), (x + w - 2, y), (x + w, y + 2),
            (x + w - 1, y + h), (x + 1, y + h), (x, y + 2)], STONE_DARK)
    c.rect(x + 1, y, w - 2, h - 1, STONE)
    c.rect(x + 2, y, max(1, w - 4), 1, STONE_LIGHT)


def smoke(c: Canvas, x: int, y: int) -> None:
    # Detached stepped wisps, not a solid roof or an always-burning chimney.
    c.poly([(x, y + 6), (x + 2, y + 5), (x + 1, y + 3),
            (x + 3, y + 2), (x + 5, y + 3), (x + 4, y + 5),
            (x + 5, y + 7), (x + 2, y + 8)], SMOKE)
    c.rect(x + 2, y, 3, 1, "#c1c2a9")


def covered_tray(c: Canvas, x: int, y: int, metal: bool = False) -> None:
    # An opaque cover signifies existing output; contents/quantity stay in the UI.
    dark, base, light = (IRON_DARK, IRON, IRON_LIGHT) if metal else (
        WOOD_DARK, WOOD, WOOD_LIGHT,
    )
    c.rect(x + 1, y + 3, 9, 5, INK)
    c.rect(x, y + 2, 10, 5, dark)
    c.poly([(x + 1, y), (x + 8, y), (x + 10, y + 2),
            (x + 8, y + 5), (x + 1, y + 5), (x, y + 2)], base)
    c.line(x + 1, y + 1, x + 7, y + 1, light)
    c.rect(x + 3, y + 2, 3, 1, dark)
    c.rect(x + 4, y + 1, 1, 1, light)
    if not metal:
        c.rect(x + 2, y + 2, 1, 3, ROPE)
        c.rect(x + 7, y + 2, 1, 3, ROPE)


def kiln(working: bool, ready: bool) -> Canvas:
    c = Canvas(40, 40)
    # Low stone-and-clay dome, seen down onto its circular crown. The south
    # door has only a narrow thickness; this is not a front-elevation furnace.
    c.poly([(9, 10), (16, 6), (23, 6), (30, 10), (33, 17),
            (32, 25), (27, 30), (12, 31), (6, 25), (5, 17)], SHADOW)
    for args in [(9, 9, 7, 4), (17, 6, 7, 5), (25, 9, 6, 5),
                 (29, 15, 5, 6), (27, 22, 6, 5), (8, 24, 6, 5),
                 (4, 16, 5, 6), (6, 11, 5, 5)]:
        stone(c, *args)
    c.poly([(12, 10), (19, 8), (26, 11), (29, 16),
            (28, 23), (24, 27), (13, 27), (9, 22), (9, 15)], "#6b674e")
    c.poly([(13, 10), (20, 9), (25, 12), (27, 16),
            (26, 23), (22, 26), (13, 25), (10, 20), (10, 15)], CLAY)
    c.poly([(13, 11), (19, 10), (24, 12), (26, 16),
            (22, 15), (18, 13), (12, 16)], CLAY_LIGHT)
    c.line(12, 17, 13, 20, "#7a694f")
    c.line(13, 20, 16, 20, "#7a694f")
    c.rect(23, 17, 2, 1, "#a18a63")
    c.rect(21, 22, 3, 1, "#a18a63")
    c.rect(16, 25, 8, 5, INK)
    c.rect(17, 25, 6, 2, IRON_DARK)
    c.rect(18, 26, 4, 1, "#292f29")
    c.rect(16, 30, 8, 2, STONE_DARK)
    c.rect(17, 30, 6, 1, STONE)
    # A short lidded top vent, using the scrap already in the building recipe.
    c.rect(17, 14, 5, 5, IRON_DARK)
    c.rect(17, 13, 5, 4, IRON)
    c.rect(18, 13, 3, 1, IRON_LIGHT)
    c.rect(18, 15, 3, 1, INK)
    if working:
        c.rect(17, 27, 6, 2, EMBER)
        c.rect(19, 27, 2, 1, HOT)
        c.rect(18, 16, 3, 1, EMBER)
        smoke(c, 19, 3)
    if ready:
        covered_tray(c, 25, 29, metal=True)
    else:
        # Empty receiving recess is a different silhouette from the covered load.
        c.rect(27, 32, 7, 2, IRON_DARK)
        c.rect(28, 32, 5, 1, INK)
    return c


def distiller(working: bool, ready: bool) -> Canvas:
    c = Canvas(48, 32)
    # Salvaged boiler, stone hearth and wound copper condenser; no electrical
    # motor, modern instrument panel, glass or extra crafting materials.
    for args in [(6, 12, 5, 4), (11, 10, 7, 4), (18, 13, 5, 4),
                 (7, 20, 5, 4), (12, 22, 6, 4), (18, 20, 5, 4)]:
        stone(c, *args)
    c.rect(11, 20, 8, 4, INK)
    c.rect(12, 21, 6, 1, "#554d39")
    if working:
        c.rect(12, 20, 6, 3, EMBER)
        c.rect(14, 20, 3, 1, HOT)
    c.poly([(10, 11), (14, 8), (18, 9), (21, 12), (21, 18),
            (18, 22), (11, 21), (8, 17), (8, 13)], IRON_DARK)
    c.poly([(10, 10), (14, 8), (18, 9), (20, 12), (20, 17),
            (17, 20), (11, 19), (9, 16), (9, 12)], IRON)
    c.line(10, 11, 14, 9, IRON_LIGHT)
    c.line(14, 9, 18, 10, IRON_LIGHT)
    c.line(11, 18, 17, 19, "#7e8a79")
    c.rect(12, 12, 6, 4, IRON_DARK)
    c.rect(12, 11, 6, 3, "#899583")
    c.rect(14, 11, 2, 1, IRON_LIGHT)
    c.line(19, 13, 24, 13, COPPER)
    c.line(20, 12, 24, 12, COPPER_LIGHT)
    c.rect(25, 12, 11, 12, SHADOW)
    c.rect(26, 11, 9, 11, IRON_DARK)
    c.rect(27, 11, 7, 9, "#536e63")
    # Visible coil atop an open cooling jacket, short highlighted return bends.
    for y in (12, 15, 18):
        c.line(25, y, 34, y, COPPER)
        c.line(27, y, 32, y, COPPER_LIGHT)
    c.line(25, 12, 25, 15, COPPER)
    c.line(34, 15, 34, 18, COPPER)
    c.line(25, 18, 25, 21, COPPER)
    c.line(25, 21, 38, 21, COPPER)
    c.rect(37, 21, 2, 2, COPPER_LIGHT)
    # Small receiver is dark and visibly empty until actual output_l > 0.
    c.poly([(38, 18), (42, 18), (45, 21), (44, 26),
            (39, 27), (36, 24), (36, 21)], IRON_DARK)
    c.poly([(38, 18), (42, 18), (44, 21), (43, 24),
            (39, 25), (37, 23), (37, 21)], IRON)
    c.rect(38, 20, 5, 3, "#293e37")
    c.line(38, 19, 42, 19, IRON_LIGHT)
    if ready:
        c.rect(38, 21, 5, 2, "#668e82")
        c.rect(39, 21, 3, 1, "#b1c0a6")
    if working:
        smoke(c, 15, 0)
    return c


def smoker(working: bool, ready: bool) -> Canvas:
    c = Canvas(48, 32)
    # Four rough poles and lashings around a broad horizontal smoking hood.
    c.rect(6, 10, 27, 16, SHADOW)
    for args in [(8, 11, 5, 4), (26, 11, 5, 4),
                 (8, 22, 5, 4), (26, 22, 5, 4)]:
        stone(c, *args)
    c.rect(12, 17, 15, 7, INK)
    c.line(14, 21, 23, 23, WOOD_DARK)
    c.line(25, 20, 17, 23, WOOD)
    if working:
        c.rect(16, 21, 7, 2, EMBER)
        c.rect(18, 21, 3, 1, HOT)
    for x, y in [(7, 7), (29, 7), (7, 22), (29, 22)]:
        c.rect(x, y, 3, 5, WOOD_DARK)
        c.rect(x, y, 2, 4, WOOD)
        c.rect(x, y, 1, 3, WOOD_LIGHT)
    c.rect(8, 7, 23, 2, WOOD_DARK)
    c.rect(8, 7, 23, 1, WOOD_LIGHT)
    c.rect(8, 23, 23, 2, WOOD_DARK)
    c.rect(8, 23, 23, 1, WOOD_LIGHT)
    # Removable slatted smoking hood hides whether the real batch is meat/fish.
    c.poly([(10, 9), (27, 9), (29, 11), (29, 18),
            (26, 20), (10, 19), (9, 17), (9, 11)], WOOD_DARK)
    c.rect(11, 9, 16, 10, WOOD)
    for y in range(10, 19, 3):
        c.rect(11, y, 16, 1, WOOD_LIGHT)
        c.rect(12, y + 1, 14, 1, "#4b4f3b")
    c.rect(13, 9, 1, 10, FIBER_DARK)
    c.rect(24, 9, 1, 10, FIBER_DARK)
    c.rect(16, 12, 6, 1, WOOD_DARK)
    c.rect(17, 11, 4, 1, WOOD_EDGE)
    for x, y in [(7, 8), (29, 8), (7, 23), (29, 23)]:
        c.rect(x, y, 3, 1, ROPE)
        c.rect(x + 1, y - 1, 1, 3, ROPE)
    if working:
        smoke(c, 20, 0)
        c.rect(15, 17, 3, 1, SMOKE)
    if ready:
        covered_tray(c, 34, 19)
    else:
        # Empty shallow tray, not an unearned permanent fish.
        c.rect(35, 23, 8, 2, WOOD_DARK)
        c.rect(36, 23, 6, 1, INK)
    return c


def sheets() -> dict[str, Canvas]:
    result = {}
    for name, draw, width, height in [
        ("kiln", kiln, 40, 40), ("distiller", distiller, 48, 32),
        ("smoker", smoker, 48, 32),
    ]:
        sheet = Canvas(width * 4, height)
        for index, (working, ready) in enumerate([
            (False, False), (True, False), (True, True), (False, True),
        ]):
            sheet.paste(draw(working, ready), index * width)
        result[name] = sheet
    return result


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output-dir", type=Path, default=Path(__file__).parent)
    args = parser.parse_args()
    args.output_dir.mkdir(parents=True, exist_ok=True)
    for name, canvas in sheets().items():
        canvas.save(args.output_dir / f"{name}.svg")


if __name__ == "__main__":
    main()
