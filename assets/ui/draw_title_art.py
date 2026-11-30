"""Original title-screen island key art, rebuilt with Python's standard library only."""

import argparse
from pathlib import Path


SEA_DARK = "#0b242d"
SEA = "#10303a"
SEA_LIGHT = "#173d46"
SHALLOW = "#28575e"
FOAM = "#c3c5a7"
WET_SAND = "#897f60"
SAND = "#b6a878"
SAND_LIGHT = "#cec08d"
GRASS_DARK = "#344c3e"
GRASS = "#4f6851"
GRASS_LIGHT = "#687c5d"
GRASS_PALE = "#7f8d67"
ROCK_DARK = "#3b4a44"
ROCK = "#687065"
ROCK_LIGHT = "#91947f"
INK = "#172d2d"
WOOD_DARK = "#554b36"
WOOD = "#7d6949"
WOOD_LIGHT = "#a38b5e"
ROPE = "#b7ae84"
CLOTH = "#9da187"
CLOTH_LIGHT = "#c1c39f"
WARM_DARK = "#9b5a35"
WARM = "#dc8b43"
WARM_LIGHT = "#f0c77d"
RED = "#a64f3b"
MAST = "#899288"
MAST_LIGHT = "#b8b9a2"


class Canvas:
    """An integer raster emitted as flat, nearest-neighbour SVG pixel runs."""

    def __init__(self, width: int, height: int) -> None:
        self.width = width
        self.height = height
        self.pixels: dict[tuple[int, int], str] = {}

    def rect(self, x: int, y: int, width: int, height: int, color: str) -> None:
        for py in range(max(0, y), min(self.height, y + height)):
            for px in range(max(0, x), min(self.width, x + width)):
                self.pixels[px, py] = color

    def line(self, x1: int, y1: int, x2: int, y2: int, color: str, thickness: int = 1) -> None:
        steps = max(abs(x2 - x1), abs(y2 - y1), 1)
        for step in range(steps + 1):
            x = round(x1 + (x2 - x1) * step / steps)
            y = round(y1 + (y2 - y1) * step / steps)
            self.rect(x, y, thickness, thickness, color)

    def poly(self, points: list[tuple[int, int]], color: str) -> None:
        top = max(0, min(point[1] for point in points))
        bottom = min(self.height, max(point[1] for point in points) + 1)
        for y in range(top, bottom):
            cuts = []
            for (x1, y1), (x2, y2) in zip(points, points[1:] + points[:1]):
                if (y1 <= y < y2) or (y2 <= y < y1):
                    cuts.append(x1 + (y - y1) * (x2 - x1) / (y2 - y1))
            cuts.sort()
            for start, end in zip(cuts[::2], cuts[1::2]):
                self.rect(round(start), y, round(end) - round(start) + 1, 1, color)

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
        parts = [
            f'<svg xmlns="http://www.w3.org/2000/svg" width="{self.width}" '
            f'height="{self.height}" viewBox="0 0 {self.width} {self.height}" '
            'shape-rendering="crispEdges">'
        ]
        parts.extend(f'<path fill="{color}" d="{"".join(paths)}"/>' for color, paths in runs.items())
        parts.append("</svg>")
        destination.write_text("\n".join(parts) + "\n", encoding="utf-8", newline="\n")


def scaled(points: list[tuple[int, int]], factor: float, dy: int = 0) -> list[tuple[int, int]]:
    cx, cy = 240.0, 251.0
    return [(round(cx + (x - cx) * factor), round(cy + (y - cy) * factor + dy)) for x, y in points]


def hash2(x: int, y: int, salt: int = 0) -> int:
    value = (x * 374761393 + y * 668265263 + salt * 1443689009) & 0xFFFFFFFF
    value = (value ^ (value >> 13)) * 1274126177 & 0xFFFFFFFF
    return value ^ (value >> 16)


