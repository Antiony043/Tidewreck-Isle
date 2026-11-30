"""Original fixed-room pixel art. Regenerate with Python; no external dependencies."""

from pathlib import Path

ROOT = Path(__file__).parent
# Style, size and doors mirror existing visual footprints, never write layout data.
ROOMS = [
    ("forestry", 96, [(5, 3), (5, 4)], "#5b7055", "wood"),
    ("fishing", 112, [(2, 6), (3, 6)], "#9d624d", "wood"),
    ("clinic", 112, [(6, 1), (6, 2)], "#729999", "tile"),
    ("dispatch", 112, [(4, 6), (5, 6), (6, 3)], "#597780", "wood"),
    ("pump", 112, [(1, 6), (2, 6)], "#78846a", "concrete"),
    ("monitor", 112, [(1, 6), (2, 6)], "#697c62", "wood"),
    ("warehouse", 112, [(6, 2), (6, 3)], "#99674d", "concrete"),
    ("relay", 112, [(1, 6), (2, 6)], "#536e7a", "concrete"),
    ("quarters", 112, [(1, 6), (2, 6)], "#866d58", "wood"),
    ("toolroom", 96, [(5, 2), (5, 3), (2, 0)], "#747b70", "concrete"),
    ("sealed", 96, [(5, 1), (5, 2), (0, 0), (0, 1), (0, 4)], "#6a7b75", "tile"),
    ("observation", 112, [(1, 6), (2, 6)], "#697b7c", "wood"),
]


def tint(color, amount):
    rgb = [int(color[i:i + 2], 16) for i in (1, 3, 5)]
    return "#" + "".join(f"{max(0, min(255, c + amount)):02x}" for c in rgb)


class Canvas:
    def __init__(self, width, height):
        self.w, self.h = width, height
        self.pixels = {}

    def rect(self, x, y, w, h, color):
        for py in range(max(0, y), min(self.h, y + h)):
            for px in range(max(0, x), min(self.w, x + w)):
                if color is None:
                    self.pixels.pop((px, py), None)
                else:
                    self.pixels[px, py] = color

    def line(self, x1, y1, x2, y2, color):
        steps = max(abs(x2 - x1), abs(y2 - y1), 1)
        for step in range(steps + 1):
            self.rect(round(x1 + (x2 - x1) * step / steps), round(y1 + (y2 - y1) * step / steps), 1, 1, color)

    def poly(self, points, color):
        for y in range(max(0, min(p[1] for p in points)), min(self.h, max(p[1] for p in points) + 1)):
            cuts = []
            for (x1, y1), (x2, y2) in zip(points, points[1:] + points[:1]):
                if (y1 <= y < y2) or (y2 <= y < y1):
                    cuts.append(x1 + (y - y1) * (x2 - x1) / (y2 - y1))
            cuts.sort()
            for a, b in zip(cuts[::2], cuts[1::2]):
                self.rect(round(a), y, round(b) - round(a) + 1, 1, color)

    def save(self, name):
        paths = {}
        for y in range(self.h):
            x = 0
            while x < self.w:
                color = self.pixels.get((x, y))
                end = x + 1
                while end < self.w and self.pixels.get((end, y)) == color:
                    end += 1
                if color:
                    paths.setdefault(color, []).append(f"M{x} {y}h{end - x}v1H{x}z")
                x = end
        svg = [f'<svg xmlns="http://www.w3.org/2000/svg" width="{self.w}" height="{self.h}" shape-rendering="crispEdges">']
        svg += [f'<path fill="{color}" d="{"".join(parts)}"/>' for color, parts in paths.items()]
        (ROOT / name).write_text("".join(svg) + "</svg>\n", encoding="utf-8")


