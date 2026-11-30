"""Island camp lights and barricade, built from integer pixel shapes."""

import argparse
from pathlib import Path

from draw_camp import Canvas, INK, ROPE, SHADOW, WOOD, WOOD_DARK, WOOD_EDGE, WOOD_LIGHT


METAL_DARK = "#46534c"
METAL = "#718077"
METAL_EDGE = "#a7ae9a"
COAL = "#343d36"
EMBER = "#bc633a"
FIRE = "#e6a34d"
LIGHT = "#ffe6a0"


def lamp_post(lit: bool) -> Canvas:
    c = Canvas(32, 32)
    # Uneven driftwood foot and upright, with a short fork over the cage.
    c.poly([(5, 24), (13, 20), (22, 22), (23, 24), (15, 25), (9, 27), (4, 26)], SHADOW)
    c.poly([(7, 24), (11, 18), (16, 18), (18, 25), (14, 25), (12, 21), (10, 25)], WOOD_DARK)
    c.line(7, 25, 12, 19, WOOD_LIGHT)
    c.rect(11, 6, 5, 17, INK)
    c.poly([(11, 7), (13, 5), (15, 6), (14, 22), (11, 23)], WOOD)
    c.line(12, 7, 11, 20, WOOD_LIGHT)
    c.poly([(12, 4), (22, 4), (24, 6), (23, 8), (13, 8), (10, 7)], WOOD_DARK)
    c.line(12, 5, 21, 4, WOOD_EDGE)
    c.line(13, 12, 18, 7, WOOD_LIGHT)
    c.rect(12, 7, 3, 1, "#c09163")
    # Copper bail, folded metal cap and a charcoal basket with open sides.
    c.line(20, 8, 22, 6, "#c9976c")
    c.line(22, 6, 24, 9, "#a07458")
    c.poly([(19, 9), (23, 8), (26, 10), (26, 12), (18, 12), (17, 11)], METAL)
    c.line(19, 9, 23, 9, METAL_EDGE)
    c.rect(18, 12, 8, 8, METAL_DARK)
    c.rect(19, 12, 6, 6, COAL)
    if lit:
        c.poly([(19, 18), (19, 15), (20, 14), (20, 12), (23, 14),
                (24, 12), (25, 15), (24, 18)], FIRE)
        c.rect(21, 15, 2, 3, LIGHT)
        c.rect(20, 18, 4, 1, EMBER)
    else:
        c.rect(19, 16, 2, 2, "#697166")
        c.rect(22, 15, 2, 2, "#515c54")
    c.rect(21, 12, 1, 3, METAL)
    c.rect(25, 12, 1, 6, INK)
    c.rect(18, 19, 8, 2, INK)
    c.rect(19, 19, 6, 1, METAL)
    return c