ISLAND = [
    (90, 105), (107, 92), (128, 96), (142, 83), (162, 87), (177, 71),
    (197, 76), (211, 61), (228, 67), (244, 55), (263, 62), (279, 57),
    (290, 72), (311, 75), (321, 89), (344, 93), (350, 109), (372, 118),
    (369, 136), (390, 146), (380, 164), (399, 179), (386, 196), (400, 213),
    (386, 230), (395, 249), (379, 266), (385, 284), (369, 300), (373, 319),
    (354, 333), (353, 353), (331, 365), (319, 386), (297, 388), (281, 404),
    (258, 399), (240, 413), (221, 404), (201, 416), (183, 405), (163, 411),
    (148, 396), (126, 399), (116, 382), (94, 378), (88, 359), (66, 350),
    (73, 330), (53, 318), (65, 299), (47, 283), (63, 266), (51, 247),
    (70, 232), (56, 214), (74, 199), (64, 179), (82, 164), (73, 143), (89, 128),
]


def draw_sea(c: Canvas) -> None:
    c.rect(0, 0, c.width, c.height, SEA_DARK)
    c.poly([(0, 0), (480, 0), (480, 52), (0, 118)], SEA)
    c.poly([(0, 118), (480, 52), (480, 86), (0, 157)], SEA_LIGHT)
    c.poly([(0, 395), (480, 318), (480, 480), (0, 480)], "#0d2932")
    for y in range(12, 468, 8):
        start = 8 + hash2(y, 2, 4) % 36
        for x in range(start, 472, 42):
            length = 5 + hash2(x, y, 7) % 14
            color = "#1b4650" if (x + y) % 3 else "#1e4d55"
            c.rect(x, y, length, 1, color)
    crests = [
        (34, 148, 19), (234, 42, 13), (421, 93, 24), (438, 135, 15),
        (30, 270, 17), (415, 264, 22), (29, 351, 25), (48, 455, 15),
        (201, 452, 21), (322, 434, 12), (431, 382, 18), (375, 44, 16),
    ]
    for x, y, length in crests:
        c.rect(x, y, length, 1, "#4d7777")
        c.rect(x + 4, y - 1, max(2, length - 10), 1, "#70908a")
        c.rect(x + length - 5, y + 1, 3, 1, "#315b61")


def draw_island(c: Canvas) -> None:
    c.poly(scaled(ISLAND, 1.035), "#081b22")
    c.poly(scaled(ISLAND, 1.012, 2), SHALLOW)
    c.poly(ISLAND, WET_SAND)
    c.poly(scaled(ISLAND, 0.965), SAND)
    c.poly(scaled(ISLAND, 0.918, -2), SAND_LIGHT)
    c.poly(scaled(ISLAND, 0.884, -4), GRASS_DARK)
    c.poly(scaled(ISLAND, 0.856, -7), GRASS)
    c.poly([(142, 166), (173, 137), (216, 126), (251, 132), (291, 118),
            (333, 137), (339, 177), (319, 208), (276, 218), (235, 207),
            (194, 218), (157, 201)], GRASS_DARK)
    c.poly([(161, 169), (192, 146), (229, 139), (259, 146), (291, 134),
            (318, 151), (322, 175), (302, 193), (270, 198), (235, 190),
            (199, 199), (172, 190)], GRASS)
    c.poly([(161, 91), (181, 78), (204, 84), (212, 101), (192, 111), (170, 108)], ROCK_DARK)
    c.poly([(167, 94), (181, 84), (199, 87), (204, 99), (188, 104), (173, 101)], ROCK)
    c.poly([(173, 96), (181, 89), (193, 91), (196, 96), (187, 98), (179, 99)], ROCK_LIGHT)
    c.poly([(336, 126), (354, 116), (373, 125), (372, 144), (354, 151), (338, 143)], ROCK_DARK)
    c.poly([(343, 128), (357, 122), (366, 129), (365, 140), (353, 143), (343, 137)], ROCK)
    c.rect(351, 126, 9, 2, ROCK_LIGHT)
    for x, y in [(150, 126), (174, 122), (207, 115), (230, 116), (314, 113),
                 (328, 154), (344, 165), (115, 319), (137, 353), (313, 376)]:
        c.rect(x, y, 7, 1, ROCK_DARK)
        c.rect(x + 2, y + 2, 5, 1, ROCK)
    trail = [(226, 383), (235, 355), (222, 330), (238, 304), (229, 280),
             (247, 257), (257, 234), (281, 216), (300, 190), (314, 168)]
    for (x1, y1), (x2, y2) in zip(trail, trail[1:]):
        c.line(x1, y1, x2, y2, "#b5a778", 3)
        c.line(x1 - 1, y1 - 1, x2 - 1, y2 - 1, SAND_LIGHT, 1)
    c.poly([(202, 363), (224, 353), (253, 365), (258, 392), (238, 407), (207, 399)], SAND)
    c.poly([(211, 368), (228, 361), (246, 371), (247, 389), (231, 397), (214, 391)], SAND_LIGHT)
    c.poly([(280, 316), (294, 311), (305, 319), (304, 332), (291, 337), (278, 330)], "#315b5b")
    c.rect(282, 317, 13, 2, "#6f8c7d")
    c.rect(285, 329, 8, 1, "#456f68")
    for x, y in [(274, 340), (283, 345), (292, 342), (304, 338)]:
        c.rect(x, y, 2, 5, "#6e7c55")
        c.rect(x + 2, y + 2, 2, 4, "#596f50")