def floor(size, material, doors=()):
    c = Canvas(size, size)
    colors = {"wood": ("#655440", "#80674b"), "tile": ("#78837c", "#86928a"), "concrete": ("#666d66", "#747b70")}
    dark, light = colors[material]
    c.rect(0, 0, size, size, "#263a39")
    c.rect(1, 1, size - 2, size - 2, dark)
    step = 8 if material == "wood" else 16
    for y in range(1, size, step):
        for x in range(1, size, 16):
            base = light if (x // 16 + y // step) % 3 else dark
            c.rect(x, y, 15, step - 1, base)
            c.rect(x, y, 15, 1, tint(base, 9))
            if material == "wood":
                c.line(x + 3, y + 4, x + 9, y + 4, tint(base, -8))
                c.rect(x + 1, y + 2, 1, 1, "#4b4a3b")
            elif material == "concrete" and (x * 3 + y) % 7 == 0:
                c.line(x + 2, y + 7, x + 6, y + 10, "#59645f")
    # Muted window reflection, globally affected by the game's actual daylight tint.
    c.poly([(size - 35, 19), (size - 20, 19), (size - 29, 44), (size - 49, 44)], tint(light, 10))
    c.rect(16, 16, size - 32, 2, "#394b44")
    c.rect(16, 18, 2, size - 34, "#4b5548")
    for dx, dy in doors:
        x, y = dx * 16, dy * 16
        c.rect(x, y, 16, 16, "#344641")
        if dx == size // 16 - 1:
            c.rect(x + 12, y, 4, 16, light)
        elif dx == 0:
            c.rect(x, y, 4, 16, light)
        elif dy == size // 16 - 1:
            c.rect(x, y + 12, 16, 4, light)
        else:
            c.rect(x, y, 16, 4, light)
    return c


def cabinet(c, x, y, color="#7f8e82", medical=False):
    c.rect(x, y, 20, 14, "#233b3c")
    c.rect(x + 1, y + 1, 18, 11, color)
    c.rect(x + 2, y + 2, 7, 8, tint(color, 19))
    c.rect(x + 10, y + 2, 7, 8, tint(color, -12))
    c.rect(x + 8, y + 6, 1, 2, "#d6cfac")
    c.rect(x + 11, y + 6, 1, 2, "#d6cfac")
    if medical:
        cross(c, x + 2, y + 2, 7, "#b96f58")


def cross(c, x, y, size, color):
    third = max(1, size // 3)
    c.rect(x + third, y, third, size, color)
    c.rect(x, y + third, size, third, color)


def desk(c, x, y, width=30):
    c.rect(x, y + 2, width, 12, "#293d3c")
    c.rect(x + 1, y + 1, width - 2, 9, "#a17b50")
    c.rect(x + 2, y + 2, width - 4, 2, "#c1a16b")
    c.rect(x + 3, y + 10, 3, 3, "#685542")
    c.rect(x + width - 6, y + 10, 3, 3, "#685542")
    c.rect(x + 8, y + 3, 9, 5, "#d8d0a6")
    c.line(x + 10, y + 5, x + 15, y + 5, "#72866a")


def structure(size, doors, material, style):
    c = Canvas(size, size)
    wood = material == "wood"
    wall = "#a28d6c" if wood else ("#b7b9a0" if style == 2 else "#8b9486")
    for x, y, w, h in [(0, 0, size, 16), (0, size - 16, size, 16), (0, 0, 16, size), (size - 16, 0, 16, size)]:
        c.rect(x, y, w, h, "#263e3d")
        c.rect(x + 1, y + 1, w - 2, h - 2, wall)
    for y in range(3, size - 2, 5 if wood else 8):
        if y < 16 or y >= size - 16:
            c.line(1, y, size - 2, y, tint(wall, -23))
        else:
            c.line(1, y, 14, y, tint(wall, -23))
            c.line(size - 15, y, size - 2, y, tint(wall, -23))
    c.rect(2, 13, size - 4, 3, "#485347")
    c.rect(2, size - 5, size - 4, 3, "#515b4b")
    for x in [2, size - 6]:
        c.rect(x, 2, 4, size - 4, "#566050")
        c.rect(x, 2, 1, size - 4, tint(wall, 15))
    # Wall-mounted furnishing occupies existing solid wall cells, preserving floor use.
    if style in (0, 1, 3, 5, 9, 11):
        desk(c, 20, 1)
        if style == 1:
            c.line(23, 2, 45, 10, "#394e4d")
            c.rect(37, 4, 2, 6, "#d9cfaa")
        elif style in (3, 5, 9, 11):
            c.rect(29, 1, 12, 7, "#2b4448")
            c.rect(31, 2, 8, 4, "#92b8ae")
            c.rect(34, 8, 3, 2, "#394f4e")
    elif style in (2, 8):
        c.rect(20, 1, 32, 14, "#3d5552")
        c.rect(21, 2, 30, 11, "#a3b2a0" if style == 2 else "#718477")
        c.rect(23, 3, 7, 8, "#e0ddbd")
        c.rect(31, 4, 17, 7, "#c8cfb5" if style == 2 else "#8da293")
        c.rect(21, 13, 3, 2, "#59665b")
        c.rect(48, 13, 3, 2, "#59665b")
    elif style in (4, 7):
        cabinet(c, 20, 1, "#738787")
        c.line(45, 3, 59, 3, "#c3b98a")
        c.line(59, 3, 59, 14, "#c3b98a")
        c.rect(48, 5, 6, 7, "#3c585c")
    else:
        cabinet(c, 20, 1, "#9b8d6d" if style == 6 else "#7d9391", style == 10)
        cabinet(c, 42, 1, "#756f55")
    # Glazed window and timber/steel framing; not an invented usable light source.
    x = size - 38
    c.rect(x, 3, 19, 10, "#344b4e")
    c.rect(x + 2, 5, 15, 6, "#749b9b")
    c.rect(x + 3, 5, 4, 2, "#b5c8af")
    c.rect(x + 9, 4, 1, 8, "#b3b49a")
    c.rect(x - 1, 13, 21, 2, "#c3b18b")
    # Exterior purpose plaque remains on the front/east facade below the eaves.
    east = [(dx, dy) for dx, dy in doors if dx == size // 16 - 1]
    if east:
        sx, sy, sw, sh = size - 8, min(size - 13, (max(dy for _, dy in east) + 1) * 16 + 3), 7, 9
    else:
        south = [dx for dx, dy in doors if dy == size // 16 - 1]
        sx, sy, sw, sh = (min(size - 20, (max(south) + 1) * 16 + 5) if south else 20), size - 11, 12, 8
    c.rect(sx, sy, sw, sh, "#354d49")
    c.rect(sx + 1, sy + 1, sw - 2, sh - 2, "#d2c69d")
    if style == 2:
        cross(c, sx + 2, sy + 2, 4, "#b26b54")
    elif style == 7:
        c.line(sx + 6, sy + 1, sx + 3, sy + 4, "#8a7049")
        c.line(sx + 3, sy + 4, sx + 7, sy + 4, "#8a7049")
        c.line(sx + 7, sy + 4, sx + 4, sy + 6, "#8a7049")
    else:
        c.rect(sx + 2, sy + 3, max(1, sw - 4), 1, "#748365")
    south_doors = [dx for dx, dy in doors if dy == size // 16 - 1]
    for wx in (18, size - 36):
        if any(wx < (dx + 1) * 16 and wx + 14 > dx * 16 for dx in south_doors):
            continue
        c.rect(wx, size - 10, 14, 7, "#344b4b")
        c.rect(wx + 1, size - 9, 12, 4, "#779996")
        c.rect(wx + 2, size - 9, 4, 1, "#b7c8ad")
        c.rect(wx + 6, size - 10, 1, 6, "#c0b48d")
        c.rect(wx - 1, size - 3, 16, 1, "#b3a47e")
    for dx, dy in doors:
        c.rect(dx * 16, dy * 16, 16, 16, None)
    return c


def roof(size, doors, color, style):
    c = Canvas(size, size)
    side = size - 15
    front = size - 28
    ridge = (side + 2) // 2
    industrial = style in (4, 7, 9, 10)
    wood = style in (0, 1, 3, 5, 8, 11)
    wall = "#a18b60" if wood else ("#c2c5ae" if style == 2 else "#8d9c8d")
    if style == 6:
        wall = "#a48b67"
    c.rect(0, 0, size, front, tint(color, -19))
    # Exterior faces share the roof cutaway, leaving the original interior walls intact.
    c.rect(2, front, side - 2, size - front, "#263e3b")
    c.rect(4, front + 1, side - 6, size - front - 5, wall)
    c.poly([(side, 16), (size - 2, 7), (size - 2, size - 6), (side, size - 1)], tint(wall, -28))
    c.rect(side, 17, 2, size - 20, tint(wall, -9))
    c.rect(2, size - 5, side - 1, 4, "#3b5149")
    c.line(5, size - 5, side - 3, size - 5, "#bbad86")
    for y in range(front + 5, size - 5, 5 if wood else 9):
        c.line(5, y, side - 4, y, tint(wall, -17))
        c.line(side + 2, y, size - 3, y - 6, tint(wall, -40))
    for x in [5, side - 6]:
        c.rect(x, front + 1, 3, size - front - 6, "#5c6248" if wood else "#687d72")
        c.rect(x, front + 1, 1, size - front - 6, tint(wall, 21))
    south = [dx for dx, dy in doors if dy == size // 16 - 1]
    for wx in (16, side - 31):
        if any(wx < (dx + 1) * 16 and wx + 19 > dx * 16 for dx in south):
            continue
        c.rect(wx - 2, front + 4, 22, 15, "#40534b")
        c.rect(wx - 1, front + 3, 21, 13, "#d0c39c")
        c.rect(wx + 1, front + 5, 17, 9, "#385956")
        c.rect(wx + 2, front + 5, 15, 5, "#769c95")
        c.rect(wx + 3, front + 5, 5, 2, "#b0c5aa")
        c.rect(wx + 9, front + 4, 1, 11, "#d0c39c")
        c.rect(wx - 3, front + 17, 24, 2, "#b9ad83")
        c.rect(wx - 2, front + 19, 22, 1, "#4b5e4e")
    if not industrial:
        pitch = 10 if style == 2 else 18
        top = 6 if style == 2 else 2
        c.poly([(1, 0), (ridge, top), (1, top + pitch)], tint(color, 22))
        c.poly([(ridge, top), (side + 1, 0), (side + 1, top + pitch)], tint(color, -2))
        c.poly([(2, front), (ridge, front - pitch), (side, front)], tint(wall, 7))
        c.line(4, front - 1, ridge, front - pitch + 1, "#4b5a43")
        c.line(ridge, front - pitch + 1, side - 2, front - 1, "#4b5a43")
        c.rect(ridge - 1, front - pitch + 4, 3, pitch - 3, "#6c7051")
        c.poly([(1, top + pitch), (ridge, top), (ridge, front - pitch), (1, front)], tint(color, 13))
        c.poly([(ridge, top), (side + 1, top + pitch), (side + 1, front), (ridge, front - pitch)], tint(color, -25))
        for k in range(4, front - top - pitch, 6):
            c.line(2, top + pitch + k, ridge - 1, top + k, tint(color, -6))
            c.line(3, top + pitch + k + 1, ridge - 2, top + k + 1, tint(color, 24))
            c.line(ridge + 2, top + k, side, top + pitch + k, tint(color, -40))
            c.line(ridge + 2, top + k + 1, side - 1, top + pitch + k + 1, tint(color, -13))
        for x in range(9, side, 11):
            if x < ridge:
                offset = round(pitch * (ridge - x) / (ridge - 1))
                c.line(x, top + offset + 2, x, front - pitch + offset - 2, tint(color, -1))
            else:
                offset = round(pitch * (x - ridge) / (side - ridge))
                c.line(x, top + offset + 2, x, front - pitch + offset - 2, tint(color, -32))
        for width in range(3):
            c.line(1, front + width, ridge, front - pitch + width, "#2a4039")
            c.line(ridge, front - pitch + width, side + 2, front + width, "#243d37")
        c.line(1, front - 1, ridge, front - pitch - 1, tint(color, 26))
        c.line(ridge, front - pitch - 1, side + 1, front - 1, tint(color, -4))
        c.rect(ridge - 1, top, 3, front - pitch - top + 1, "#c4b88c" if style == 0 else tint(color, 35))
        c.rect(ridge + 2, top + 2, 1, front - pitch - top - 1, "#364e3c")
        if style in (0, 1, 8):
            c.rect(side - 26, 16, 14, 19, "#354d40")
            c.rect(side - 27, 11, 13, 19, "#8d8060")
            c.rect(side - 26, 12, 3, 16, "#b9a279")
            for y in range(13, 28, 4):
                c.line(side - 25, y, side - 15, y, "#5e6950")
            c.rect(side - 29, 9, 17, 4, "#bdb08a")
            c.rect(side - 26, 9, 10, 2, "#344a3e")
    else:
        c.rect(1, 3, side + 2, front - 2, "#2b4543")
        c.rect(5, 7, side - 6, front - 11, color)
        for y in range(10, front - 5, 12):
            c.line(6, y, side - 3, y, tint(color, -13))
        for x in range(10, side - 3, 14):
            c.line(x, 8, x, front - 6, tint(color, 5))
        c.rect(2, 2, side, 4, tint(color, 31))
        c.rect(2, 6, 4, front - 3, tint(color, 7))
        c.rect(side - 3, 7, 6, front - 4, tint(color, -29))
        c.rect(2, front - 5, side + 1, 6, "#344f48")
        c.rect(2, front - 5, side, 2, tint(color, 26))
        # Raised roof ventilation equipment has a top, side and cast shadow.
        c.rect(23, 25, 32, 24, "#344d47")
        c.rect(18, 14, 29, 21, "#9aab98")
        c.poly([(47, 14), (53, 20), (53, 41), (47, 35)], "#536d64")
        c.rect(18, 35, 29, 7, "#657f72")
        c.rect(20, 16, 24, 15, "#3f5b59")
        for x in range(23, 43, 4):
            c.rect(x, 17, 1, 12, "#afbd9f")
        if style == 4:
            c.rect(59, 14, 4, 30, "#506d60")
            c.rect(60, 14, 1, 28, "#b6b692")
            c.rect(60, 40, 17, 4, "#829478")
    if style == 2:
        c.rect(16, 25, 22, 20, "#d5d8bb")
        cross(c, 20, 28, 15, "#af6b55")
    if style in (3, 5, 7, 11):
        ax = side - 16
        c.rect(ax + 3, 11, 5, 6, "#3e554d")
        c.rect(ax + 4, 1, 2, 15, "#c1b78d")
        c.line(ax, 3, ax + 11, 3, "#d1c5a0")
        c.line(ax + 2, 8, ax + 9, 8, "#d1c5a0")
    if style == 11:
        c.poly([(17, 24), (38, 14), (38, 45), (16, 55)], "#3e5752")
        c.poly([(19, 25), (36, 17), (36, 44), (18, 52)], "#a1a78a")
        c.line(18, 30, 36, 43, "#d1bb8a")
        c.line(19, 48, 36, 23, "#d1bb8a")
    # Real door groups get an open cavity and an overhead rain hood in each facing.
    for edge in ("south", "east", "north", "west"):
        selected = sorted(d[0] if edge in ("south", "north") else d[1] for d in doors
                          if (edge == "south" and d[1] == size // 16 - 1)
                          or (edge == "north" and d[1] == 0)
                          or (edge == "east" and d[0] == size // 16 - 1)
                          or (edge == "west" and d[0] == 0))
        groups = []
        for cell in selected:
            if groups and cell == groups[-1][-1] + 1:
                groups[-1].append(cell)
            else:
                groups.append([cell])
        for group in groups:
            start, length = group[0] * 16, len(group) * 16
            trim = "#baab7d" if wood else "#b4c4ac"
            if edge == "south":
                c.rect(start - 2, front + 2, length + 4, size - front - 2, "#34463c")
                c.rect(start, front + 4, length, size - front - 4, "#263c35")
                c.rect(start - 2, front + 2, 2, size - front - 3, trim)
                c.rect(start + length, front + 2, 2, size - front - 3, trim)
                c.rect(start - 4, front - 2, length + 8, 6, "#2b433b")
                c.rect(start - 3, front - 4, length + 6, 4, tint(color, 25))
                c.rect(start - 3, front - 4, length + 6, 1, "#c3bd94")
            elif edge == "east":
                c.rect(size - 18, start - 3, 17, length + 6, "#293f37")
                c.rect(size - 17, start - 3, 15, 2, trim)
                c.rect(size - 17, start + length + 1, 15, 2, trim)
                c.rect(size - 22, start - 4, 6, length + 8, "#2b433b")
                c.rect(size - 23, start - 4, 4, length + 7, tint(color, 19))
                c.rect(size - 23, start - 4, 1, length + 7, "#c1b78d")
            elif edge == "north":
                c.rect(start - 2, 12, length + 4, 6, "#2f473d")
                c.rect(start - 2, 12, length + 4, 2, trim)
            else:
                c.rect(12, start - 2, 6, length + 4, "#2f473d")
                c.rect(12, start - 2, 2, length + 4, trim)
    for dx, dy in doors:
        c.rect(dx * 16, dy * 16, 16, 16, None)
    return c


def anchor(style):
    c = Canvas(32, 32)
    c.rect(3, 25, 26, 4, "#344b45")
    if style in (2, 6, 8, 10):
        cabinet(c, 6, 6, "#a9b69e" if style == 2 else "#7d8e79", style in (2, 10))
        c.rect(6, 20, 20, 6, "#5d7065")
        c.rect(8, 21, 7, 4, "#9faaa0")
        c.rect(17, 21, 7, 4, "#899a85")
        if style == 6:
            c.rect(9, 8, 2, 7, "#e1d0a1")
            c.rect(9, 6, 7, 3, "#41565b")
    elif style in (4, 7):
        c.rect(4, 8, 24, 19, "#30494b")
        c.rect(5, 7, 22, 17, "#829990")
        c.rect(7, 9, 18, 10, "#37595d")
        c.rect(9, 11, 6, 5, "#789b8e")
        c.rect(17, 10, 6, 1, "#d3c897")
        c.rect(17, 13, 5, 1, "#a2b59a")
        c.rect(9, 21, 2, 2, "#c7bb86")
        c.rect(14, 21, 2, 2, "#3c5657")
        c.rect(20, 21, 2, 2, "#b58361")
    else:
        desk(c, 2, 11, 28)
        if style in (3, 5):
            c.rect(15, 6, 11, 10, "#293f44")
            c.rect(17, 8, 7, 5, "#85aaa5")
            c.rect(18, 16, 4, 2, "#445950")
        elif style == 1:
            c.line(8, 6, 25, 18, "#435d5d")
            c.rect(7, 6, 6, 2, "#dfcc8e")
        elif style == 9:
            c.rect(16, 8, 10, 7, "#a9b8ac")
            c.rect(19, 10, 4, 3, "#456265")
        elif style == 11:
            c.rect(18, 7, 3, 8, "#c4b88f")
            c.rect(13, 6, 12, 4, "#4c6c70")
    return c


def main():
    atlas = Canvas(32 * 12, 32)
    for style, (name, size, doors, color, material) in enumerate(ROOMS):
        floor(size, material, doors).save(f"{name}_floor.svg")
        structure(size, doors, material, style).save(f"{name}_structure.svg")
        roof(size, doors, color, style).save(f"{name}_roof.svg")
        for (x, y), color in anchor(style).pixels.items():
            atlas.pixels[x + style * 32, y] = color
    atlas.save("interior_anchors.svg")


if __name__ == "__main__":
    main()
