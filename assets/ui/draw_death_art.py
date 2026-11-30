"""Original death-screen shore artwork, rebuilt with Python's standard library only."""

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
    ROCK,
    ROCK_DARK,
    ROCK_LIGHT,
    SAND,
    SEA_DARK,
    WARM,
    WARM_LIGHT,
    WOOD,
    WOOD_DARK,
    WOOD_LIGHT,
)


SKY_DARK = "#0c1e27"
SKY_MID = "#213c45"
SKY_LOW = "#4d6261"
HORIZON = "#8d8b76"
SEA_MID = "#123943"
SEA_WAVE = "#3c6e70"
SEA_GLINT = "#698b85"
RAIN = "#6c8588"
SURVIVOR_DARK = "#172d33"
SURVIVOR_CLOTH = "#8d8f78"


def hash2(x: int, y: int, salt: int = 0) -> int:
    value = (x * 374761393 + y * 668265263 + salt * 1442695041) & 0xFFFFFFFF
    value = (value ^ (value >> 13)) * 1274126177 & 0xFFFFFFFF
    return value ^ (value >> 16)


def draw_sky(c: Canvas) -> None:
    c.rect(0, 0, 640, 360, SKY_DARK)
    c.rect(0, 0, 640, 42, "#091920")
    c.rect(0, 42, 640, 31, SKY_MID)
    c.rect(0, 73, 640, 18, "#354c51")
    c.rect(0, 91, 640, 17, SKY_LOW)
    c.rect(0, 108, 640, 16, HORIZON)
    c.poly([(0, 31), (58, 21), (109, 28), (161, 14), (219, 24), (281, 18),
            (338, 27), (392, 16), (451, 25), (510, 17), (573, 24), (640, 20),
            (640, 0), (0, 0)], "#07151c")
    c.poly([(0, 59), (67, 51), (123, 57), (181, 43), (241, 53), (302, 47),
            (355, 56), (421, 45), (478, 54), (542, 44), (595, 52), (640, 48),
            (640, 72), (0, 80)], "#29444b")
    for x, y, length in [(30, 35, 46), (180, 47, 38), (321, 29, 61),
                         (470, 44, 41), (92, 67, 56), (397, 63, 44)]:
        c.rect(x, y, length, 1, "#617a78")
        c.rect(x + 7, y + 2, max(4, length - 16), 1, "#49625f")
    # Rain crosses the shore at a slight angle, never covering the center panel.
    for x in range(12, 640, 34):
        y = 24 + hash2(x, 5, 2) % 102
        c.line(x, y, x - 4, y + 14, RAIN)
        c.line(x + 13, y + 20, x + 10, y + 29, "#536d70")
    # One last signal light remains visible through the storm.
    c.rect(574, 91, 11, 4, WARM_LIGHT)
    c.rect(570, 95, 19, 7, WARM)
    c.rect(576, 102, 8, 2, "#c77b48")