def tree(c: Canvas, x: int, y: int, size: int = 1) -> None:
    if size <= 1:
        c.rect(x + 2, y + 8, 10, 3, "#284137")
        c.rect(x + 4, y + 6, 2, 5, WOOD_DARK)
        c.rect(x + 1, y + 2, 10, 7, GRASS_DARK)
        c.rect(x + 2, y, 7, 7, "#355344")
        c.rect(x + 3, y + 1, 5, 4, "#446452")
        c.rect(x + 4, y + 1, 3, 2, "#5d795f")
        c.rect(x + 1, y + 5, 3, 3, "#2d493f")
        c.rect(x + 8, y + 4, 4, 4, "#304d40")
        return
    c.rect(x + 4, y + 16, 17, 5, "#284137")
    c.rect(x + 7, y + 12, 4, 9, WOOD_DARK)
    c.poly([(x + 1, y + 9), (x + 5, y + 3), (x + 15, y), (x + 23, y + 6),
            (x + 21, y + 15), (x + 12, y + 20), (x + 4, y + 16)], GRASS_DARK)
    c.poly([(x + 3, y + 8), (x + 7, y + 4), (x + 15, y + 2), (x + 20, y + 7),
            (x + 18, y + 13), (x + 11, y + 16), (x + 5, y + 13)], "#385647")
    c.poly([(x + 6, y + 5), (x + 14, y + 3), (x + 18, y + 6), (x + 14, y + 10),
            (x + 8, y + 11), (x + 5, y + 8)], "#4b6a54")
    c.rect(x + 7, y + 5, 8, 2, "#607b5f")
    c.rect(x + 15, y + 3, 2, 2, "#71876a")


def bush(c: Canvas, x: int, y: int) -> None:
    c.rect(x + 2, y + 3, 10, 3, "#2b453b")
    c.rect(x, y + 1, 9, 4, GRASS_DARK)
    c.rect(x + 3, y, 7, 4, "#46634f")
    c.rect(x + 4, y, 3, 1, "#658063")
    c.rect(x + 9, y + 2, 4, 3, "#385445")


