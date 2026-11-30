"""Original opening-beach pixel artwork, rebuilt with Python's standard library only."""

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
    ROCK_DARK,
    ROCK,
    ROCK_LIGHT,
    SAND,
    SAND_LIGHT,
    SEA_DARK,
    SEA_LIGHT,
    WARM,
    WARM_DARK,
    WARM_LIGHT,
    WET_SAND,
    WOOD,
    WOOD_DARK,
    WOOD_LIGHT,
)


SKY_DARK = "#17313a"
SKY = "#2f4b51"
SKY_LOW = "#66736e"
HORIZON = "#b9a986"
SEA_WAVE = "#47777a"
SEA_DEEP = "#183d47"
SAND_DARK = "#756b52"
RAIN = "#789096"


def hash2(x: int, y: int, salt: int = 0) -> int:
    value = (x * 374761393 + y * 668265263 + salt * 1442695041) & 0xFFFFFFFF
    value = (value ^ (value >> 13)) * 1274126177 & 0xFFFFFFFF
    return value ^ (value >> 16)


def draw_sky_and_sea(c: Canvas) -> None:
    c.rect(0, 0, 640, 360, SKY_DARK)
    c.rect(0, 0, 640, 54, SKY_DARK)
    c.rect(0, 54, 640, 34, SKY)
    c.rect(0, 88, 640, 26, SKY_LOW)
    c.rect(0, 114, 640, 22, HORIZON)
    # Torn storm clouds leave a pale band over the horizon.
    c.poly([(0, 32), (62, 22), (126, 27), (188, 12), (247, 24), (306, 17),
            (367, 29), (426, 18), (510, 25), (575, 12), (640, 24), (640, 0), (0, 0)], "#102630")
    c.poly([(0, 75), (57, 64), (112, 72), (154, 55), (206, 63), (248, 47),
            (305, 60), (359, 50), (412, 68), (477, 54), (548, 64), (600, 51),
            (640, 58), (640, 87), (0, 103)], "#29444b")
    for x, y, length in [(49, 31, 43), (202, 42, 62), (351, 24, 77), (486, 37, 54),
                         (92, 83, 76), (286, 76, 89), (508, 85, 49)]:
        c.rect(x, y, length, 1, "#789090")
        c.rect(x + 9, y + 2, max(8, length - 19), 1, "#617d80")
    # Rain is sparse and directional, never a full-screen perforated texture.
    for x in range(18, 640, 43):
        y = 32 + hash2(x, 9, 3) % 86
        c.line(x, y, x - 4, y + 12, RAIN)
        c.line(x + 17, y + 22, x + 14, y + 30, "#627b7e")
    # Open water to the horizon.
    c.rect(0, 136, 640, 119, SEA_DEEP)
    c.rect(0, 168, 640, 13, "#1d4850")
    c.rect(0, 205, 640, 8, SEA_LIGHT)
    for y in range(144, 248, 9):
        start = 8 + hash2(y, 12, 8) % 45
        for x in range(start, 638, 58):
            length = 7 + hash2(x, y, 11) % 20
            c.rect(x, y, length, 1, SEA_WAVE)
            if (x + y) % 3 == 0:
                c.rect(x + 4, y + 1, max(2, length - 10), 1, "#668e88")
    # Whitecaps around the wreck line.
    for x, y, length in [(32, 228, 30), (134, 243, 21), (480, 236, 38), (604, 221, 22)]:
        c.rect(x, y, length, 1, FOAM)
        c.rect(x + 4, y + 2, max(3, length - 9), 1, "#6f8f85")


