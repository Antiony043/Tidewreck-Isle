"""Original departure-ending pixel artwork, rebuilt with Python's standard library only."""

import argparse
from pathlib import Path

from draw_title_art import (
    Canvas,
    CLOTH,
    CLOTH_LIGHT,
    FOAM,
    GRASS_DARK,
    GRASS_LIGHT,
    INK,
    MAST,
    MAST_LIGHT,
    ROCK,
    ROCK_DARK,
    ROCK_LIGHT,
    SAND,
    SEA_DARK,
    WARM,
    WARM_LIGHT,
    WOOD_DARK,
    WOOD_LIGHT,
)


SKY_DARK = "#10252e"
SKY_MID = "#304b51"
SKY_LOW = "#78857a"
HORIZON = "#c9af83"
SEA_MID = "#16424a"
SEA_WAVE = "#4d7d7b"
SEA_HIGHLIGHT = "#6f9690"
SHIP_RED = "#a64f3b"
SHIP_RED_LIGHT = "#c87850"
PAPER = "#e1d3a5"
PAPER_SHADOW = "#a99a73"
SMOKE = "#66746f"


def hash2(x: int, y: int, salt: int = 0) -> int:
    value = (x * 374761393 + y * 668265263 + salt * 1442695041) & 0xFFFFFFFF
    value = (value ^ (value >> 13)) * 1274126177 & 0xFFFFFFFF
    return value ^ (value >> 16)


def draw_sky(c: Canvas, records: bool) -> None:
    c.rect(0, 0, 640, 360, SKY_DARK)
    c.rect(0, 0, 640, 34, SKY_DARK)
    c.rect(0, 34, 640, 34, SKY_MID)
    c.rect(0, 68, 640, 24, "#526b69")
    c.rect(0, 92, 640, 18, SKY_LOW)
    c.rect(0, 110, 640, 18, HORIZON)
    # Broken cloud shelf, kept in large flat shapes for the same hard-pixel language.
    c.poly([(0, 29), (51, 20), (103, 26), (147, 13), (201, 22), (250, 17),
            (306, 27), (362, 16), (411, 23), (465, 12), (521, 23), (574, 17),
            (640, 25), (640, 0), (0, 0)], "#19343d")
    c.poly([(0, 55), (61, 48), (109, 53), (164, 39), (219, 49), (273, 43),
            (327, 52), (375, 41), (433, 51), (494, 37), (550, 48), (600, 42),
            (640, 48), (640, 70), (0, 79)], SKY_MID)
    for x, y, length in [(39, 27, 42), (191, 42, 71), (342, 25, 48),
                         (492, 35, 61), (89, 72, 74), (286, 64, 59),
                         (530, 75, 43)]:
        c.rect(x, y, length, 1, "#6a817b")
        c.rect(x + 8, y + 2, max(5, length - 18), 1, "#536b68")
    # The returning vessel sits just above the horizon; the paper is readable at a glance.
    sun_x = 518 if records else 474
    sun_color = WARM_LIGHT if records else "#f2c27d"
    c.rect(sun_x, 48, 20, 4, "#e7c78f")
    c.rect(sun_x - 4, 52, 28, 12, sun_color)
    c.rect(sun_x + 3, 64, 22, 4, "#d6ad72")
    c.rect(sun_x + 8, 46, 4, 22, "#f8dda4")
    # Three sparse birds establish scale without turning the sky into texture.
    for x, y, direction in [(266, 37, 1), (299, 28, 1), (574, 58, -1)]:
        c.line(x, y, x + 4 * direction, y - 3, "#7d8c7c")
        c.line(x + 4 * direction, y - 3, x + 8 * direction, y, "#7d8c7c")


def draw_island(c: Canvas, records: bool) -> None:
    # A low, wind-cut headland on the left keeps the island present after the boat turns.
    c.poly([(0, 112), (34, 108), (70, 111), (103, 101), (133, 96), (157, 84),
            (178, 87), (196, 76), (219, 79), (241, 91), (266, 96), (286, 110),
            (286, 132), (0, 132)], SEA_MID)
    c.poly([(0, 118), (41, 113), (76, 117), (107, 108), (134, 104), (159, 91),
            (179, 94), (198, 82), (220, 86), (243, 97), (269, 101), (286, 115),
            (286, 128), (0, 128)], GRASS_DARK)
    c.poly([(0, 122), (38, 117), (73, 121), (108, 112), (135, 108), (160, 96),
            (179, 99), (198, 88), (220, 92), (243, 102), (269, 107), (286, 120),
            (286, 125), (0, 125)], GRASS_LIGHT)
    c.poly([(0, 127), (53, 123), (97, 128), (146, 118), (194, 122), (239, 116),
            (286, 124), (286, 132), (0, 132)], SAND)
    # Relay mast and a warm service lamp are the island's authored landmark.
    c.rect(111, 54, 3, 61, MAST)
    c.rect(112, 57, 1, 50, MAST_LIGHT)
    c.rect(106, 58, 13, 2, MAST)
    c.rect(107, 53, 11, 2, MAST_LIGHT)
    c.rect(109, 49, 7, 4, INK)
    c.rect(110, 50, 5, 2, ROCK_LIGHT)
    c.rect(126, 64, 2, 3, WARM_LIGHT)
    c.rect(128, 68, 2, 3, WARM)
    for x, height in [(44, 10), (58, 14), (72, 9), (156, 13), (169, 9), (182, 14)]:
        c.rect(x, 90 - height, 2, height, WOOD_DARK)
        c.rect(x - 3, 91 - height, 8, 6, "#3e5d4a")
        c.rect(x - 2, 92 - height, 6, 3, GRASS_LIGHT)
    # Rescue branch keeps the signal fire alive on the headland.
    if not records:
        c.rect(231, 98, 8, 3, WOOD_DARK)
        c.rect(233, 95, 4, 4, WARM)
        c.rect(232, 92, 5, 4, WARM_LIGHT)
        c.rect(230, 89, 3, 3, WARM)
        c.rect(236, 86, 3, 6, "#cf7b49")
        c.rect(226, 84, 4, 3, SMOKE)
        c.rect(222, 79, 7, 3, "#78847c")
        c.rect(218, 73, 5, 3, "#8a9487")
        c.rect(216, 67, 3, 3, "#98a294")
    c.poly([(278, 110), (294, 106), (309, 115), (307, 125), (287, 129), (271, 121)], ROCK_DARK)
    c.poly([(282, 112), (294, 109), (305, 116), (302, 122), (287, 125), (275, 120)], ROCK)
    c.rect(284, 112, 17, 2, ROCK_LIGHT)