def rock_shape(c: Canvas, x: int, y: int, width: int = 9) -> None:
    c.poly([(x, y + 3), (x + 2, y), (x + width - 2, y), (x + width, y + 3),
            (x + width - 3, y + 5), (x + 2, y + 5)], ROCK_DARK)
    c.poly([(x + 2, y + 2), (x + 4, y + 1), (x + width - 3, y + 1),
            (x + width - 1, y + 3), (x + width - 4, y + 4), (x + 3, y + 4)], ROCK)
    c.rect(x + 4, y + 1, max(2, width - 7), 1, ROCK_LIGHT)


def grass_tuft(c: Canvas, x: int, y: int) -> None:
    c.rect(x + 2, y, 1, 5, GRASS_PALE)
    c.rect(x, y + 2, 1, 3, GRASS_LIGHT)
    c.rect(x + 4, y + 1, 1, 4, "#728865")
    c.rect(x + 1, y + 4, 3, 1, GRASS_DARK)


def draw_forest(c: Canvas) -> None:
    clusters = [
        (107, 181, [0, 0, 1, 0]), (126, 205, [1, 0, 0]),
        (100, 235, [0, 1]), (128, 251, [1, 0, 0]),
        (112, 282, [0, 0]), (145, 319, [0, 1]),
        (300, 220, [1, 0]), (327, 239, [0, 1]),
        (312, 276, [1, 0, 0]), (330, 311, [0, 1]),
        (278, 365, [0, 1]), (157, 238, [0]), (178, 269, [1]),
        (207, 244, [0, 0]), (264, 247, [0]),
    ]
    for cx, cy, sizes in clusters:
        for index, size in enumerate(sizes):
            tree(c, cx + index * 13, cy + (index % 2) * 9, size)
    for x, y in [(86, 221), (98, 255), (119, 296), (152, 297), (183, 226),
                 (213, 225), (287, 203), (339, 209), (345, 282), (298, 341),
                 (246, 276), (170, 333)]:
        bush(c, x, y)
    for x, y in [(164, 207), (190, 188), (252, 221), (291, 286), (135, 339),
                 (179, 363), (218, 203), (271, 330)]:
        grass_tuft(c, x, y)


def draw_camp(c: Canvas) -> None:
    c.poly([(195, 374), (216, 361), (240, 371), (238, 387), (198, 390)], INK)
    c.poly([(198, 374), (216, 364), (235, 372), (234, 383), (200, 386)], WOOD_DARK)
    c.poly([(201, 373), (216, 366), (231, 373), (230, 379), (202, 382)], CLOTH)
    for x in (202, 210, 218, 226):
        c.rect(x, 373, 1, 7, "#7d826d")
    c.rect(215, 368, 2, 13, WOOD_LIGHT)
    c.rect(202, 386, 31, 3, WOOD_DARK)
    c.rect(205, 389, 7, 3, WOOD)
    c.rect(224, 389, 7, 3, WOOD)
    c.rect(239, 381, 4, 8, WOOD_DARK)
    c.rect(256, 382, 11, 2, "#6e6043")
    c.rect(258, 379, 2, 6, WOOD)
    c.rect(264, 378, 2, 7, WOOD_LIGHT)
    c.poly([(259, 379), (261, 370), (264, 365), (265, 372), (268, 369),
            (269, 378), (266, 382), (261, 382)], WARM_DARK)
    c.poly([(261, 379), (262, 373), (264, 370), (265, 376), (267, 374),
            (267, 379), (264, 382)], WARM)
    c.rect(264, 376, 2, 4, WARM_LIGHT)
    c.rect(251, 390, 18, 1, "#6d5b3d")
    c.rect(241, 365, 5, 6, "#2d403b")
    c.rect(242, 361, 4, 4, "#b6a47d")
    c.rect(242, 360, 4, 2, "#3b4b43")
    c.rect(241, 367, 5, 7, "#3f564b")
    c.rect(240, 368, 3, 5, "#313f38")
    c.rect(245, 371, 2, 6, "#2b3c38")
    c.rect(246, 357, 1, 19, WOOD_LIGHT)
    c.rect(246, 356, 1, 3, MAST_LIGHT)
    c.rect(272, 369, 20, 2, WOOD_DARK)
    c.rect(274, 371, 2, 11, WOOD)
    c.rect(288, 371, 2, 11, WOOD)
    c.rect(277, 374, 10, 1, ROPE)
    c.rect(279, 377, 2, 4, "#6f7950")
    c.rect(283, 376, 2, 5, "#7b7451")
    c.rect(197, 397, 12, 2, WOOD_DARK)
    c.rect(199, 395, 10, 2, WOOD_LIGHT)