def draw_shore(c: Canvas) -> None:
    c.poly([(0, 244), (58, 235), (122, 238), (177, 226), (241, 232), (298, 218),
            (358, 225), (420, 214), (481, 220), (538, 211), (587, 215), (640, 207),
            (640, 360), (0, 360)], SEA_DEEP)
    c.poly([(0, 253), (52, 244), (113, 248), (172, 237), (236, 243), (295, 230),
            (350, 236), (414, 225), (473, 232), (532, 221), (587, 225), (640, 218),
            (640, 360), (0, 360)], WET_SAND)
    c.poly([(0, 260), (48, 253), (110, 257), (166, 247), (229, 253), (289, 241),
            (345, 246), (406, 235), (470, 242), (528, 232), (585, 236), (640, 230),
            (640, 360), (0, 360)], SAND_DARK)
    c.poly([(0, 272), (55, 264), (119, 267), (179, 258), (241, 264), (303, 252),
            (361, 258), (421, 247), (482, 254), (543, 244), (600, 248), (640, 242),
            (640, 360), (0, 360)], SAND)
    # Dry upper beach and a little surviving grass at the left edge.
    c.poly([(0, 290), (62, 282), (130, 285), (189, 276), (256, 282), (320, 272),
            (384, 279), (448, 269), (512, 276), (574, 268), (640, 273), (640, 360), (0, 360)], SAND_LIGHT)
    c.poly([(0, 278), (42, 274), (73, 282), (68, 294), (0, 302)], GRASS_DARK)
    c.poly([(0, 281), (31, 279), (57, 284), (52, 291), (0, 296)], GRASS_LIGHT)
    # Tide cuts and dark wet rim.
    for x, y, length in [(21, 267, 30), (193, 261, 26), (398, 249, 34), (518, 240, 22), (576, 258, 30)]:
        c.rect(x, y, length, 1, "#4c5746")
        c.rect(x + 4, y + 2, max(3, length - 8), 1, "#b7aa7b")


def draw_wreck(c: Canvas) -> None:
    # A broken coastal survey boat, rolled onto its port side.
    c.poly([(387, 190), (420, 181), (469, 188), (513, 177), (565, 190),
            (590, 214), (576, 245), (530, 258), (468, 250), (423, 257),
            (392, 239), (379, 213)], "#2b3b38")
    c.poly([(395, 194), (426, 186), (469, 192), (515, 182), (558, 194),
            (578, 214), (566, 237), (526, 250), (469, 242), (427, 249),
            (400, 233), (390, 213)], WOOD_DARK)
    c.poly([(407, 198), (435, 191), (470, 197), (514, 188), (551, 199),
            (565, 216), (553, 233), (520, 241), (473, 235), (433, 242),
            (411, 228), (402, 213)], WOOD)
    c.poly([(422, 201), (448, 195), (475, 201), (510, 194), (540, 203),
            (548, 218), (535, 230), (507, 234), (474, 227), (443, 233),
            (423, 222), (418, 209)], "#765f43")
    c.line(406, 221, 563, 211, WOOD_LIGHT)
    c.line(409, 226, 558, 218, "#8e764f")
    # Exposed ribs and broken interior.
    for x in (421, 441, 462, 483, 504, 525, 546):
        c.line(x, 197, x - 4, 247, "#34332d")
        c.line(x + 1, 199, x - 3, 245, WOOD_LIGHT)
    c.poly([(447, 207), (464, 203), (474, 215), (467, 229), (450, 232),
            (440, 222)], "#3e514a")
    c.rect(452, 211, 12, 2, "#6b7c6b")
    c.rect(455, 216, 9, 1, WARM_DARK)
    # Mast leaning over the water with a scrap of sail.
    c.line(518, 190, 586, 116, "#3d4038", 3)
    c.line(519, 189, 586, 116, "#8b8062", 1)
    c.line(528, 148, 576, 161, "#4c4640", 2)
    c.poly([(531, 143), (576, 151), (564, 183), (535, 175)], "#44514a")
    c.poly([(535, 146), (567, 152), (557, 174), (538, 168)], CLOTH)
    c.line(537, 149, 556, 166, "#c5c49f")
    c.rect(569, 112, 4, 4, WARM_LIGHT)
    # A snapped bow and exposed frames on the right.
    for x, y in [(565, 201), (581, 218), (575, 237)]:
        c.line(x, y, x + 18, y + 15, "#342f2a", 2)
        c.line(x + 1, y, x + 18, y + 14, WOOD_LIGHT)
    c.poly([(582, 211), (615, 203), (626, 217), (603, 229), (583, 226)], WOOD_DARK)
    c.line(588, 216, 616, 209, WOOD_LIGHT)


