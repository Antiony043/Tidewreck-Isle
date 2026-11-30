"""Original 2 x 1 camp workstations, drawn in island world pixels."""

import argparse
from pathlib import Path

from draw_camp import Canvas, INK, ROPE, SHADOW, WOOD, WOOD_DARK, WOOD_EDGE, WOOD_LIGHT


IRON = "#66756e"
IRON_DARK = "#485b57"
IRON_EDGE = "#a1ada0"
STONE = "#808779"
COPPER = "#ae7952"
COPPER_EDGE = "#d7a779"
CASE = "#3e5352"
CASE_LIGHT = "#718179"


def workbench() -> Canvas:
    c = Canvas(40, 28)
    # Two slab trestles, one pegged against the split top and one rope lashed.
    for x in (6, 28):
        c.poly([(x, 15), (x + 4, 15), (x + 6, 23), (x - 2, 23)], INK)
        c.poly([(x, 19), (x + 4, 18), (x + 6, 22), (x - 2, 22)], STONE)
        c.line(x, 20, x + 2, 19, "#b1b399")
        c.rect(x + 1, 16, 3, 4, WOOD_DARK)
    c.poly([(4, 7), (30, 6), (35, 8), (35, 17), (32, 19), (4, 19), (3, 17)], INK)
    c.poly([(4, 8), (30, 7), (34, 9), (34, 16), (31, 18), (4, 17)], WOOD_DARK)
    c.poly([(5, 8), (29, 7), (34, 9), (34, 13), (31, 15), (4, 15)], WOOD_LIGHT)
    c.line(5, 8, 21, 7, WOOD_EDGE)
    c.line(6, 12, 31, 11, WOOD_DARK)
    c.line(9, 14, 17, 13, WOOD)
    c.rect(31, 15, 3, 2, WOOD)
    # Chunky hardwood bench pegs hold the board; their lashing wraps over its edge.
    for x in (8, 28):
        c.line(x, 7, x - 1, 16, ROPE)
        c.rect(x - 1, 16, 1, 2, "#827759")
        c.rect(x + 3, 7, 2, 4, WOOD_DARK)
        c.rect(x + 3, 7, 2, 1, WOOD_EDGE)
    # Thick flaked stone end on a short handle, set diagonally across the work.
    c.line(16, 14, 24, 8, WOOD_DARK)
    c.line(16, 13, 24, 7, "#e0bd83")
    c.poly([(14, 8), (17, 8), (21, 12), (20, 15), (17, 15), (13, 11)], SHADOW)
    c.poly([(14, 8), (17, 8), (20, 11), (17, 13), (14, 11)], STONE)
    c.line(14, 9, 16, 8, "#b8b8a2")
    return c


def repair_bench() -> Canvas:
    c = Canvas(40, 28)
    # Low tool stand with a squared scrap-iron work surface, bolted to wooden feet.
    for x in (5, 29):
        c.rect(x, 12, 5, 11, INK)
        c.rect(x + 1, 13, 3, 8, WOOD_DARK)
        c.rect(x + 1, 20, 2, 2, WOOD_LIGHT)
    c.rect(4, 7, 31, 11, INK)
    c.rect(3, 8, 33, 9, INK)
    c.rect(4, 8, 30, 8, IRON)
    c.rect(5, 7, 27, 1, IRON_EDGE)
    c.rect(5, 15, 28, 2, IRON_DARK)
    c.rect(7, 18, 26, 2, WOOD_DARK)
    c.rect(24, 8, 10, 7, WOOD_LIGHT)
    c.rect(24, 14, 10, 1, WOOD)
    # A fixed, open screw vise overhangs the front left; the gap separates its jaws.
    c.rect(7, 6, 10, 3, INK)
    c.rect(8, 6, 8, 2, "#bec5b4")
    c.rect(9, 9, 6, 6, IRON_DARK)
    c.rect(7, 11, 10, 4, INK)
    c.rect(8, 11, 8, 2, IRON_EDGE)
    c.rect(8, 14, 7, 3, CASE_LIGHT)
    c.rect(11, 17, 2, 3, IRON_EDGE)
    c.line(8, 21, 17, 17, INK)
    c.line(8, 20, 17, 16, IRON_EDGE)
    c.rect(7, 20, 2, 2, IRON_EDGE)
    # A copper-wire spool on a fixed spindle and a short curled free end.
    c.rect(24, 5, 5, 2, IRON_DARK)
    c.rect(23, 7, 7, 6, "#714f3d")
    c.rect(24, 6, 5, 7, COPPER)
    for y in (7, 9, 11):
        c.rect(24, y, 4, 1, COPPER_EDGE)
    c.rect(22, 13, 9, 2, INK)
    c.line(30, 9, 32, 10, COPPER_EDGE)
    c.line(32, 10, 33, 12, COPPER)
    c.rect(32, 13, 2, 1, COPPER)
    return c


def radio_desk() -> Canvas:
    c = Canvas(40, 28)
    # Offset shelves leave the copper aerial and the receiver distinct in silhouette.
    for x in (6, 28):
        c.rect(x, 14, 4, 8, INK)
        c.rect(x + 1, 16, 2, 5, WOOD)
    c.poly([(5, 8), (31, 8), (34, 11), (34, 18), (32, 20), (4, 20), (4, 10)], INK)
    c.poly([(6, 9), (31, 9), (33, 11), (33, 17), (4, 17), (4, 10)], WOOD_LIGHT)
    c.rect(5, 18, 27, 1, WOOD_DARK)
    c.rect(5, 10, 3, 1, WOOD_EDGE)
    # Narrow receive-only whip, bracket and feed wire.
    c.line(27, 10, 35, 2, INK)
    c.line(27, 9, 35, 1, COPPER_EDGE)
    c.rect(26, 8, 3, 4, COPPER)
    c.rect(25, 10, 5, 2, IRON_DARK)
    c.rect(9, 6, 17, 10, INK)
    c.rect(8, 8, 20, 8, INK)
    c.rect(9, 7, 17, 7, CASE)
    c.rect(10, 6, 14, 1, CASE_LIGHT)
    # Stationary dial scale, speaker grille and tuning knob; no powered-state lamp.
    c.rect(11, 8, 6, 5, "#253f3e")
    for y in (8, 10, 12):
        c.rect(11, y, 5, 1, CASE_LIGHT)
    c.rect(18, 8, 7, 3, "#c9bd8c")
    c.rect(21, 8, 1, 3, "#966742")
    c.rect(20, 12, 3, 2, IRON_DARK)
    c.rect(21, 12, 1, 1, IRON_EDGE)
    c.rect(24, 12, 2, 2, COPPER)
    c.rect(24, 12, 1, 1, COPPER_EDGE)
    # Recessed removable speaker lead comes out of the case and doubles back.
    c.line(27, 14, 30, 14, CASE)
    c.line(30, 14, 30, 16, CASE)
    c.line(30, 16, 24, 16, CASE)
    return c


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output-dir", type=Path, default=Path(__file__).parent)
    output = parser.parse_args().output_dir
    output.mkdir(parents=True, exist_ok=True)
    for name, draw in [("workbench", workbench), ("repair_bench", repair_bench), ("radio_desk", radio_desk)]:
        draw().save(output / f"{name}.svg")