def draw_station(c: Canvas) -> None:
    c.poly([(309, 112), (340, 105), (357, 120), (355, 157), (330, 169), (307, 154)], ROCK_DARK)
    c.poly([(313, 113), (338, 108), (351, 121), (349, 151), (329, 161), (312, 149)], ROCK)
    c.rect(315, 114, 30, 2, ROCK_LIGHT)
    c.rect(320, 120, 26, 24, INK)
    c.rect(322, 121, 22, 20, "#6d735f")
    c.poly([(318, 121), (334, 111), (354, 120), (353, 127), (319, 129)], "#89947e")
    c.poly([(322, 121), (334, 114), (349, 121), (348, 124), (322, 125)], MAST_LIGHT)
    c.rect(325, 130, 6, 8, "#344a45")
    c.rect(334, 130, 8, 8, "#374b45")
    c.rect(327, 132, 2, 3, WARM)
    c.rect(336, 132, 2, 3, WARM_LIGHT)
    c.rect(337, 66, 3, 52, MAST)
    c.rect(338, 69, 1, 43, MAST_LIGHT)
    for y, width in [(78, 18), (91, 14), (104, 10)]:
        c.rect(338 - width // 2, y, width, 1, MAST)
        c.rect(338 - width // 2, y - 1, width, 1, "#52645f")
    c.line(337, 69, 328, 78, MAST)
    c.line(340, 69, 349, 78, MAST)
    c.rect(335, 62, 7, 4, INK)
    c.rect(336, 63, 5, 2, RED)
    c.rect(338, 63, 1, 1, WARM_LIGHT)
    c.rect(342, 58, 2, 2, WARM_LIGHT)
    c.rect(347, 52, 2, 2, WARM)
    c.line(345, 49, 355, 41, "#7f806d")
    c.line(346, 50, 356, 42, "#6e705f")
    c.poly([(307, 139), (316, 135), (322, 141), (315, 148), (307, 145)], MAST)
    c.rect(313, 143, 2, 6, MAST_LIGHT)
    c.rect(302, 149, 8, 6, WOOD_DARK)
    c.rect(303, 150, 6, 4, WOOD)
    c.rect(304, 150, 5, 1, WOOD_LIGHT)


def draw_wreck(c: Canvas) -> None:
    c.poly([(89, 325), (103, 319), (120, 323), (126, 333), (113, 342),
            (96, 340), (86, 333)], "#4c4435")
    c.poly([(93, 326), (104, 321), (117, 325), (119, 331), (109, 336),
            (97, 334)], WOOD_DARK)
    c.poly([(97, 327), (105, 323), (113, 326), (114, 330), (107, 332),
            (99, 330)], WOOD)
    c.line(98, 328, 108, 323, WOOD_LIGHT)
    for x in (98, 103, 109, 115):
        c.line(x, 325, x - 2, 338, WOOD_LIGHT)
    c.line(91, 337, 121, 333, "#6d5c42")
    c.rect(121, 336, 12, 2, "#5e523c")
    c.rect(124, 338, 2, 8, WOOD_DARK)
    c.rect(119, 323, 6, 2, CLOTH_LIGHT)
    for x, y, length in [(83, 345, 21), (98, 349, 13), (128, 350, 18)]:
        c.rect(x, y, length, 1, "#7c6a4b")
    for x, y in [(80, 352), (91, 354), (132, 345)]:
        c.rect(x, y, 5, 1, "#657454")


def draw_water_edge(c: Canvas) -> None:
    patches = [
        (74, 102, 18), (92, 82, 25), (129, 74, 18), (170, 55, 23),
        (222, 46, 14), (268, 47, 20), (313, 65, 14), (347, 84, 19),
        (380, 116, 13), (398, 154, 18), (410, 209, 14), (395, 260, 18),
        (380, 304, 15), (356, 350, 21), (321, 390, 19), (286, 416, 15),
        (232, 425, 24), (187, 420, 19), (144, 408, 14), (105, 387, 18),
        (70, 359, 15), (48, 312, 16), (44, 259, 13), (55, 201, 15), (66, 149, 18),
    ]
    for x, y, length in patches:
        c.rect(x, y, length, 1, FOAM)
        c.rect(x + 3, y + 1, max(2, length - 9), 1, "#7e9a8b")
        if length > 17:
            c.rect(x + length - 7, y - 1, 3, 1, "#dfdcb7")
    for x, y, length in [(15, 229, 28), (433, 72, 23), (408, 331, 17),
                         (91, 450, 30), (319, 450, 24), (10, 416, 19)]:
        c.rect(x, y, length, 1, "#547d7d")
        c.rect(x + 3, y + 2, max(3, length - 8), 1, "#37646a")


def draw_compass(c: Canvas) -> None:
    x, y = 56, 61
    c.rect(x - 13, y, 27, 1, "#65796b")
    c.rect(x, y - 13, 1, 27, "#65796b")
    c.rect(x - 6, y - 6, 13, 13, "#1d4144")
    c.rect(x - 5, y - 5, 11, 11, SEA_DARK)
    c.rect(x - 1, y - 11, 3, 7, WARM_LIGHT)
    c.rect(x, y - 13, 1, 3, WARM_LIGHT)
    c.rect(x - 2, y + 5, 5, 1, "#8f9279")
    c.rect(x - 1, y + 2, 1, 7, "#8f9279")
    c.rect(x - 3, y - 1, 1, 3, "#697e6e")
    c.rect(x + 3, y - 1, 1, 3, "#697e6e")
    c.rect(x, y - 18, 1, 6, "#9a9880")
    c.rect(x - 1, y - 17, 1, 2, "#9a9880")
    c.rect(x + 1, y - 17, 1, 3, "#9a9880")


def draw_frame(c: Canvas) -> None:
    border = "#5a6c60"
    light = "#839077"
    c.rect(8, 8, 464, 1, border)
    c.rect(8, 471, 464, 1, border)
    c.rect(8, 8, 1, 464, border)
    c.rect(471, 8, 1, 464, border)
    for x, y in [(8, 8), (471, 8), (8, 471), (471, 471)]:
        c.rect(x - 2, y - 2, 5, 1, light)
        c.rect(x - 2, y + 2, 5, 1, light)
        c.rect(x - 2, y - 2, 1, 5, light)
        c.rect(x + 2, y - 2, 1, 5, light)
    for x in range(32, 464, 32):
        c.rect(x, 12, 1, 3, "#546a61")
        c.rect(x, 465, 1, 3, "#546a61")
    for y in range(32, 464, 32):
        c.rect(12, y, 3, 1, "#546a61")
        c.rect(465, y, 3, 1, "#546a61")


def draw_title_island() -> Canvas:
    c = Canvas(480, 480)
    draw_sea(c)
    draw_island(c)
    draw_forest(c)
    draw_wreck(c)
    draw_camp(c)
    draw_station(c)
    draw_water_edge(c)
    draw_compass(c)
    draw_frame(c)
    return c


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output-dir", type=Path, default=Path(__file__).parent)
    output = parser.parse_args().output_dir
    output.mkdir(parents=True, exist_ok=True)
    draw_title_island().save(output / "title_island.svg")