def signal_brazier(lit: bool) -> Canvas:
    c = Canvas(40, 40)
    # Three short feet sit on separate island stones. Handles extend beyond the basin.
    for x, y in [(7, 25), (28, 25), (18, 29)]:
        c.poly([(x, y + 2), (x + 2, y), (x + 6, y), (x + 8, y + 3),
                (x + 6, y + 5), (x, y + 4)], SHADOW)
        c.poly([(x + 1, y + 2), (x + 3, y), (x + 6, y + 1),
                (x + 6, y + 3), (x + 1, y + 3)], "#828875")
        c.rect(x + 2, y + 1, 3, 1, "#adb09a")
    c.line(13, 24, 11, 28, METAL_DARK)
    c.line(27, 23, 30, 27, METAL_DARK)
    c.rect(19, 25, 4, 7, INK)
    c.rect(19, 26, 2, 5, METAL)
    for x in (3, 32):
        c.rect(x, 16, 5, 5, INK)
        c.rect(x + 1, 16, 3, 1, METAL_EDGE)
        c.rect(x + 1, 18, 3, 1, WOOD)
    c.poly([(8, 13), (12, 10), (24, 9), (30, 12), (34, 16),
            (33, 22), (29, 26), (22, 29), (12, 28), (7, 24), (5, 18)], INK)
    c.poly([(7, 17), (12, 13), (28, 12), (33, 16), (31, 22),
            (26, 26), (14, 27), (8, 23)], METAL)
    c.poly([(8, 15), (13, 11), (23, 10), (29, 12), (32, 16), (30, 20),
            (24, 23), (14, 23), (8, 20)], METAL_DARK)
    c.poly([(9, 16), (13, 12), (24, 11), (29, 14), (30, 17), (27, 20),
            (22, 22), (15, 22), (9, 19)], COAL)
    c.line(8, 15, 13, 11, METAL_EDGE)
    c.line(13, 11, 23, 10, METAL_EDGE)
    for x, y in [(9, 21), (14, 24), (21, 25), (27, 23)]:
        c.rect(x, y, 2, 2, INK)
    # Blackened splits are part of the basin art; fuel counts stay in the workshop.
    c.line(13, 15, 25, 20, WOOD_DARK)
    c.line(13, 14, 25, 19, "#938269")
    c.line(14, 20, 24, 13, WOOD_DARK)
    c.line(14, 19, 23, 13, "#7d755c")
    if lit:
        # A crown of coals and curling tongues is visible from above in all four facings.
        c.poly([(9, 17), (7, 12), (13, 14), (14, 10), (12, 7), (18, 9),
                (20, 12), (24, 7), (27, 6), (26, 13), (30, 12), (32, 10),
                (30, 17), (27, 20), (28, 22), (24, 23), (20, 21), (16, 23),
                (13, 20), (9, 21)], EMBER)
        c.poly([(10, 15), (14, 16), (15, 11), (14, 9), (18, 12),
                (19, 15), (23, 12), (25, 9), (24, 15), (29, 13),
                (28, 17), (25, 20), (22, 19), (18, 21), (15, 19),
                (12, 20)], FIRE)
        c.poly([(13, 16), (16, 17), (17, 13), (20, 16), (23, 14),
                (22, 17), (26, 16), (24, 19), (20, 18), (17, 20)], LIGHT)
        c.rect(9, 9, 2, 1, FIRE)
        c.rect(21, 7, 1, 1, LIGHT)
    return c


def barricade() -> Canvas:
    c = Canvas(40, 28)
    # A group of oblique forked spars around a horizontal spine.
    for x, y in [(4, 4), (16, 3), (27, 5)]:
        c.poly([(x, y), (x + 4, y + 2), (x + 11, 17), (x + 11, 21),
                (x + 8, 20), (x + 1, y + 5)], INK)
        c.poly([(x + 1, y + 1), (x + 4, y + 3), (x + 10, 18),
                (x + 9, 19), (x + 2, y + 5)], WOOD)
        c.line(x + 1, y + 1, x + 3, y + 5, WOOD_EDGE)
    c.poly([(2, 12), (33, 10), (36, 11), (36, 15), (5, 18), (2, 16)], WOOD_DARK)
    c.line(3, 12, 33, 10, WOOD_LIGHT)
    c.line(4, 15, 34, 12, WOOD)
    for x, y in [(5, 22), (18, 24), (28, 22)]:
        c.poly([(x - 1, y), (x + 1, y - 5), (x + 8, 6), (x + 11, 4),
                (x + 10, 9), (x + 3, y - 1)], INK)
        c.poly([(x, y - 1), (x + 2, y - 6), (x + 9, 7), (x + 8, 10),
                (x + 3, y - 2)], WOOD_LIGHT)
        c.line(x + 8, 8, x + 10, 5, WOOD_EDGE)
        c.line(x + 1, y - 2, x + 3, y - 3, WOOD_DARK)
    for x, y in [(9, 14), (21, 14), (31, 12)]:
        c.line(x - 2, y - 2, x + 1, y + 1, ROPE)
        c.line(x, y - 3, x + 3, y, ROPE)
    c.rect(4, 13, 2, 3, METAL)
    c.rect(33, 11, 2, 3, METAL_DARK)
    return c


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output-dir", type=Path, default=Path(__file__).parent)
    output = parser.parse_args().output_dir
    output.mkdir(parents=True, exist_ok=True)
    for name, size, draw in [("lamp_post", 32, lamp_post), ("signal_brazier", 40, signal_brazier)]:
        sheet = Canvas(size * 2, size)
        sheet.paste(draw(False))
        sheet.paste(draw(True), size)
        sheet.save(output / f"{name}.svg")
    barricade().save(output / "barricade.svg")