def draw_sea(c: Canvas) -> None:
    c.rect(0, 124, 640, 236, SEA_DARK)
    c.rect(0, 124, 640, 11, SEA_MID)
    c.rect(0, 135, 640, 7, "#1b4c53")
    c.rect(0, 142, 640, 5, "#255d63")
    for y in range(144, 350, 10):
        start = 9 + hash2(y, 8, 6) % 44
        for x in range(start, 636, 61):
            length = 5 + hash2(x, y, 4) % 21
            c.rect(x, y, length, 1, SEA_WAVE if (x + y) % 4 else SEA_GLINT)
    for x, y, length in [(47, 156, 30), (281, 149, 22), (484, 163, 35),
                         (104, 202, 20), (390, 231, 27), (568, 268, 18),
                         (203, 303, 24), (461, 324, 31)]:
        c.rect(x, y, length, 1, FOAM)
        c.rect(x + 4, y + 1, max(3, length - 10), 1, "#6b8d86")
    # Warm and pale reflections lead the eye away from the central panel.
    for y, width in [(128, 46), (136, 34), (145, 23), (157, 13)]:
        c.rect(539 - width // 2, y, width, 1, "#846b58")
        c.rect(543 - width // 3, y + 2, max(4, width - 9), 1, "#b3815c")


def draw_shore(c: Canvas) -> None:
    c.poly([(0, 250), (42, 243), (87, 249), (132, 240), (181, 247), (229, 239),
            (282, 245), (329, 238), (380, 244), (431, 237), (487, 244), (536, 240),
            (587, 247), (640, 241), (640, 360), (0, 360)], "#776d52")
    c.poly([(0, 262), (44, 255), (91, 261), (139, 252), (188, 259), (236, 251),
            (286, 257), (338, 250), (389, 256), (439, 249), (489, 256), (544, 252),
            (594, 259), (640, 253), (640, 360), (0, 360)], SAND)
    c.poly([(0, 282), (52, 275), (104, 281), (158, 273), (211, 280), (265, 272),
            (318, 279), (372, 271), (425, 278), (480, 270), (535, 277), (590, 271),
            (640, 278), (640, 360), (0, 360)], "#a6976b")
    c.poly([(0, 300), (47, 294), (103, 300), (152, 293), (205, 299), (260, 291),
            (312, 298), (366, 290), (421, 297), (475, 289), (530, 296), (585, 290),
            (640, 297), (640, 360), (0, 360)], SAND)
    # Rocks and grass frame the left edge without implying a traversable route.
    c.poly([(0, 247), (31, 241), (54, 251), (49, 264), (0, 268)], GRASS_DARK)
    c.poly([(0, 251), (27, 246), (43, 253), (35, 261), (0, 263)], GRASS_LIGHT)
    c.poly([(64, 300), (83, 294), (98, 301), (94, 312), (74, 316), (61, 309)], ROCK_DARK)
    c.poly([(68, 302), (82, 298), (94, 303), (89, 309), (75, 312), (65, 308)], ROCK)
    c.rect(70, 301, 17, 2, ROCK_LIGHT)


def draw_body(c: Canvas) -> None:
    # A fallen survivor and the last few embers are readable even under the overlay.
    c.rect(34, 320, 88, 2, "#574f3e")
    c.poly([(43, 289), (58, 283), (77, 287), (94, 298), (112, 301), (126, 308),
            (118, 318), (101, 314), (84, 321), (64, 315), (48, 323), (37, 313)], SURVIVOR_DARK)
    c.poly([(48, 292), (59, 288), (75, 291), (91, 300), (108, 303), (113, 309),
            (104, 311), (88, 307), (73, 313), (57, 307), (45, 310), (42, 300)], SURVIVOR_CLOTH)
    c.rect(91, 294, 14, 5, "#b88a64")
    c.rect(112, 300, 8, 4, "#d1a37a")
    c.rect(47, 296, 15, 2, CLOTH_LIGHT)
    c.rect(88, 312, 20, 2, "#4a4b40")
    c.rect(118, 307, 12, 2, "#514c3e")
    # A nearby ember patch suggests the camp was close, not a second clickable object.
    c.rect(149, 318, 20, 3, "#3a3028")
    c.rect(153, 312, 11, 5, WARM)
    c.rect(156, 308, 6, 6, WARM_LIGHT)
    c.rect(161, 304, 3, 5, "#d47d48")
    c.rect(147, 304, 3, 3, "#715446")
    c.rect(171, 300, 2, 2, "#715446")


def draw_debris(c: Canvas) -> None:
    # Broken hull and crate on the right, keeping the center open for the death panel.
    c.poly([(501, 263), (526, 252), (574, 258), (608, 275), (598, 302),
            (566, 316), (526, 309), (500, 290)], "#2b3735")
    c.poly([(507, 265), (528, 257), (571, 262), (600, 277), (591, 296),
            (562, 307), (528, 301), (506, 285)], WOOD_DARK)
    c.poly([(514, 268), (532, 261), (568, 266), (589, 278), (581, 292),
            (557, 299), (531, 294), (514, 281)], WOOD)
    c.line(518, 270, 575, 292, WOOD_LIGHT)
    c.line(530, 262, 551, 300, WOOD_LIGHT)
    c.line(552, 264, 569, 296, WOOD_LIGHT)
    c.rect(495, 304, 27, 2, "#8d7d5c")
    c.rect(486, 310, 43, 2, "#6c5c45")
    c.poly([(611, 290), (631, 284), (640, 292), (638, 307), (619, 312), (607, 304)], "#3a4139")
    c.poly([(614, 292), (629, 287), (636, 293), (634, 302), (620, 305), (611, 300)], WOOD_DARK)
    c.rect(616, 293, 15, 1, WOOD_LIGHT)
    c.rect(621, 296, 6, 1, "#c3a46f")


def draw_death_shore() -> Canvas:
    c = Canvas(640, 360)
    draw_sky(c)
    draw_sea(c)
    draw_shore(c)
    draw_body(c)
    draw_debris(c)
    return c


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output-dir", type=Path, default=Path(__file__).parent)
    output = parser.parse_args().output_dir
    output.mkdir(parents=True, exist_ok=True)
    draw_death_shore().save(output / "death_shore.svg")