def draw_debris(c: Canvas) -> None:
    # Broken crates and planks scattered below the vessel.
    c.poly([(451, 275), (476, 267), (495, 277), (491, 293), (464, 300),
            (446, 290)], "#4f4534")
    c.poly([(454, 277), (475, 272), (489, 279), (486, 288), (464, 294),
            (451, 287)], WOOD)
    c.rect(457, 279, 25, 1, WOOD_LIGHT)
    c.rect(459, 284, 20, 1, "#967d53")
    c.rect(471, 273, 2, 20, "#3e3a31")
    c.poly([(518, 278), (545, 284), (559, 277), (568, 282), (556, 294),
            (524, 291)], WOOD_DARK)
    c.line(526, 282, 554, 287, WOOD_LIGHT)
    for x, y, length, angle in [(399, 292, 34, 1), (374, 305, 28, 0),
                                (536, 309, 43, 1), (296, 318, 30, 0)]:
        c.line(x, y, x + length, y + angle, WOOD_DARK, 2)
        c.line(x + 1, y, x + length, y + angle, WOOD_LIGHT)
    # Rope coils and a buoy keep the beach readable without adding props.
    for x, y in [(421, 310), (448, 319), (600, 287)]:
        c.rect(x, y, 12, 2, "#9b8e69")
        c.rect(x + 2, y + 2, 8, 1, "#776f55")
    c.rect(602, 286, 4, 12, "#b9b38d")
    c.rect(601, 292, 6, 5, WARM_DARK)
    c.rect(603, 293, 2, 3, WARM_LIGHT)
    c.rect(600, 298, 8, 1, "#6b624a")


def draw_survivor(c: Canvas) -> None:
    # The player is a lone, small silhouette on the tide line; the scene stays landscape-first.
    c.rect(291, 270, 15, 3, "#796c50")
    c.rect(294, 263, 8, 7, "#28413c")
    c.rect(295, 257, 6, 6, "#b9a47a")
    c.rect(295, 255, 6, 3, "#3b4d46")
    c.rect(296, 258, 2, 1, "#d0bd91")
    c.rect(292, 271, 11, 12, "#3e584c")
    c.rect(291, 274, 3, 9, "#2d4540")
    c.rect(301, 278, 3, 8, "#2b403b")
    c.rect(294, 283, 3, 4, "#2b3b37")
    c.rect(302, 283, 3, 4, "#2b3b37")
    c.rect(307, 267, 2, 17, WOOD_LIGHT)
    c.rect(307, 266, 1, 3, WARM_LIGHT)
    c.rect(286, 277, 4, 8, "#263b36")
    c.rect(287, 278, 2, 2, "#7d785c")
    # Footprints lead away from the surf toward the player.
    for index, x in enumerate(range(204, 286, 9)):
        c.rect(x, 310 + (index % 3) * 3, 3, 1, "#8e805f")
        c.rect(x + 2, 313 + (index % 3) * 3, 2, 1, "#a4946b")


def draw_opening_wreck() -> Canvas:
    c = Canvas(640, 360)
    draw_sky_and_sea(c)
    draw_shore(c)
    draw_wreck(c)
    draw_debris(c)
    draw_survivor(c)
    return c


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output-dir", type=Path, default=Path(__file__).parent)
    output = parser.parse_args().output_dir
    output.mkdir(parents=True, exist_ok=True)
    draw_opening_wreck().save(output / "opening_wreck.svg")