def draw_sea(c: Canvas, records: bool) -> None:
    c.rect(0, 128, 640, 232, SEA_DARK)
    c.rect(0, 128, 640, 20, SEA_MID)
    c.rect(0, 148, 640, 9, "#1b4c52")
    c.rect(0, 157, 640, 7, "#216069")
    c.rect(0, 164, 640, 196, "#0d2931")
    # Horizontal tide bands and sparse glints keep the text bed calm.
    for y in range(137, 350, 11):
        start = 8 + hash2(y, 4, 9) % 37
        for x in range(start, 636, 67):
            length = 6 + hash2(x, y, 12) % 19
            c.rect(x, y, length, 1, SEA_WAVE if (x + y) % 4 else SEA_HIGHLIGHT)
    for x, y, length in [(48, 163, 22), (190, 171, 29), (388, 159, 27),
                         (510, 178, 18), (583, 194, 24), (78, 211, 17),
                         (332, 230, 25), (472, 252, 19), (154, 276, 30),
                         (410, 303, 21), (542, 326, 28)]:
        c.rect(x, y, length, 1, FOAM)
        c.rect(x + 4, y + 1, max(3, length - 10), 1, "#6f9188")
    if records:
        # A ribbon of reflected dawn follows the boat's wake.
        for x, width in [(362, 35), (396, 22), (430, 31), (466, 18), (501, 27)]:
            c.rect(x, 145 + (x % 7), width, 1, "#8aa79a")
    else:
        # The signal fire leaves a warm column on the water.
        for y, width in [(145, 38), (153, 29), (162, 20), (173, 13)]:
            c.rect(222 - width // 2, y, width, 1, "#8b6f58")
            c.rect(226 - width // 3, y + 2, max(5, width - 8), 1, "#b27c5a")
    # Distant horizon fog, deliberately under the text top edge.
    c.rect(0, 126, 640, 3, "#9b9b80")


def draw_ship(c: Canvas, records: bool) -> None:
    # A compact rescue launch, with a red stripe and a readable cabin silhouette.
    c.poly([(385, 121), (401, 116), (474, 118), (492, 125), (481, 139),
            (443, 145), (401, 141), (382, 132)], "#263e3f")
    c.poly([(392, 123), (404, 119), (471, 121), (486, 126), (476, 135),
            (442, 140), (405, 137), (389, 130)], CLOTH)
    c.poly([(401, 120), (410, 116), (438, 117), (452, 122), (441, 129),
            (414, 131), (401, 128)], CLOTH_LIGHT)
    c.rect(406, 119, 28, 5, "#c7d0b7")
    c.rect(410, 114, 19, 7, "#5f7f7b")
    c.rect(413, 115, 4, 5, "#d8d8b5")
    c.rect(424, 115, 4, 5, "#d8d8b5")
    c.rect(398, 132, 72, 3, SHIP_RED)
    c.rect(404, 135, 57, 1, SHIP_RED_LIGHT)
    c.rect(450, 105, 2, 16, MAST)
    c.rect(449, 103, 4, 2, MAST_LIGHT)
    c.rect(451, 101, 1, 3, WARM_LIGHT)
    c.rect(477, 123, 8, 4, WOOD_DARK)
    c.rect(478, 122, 6, 2, WOOD_LIGHT)
    if records:
        # The recovered field folder is visible on the aft bench.
        c.rect(416, 136, 23, 10, "#2e4542")
        c.poly([(419, 135), (437, 135), (440, 139), (420, 141)], PAPER_SHADOW)
        c.poly([(420, 136), (436, 136), (438, 139), (422, 140)], PAPER)
        c.rect(424, 137, 10, 1, WOOD_DARK)
        c.rect(423, 138, 4, 1, WOOD_DARK)
    else:
        c.rect(385, 128, 3, 3, WARM_LIGHT)
        c.rect(380, 124, 7, 2, "#b8b89b")
        c.rect(376, 120, 2, 8, MAST_LIGHT)
    # Wake bits stay separate from the ending text bed.
    c.rect(387, 143, 20, 1, FOAM)
    c.rect(373, 148, 12, 1, "#8ba292")
    c.rect(414, 147, 44, 1, "#66847e")


def draw_ending(c: Canvas, records: bool) -> None:
    draw_sky(c, records)
    draw_island(c, records)
    draw_sea(c, records)
    draw_ship(c, records)


def draw_records_ending() -> Canvas:
    c = Canvas(640, 360)
    draw_ending(c, True)
    return c


def draw_rescue_ending() -> Canvas:
    c = Canvas(640, 360)
    draw_ending(c, False)
    return c


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output-dir", type=Path, default=Path(__file__).parent)
    output = parser.parse_args().output_dir
    output.mkdir(parents=True, exist_ok=True)
    draw_records_ending().save(output / "ending_records.svg")
    draw_rescue_ending().save(output / "ending_rescue.svg")
