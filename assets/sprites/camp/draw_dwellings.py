"""Top-down camp dwellings and field furniture, drawn in integer world pixels."""

import argparse
from pathlib import Path

from draw_camp import Canvas, INK, ROPE, SHADOW, WOOD, WOOD_DARK, WOOD_EDGE, WOOD_LIGHT


CLOTH = "#b5b396"
LINEN_LIGHT = "#d2cfad"
CANVAS_GREEN = "#788875"
FOLD = "#586b60"
FOUNDATION = "#788173"


def hut_floor() -> Canvas:
    c = Canvas(96, 96)
    # The heavy perimeter follows the solid cells. Front footings stop at both doors.
    c.rect(3, 4, 90, 88, INK)
    c.rect(4, 6, 88, 84, WOOD_DARK)
    for y in (8, 15, 51, 79, 85):
        c.rect(5, y, 86, 3, WOOD)
        c.rect(6, y, 83, 1, WOOD_LIGHT)
    for x in (5, 86):
        c.rect(x, 10, 5, 78, WOOD)
        c.rect(x, 11, 1, 75, WOOD_LIGHT)
    for x in (5, 18, 71, 83):
        c.poly([(x, 89), (x + 4, 87), (x + 8, 88), (x + 9, 93),
                (x + 2, 94), (x, 92)], SHADOW)
        c.rect(x + 2, 89, 5, 2, FOUNDATION)
    # Low-contrast floorboards keep the entire four-by-four interior readable.
    for row in range(8):
        y = 16 + 8 * row
        base = ["#aa936b", "#a48b65", "#ad956e"][row % 3]
        c.rect(16, y, 64, 8, WOOD_DARK)
        c.rect(16, y, 64, 7, base)
        c.rect(16, y, 64, 1, "#bca780")
        joint = 28 + ((row * 19) % 40)
        c.rect(joint, y + 1, 1, 6, "#847456")
        c.rect(joint + 2, y + 3, 2, 1, WOOD_LIGHT)
        c.rect(36 + ((row * 11) % 26), y + 5, 6, 1, "#a08964")
    # Frayed woven runner guides the eye into the room without occupying a cell.
    c.rect(35, 70, 26, 8, "#827c5c")
    c.rect(36, 71, 24, 6, "#98916c")
    for x in range(37, 61, 3):
        c.rect(x, 69, 1, 2, "#b5a87c")
        c.rect(x, 73, 1, 2, "#a99f78")
        c.rect(x, 77, 1, 2, "#b5a87c")
    c.rect(36, 72, 24, 1, "#7d8161")
    c.rect(32, 79, 32, 17, WOOD_DARK)
    for y in (80, 86, 92):
        c.rect(32, y, 32, 4, WOOD_LIGHT)
        c.rect(32, y, 32, 1, WOOD_EDGE)
    for x, y in [(8, 8), (83, 8), (8, 80), (83, 80), (25, 82), (64, 82)]:
        c.rect(x, y, 7, 8, INK)
        c.rect(x + 1, y, 5, 6, WOOD_LIGHT)
        c.rect(x + 2, y + 1, 3, 3, WOOD)
    # One actual bed, head to north, covering local cells (1,1) and (1,2).
    c.rect(16, 16, 16, 32, WOOD_DARK)
    c.rect(17, 18, 14, 28, CLOTH)
    c.rect(18, 18, 11, 6, LINEN_LIGHT)
    c.rect(19, 23, 10, 1, "#9e9d85")
    c.rect(17, 27, 14, 18, CANVAS_GREEN)
    c.rect(18, 27, 12, 2, "#9ca58a")
    c.rect(18, 39, 12, 2, FOLD)
    c.rect(17, 43, 13, 2, FOLD)
    for x in (16, 30):
        c.rect(x, 16, 2, 32, WOOD)
        c.rect(x, 16, 2, 3, WOOD_EDGE)
    # The rainwater tank is sealed and mounted to the east wall, off the floor.
    c.poly([(81, 23), (84, 21), (90, 22), (92, 25), (92, 42), (90, 45),
            (82, 44), (80, 41)], INK)
    c.rect(82, 24, 8, 17, "#63796c")
    c.rect(83, 24, 2, 16, "#8e9c83")
    c.rect(81, 27, 10, 2, WOOD_DARK)
    c.rect(81, 37, 10, 2, WOOD_DARK)
    c.rect(83, 22, 6, 3, WOOD_LIGHT)
    c.rect(80, 39, 3, 2, WOOD_EDGE)
    return c


def hut_roof() -> Canvas:
    c = Canvas(96, 96)
    # Front gable and wall outside the door cells; leave the two-board threshold exposed.
    c.poly([(4, 69), (46, 54), (92, 69), (92, 88), (4, 88)], WOOD_DARK)
    for x in list(range(6, 31, 6)) + list(range(65, 90, 6)):
        c.rect(x, 71, 4, 14, WOOD)
        c.rect(x + 1, 71, 1, 13, WOOD_LIGHT)
    c.rect(29, 76, 38, 12, INK)
    c.rect(29, 77, 3, 11, WOOD_LIGHT)
    c.rect(64, 77, 3, 11, WOOD_LIGHT)
    for x in (12, 72):
        c.rect(x, 75, 12, 7, INK)
        c.rect(x + 1, 75, 10, 2, "#777c62")
        c.rect(x + 1, 79, 10, 1, "#777c62")
        c.rect(x + 5, 75, 2, 6, WOOD_DARK)
    # Offset shingle courses follow each slope from the ridge to its eave.
    # Grain is sparse to preserve the broad light/dark roof silhouette at native size.
    for x in range(2, 94):
        distance = abs(x - 47)
        lift = distance // 4
        # Back hip covers the rear wall and corner posts when the roof is opaque.
        if lift:
            c.rect(x, 3, 1, lift + 1, "#747458" if x < 47 else "#64674e")
            c.rect(x, 3, 1, 1, "#958e6c")
            if (distance + 1) % 8 == 0:
                c.rect(x, 4, 1, lift - 1, "#565e49")
        course, step = divmod(distance, 9)
        left = x < 47
        palette = ["#9b8960", "#9f8d65", "#94835c"] if left else ["#726e50", "#787253", "#6b6a4c"]
        for v in range(64):
            y = 4 + lift + v
            tile, along = divmod(v + 6 * (course % 2), 13)
            shade = palette[(tile + 2 * course) % 3]
            if step == 8:
                shade = "#706547" if left else "#555a44"
            elif step == 0:
                shade = "#b4a077" if left else "#8a8461"
            elif along == 0:
                shade = "#897853" if left else "#616548"
            elif along == 4 + ((tile + course) % 3) and 2 <= step <= 4:
                shade = "#a8956e" if left else "#817b5b"
            c.rect(x, y, 1, 1, shade)
        c.rect(x, 2 + lift, 1, 2, WOOD_DARK)
        c.rect(x, 67 + lift, 1, 4, INK)
        c.rect(x, 67 + lift, 1, 1, WOOD_EDGE if left else WOOD)
    c.rect(45, 2, 5, 66, WOOD_DARK)
    c.rect(46, 2, 2, 65, "#b69d6e")
    for y in (8, 29, 51, 62):
        c.rect(44, y, 7, 2, "#797359")
        c.rect(45, y, 4, 1, ROPE)
    # Patched sailcloth is tacked against the windward slope.
    c.poly([(11, 27), (26, 23), (28, 36), (13, 41)], FOLD)
    c.poly([(11, 26), (25, 23), (27, 35), (13, 39)], "#a6aa87")
    c.line(13, 37, 24, 24, "#c0bea0")
    c.line(13, 27, 23, 25, "#bbb99a")
    for x, y in [(12, 27), (24, 24), (14, 37), (25, 34)]:
        c.rect(x, y, 2, 2, WOOD_DARK)
    # A short porch hood points to the door, with open shade underneath.
    c.poly([(28, 77), (46, 68), (67, 76), (66, 80), (29, 81)], INK)
    c.poly([(28, 77), (46, 68), (47, 76), (29, 79)], WOOD_LIGHT)
    c.poly([(46, 68), (67, 76), (65, 78), (47, 76)], WOOD)
    c.line(29, 77, 46, 69, WOOD_EDGE)
    return c


def medical_cot() -> Canvas:
    c = Canvas(32, 16)
    for x in (2, 27):
        c.rect(x, 1, 3, 15, WOOD_DARK)
        c.rect(x, 1, 2, 2, WOOD_EDGE)
    c.rect(1, 3, 30, 11, INK)
    c.rect(2, 3, 28, 9, CLOTH)
    c.rect(3, 3, 7, 7, LINEN_LIGHT)
    c.rect(3, 3, 1, 1, CLOTH)
    c.rect(9, 3, 1, 2, CLOTH)
    c.line(4, 9, 8, 10, "#8d9280")
    # Hide bolster and folded clean blanket, distinct from the built-in green bed.
    c.rect(11, 3, 17, 9, "#997b5a")
    c.rect(12, 4, 15, 6, "#c1ad84")
    c.rect(13, 4, 2, 6, "#e0d0a2")
    c.rect(22, 4, 2, 7, "#776e52")
    c.rect(25, 4, 1, 7, "#9d8c68")
    c.line(14, 9, 19, 6, "#b09c76")
    c.line(15, 10, 20, 7, "#cfc19a")
    c.rect(24, 3, 4, 8, "#8b9581")
    c.rect(26, 4, 1, 6, "#667c6f")
    c.rect(2, 12, 28, 1, WOOD_LIGHT)
    return c


def lookout() -> Canvas:
    c = Canvas(40, 40)
    # A raised open deck. The two sides show diagonal bracing below the railing.
    for x in (6, 27):
        c.rect(x, 13, 4, 20, INK)
        c.rect(x + 1, 14, 2, 17, WOOD)
    c.line(7, 31, 27, 22, WOOD_DARK)
    c.line(7, 30, 27, 21, WOOD_LIGHT)
    c.line(8, 22, 28, 31, WOOD_DARK)
    c.rect(4, 6, 28, 18, INK)
    for y in range(7, 22, 3):
        c.rect(5, y, 26, 2, WOOD_LIGHT if y % 2 else WOOD)
    c.rect(5, 5, 26, 2, WOOD_EDGE)
    c.rect(4, 6, 2, 15, WOOD_DARK)
    c.rect(29, 6, 2, 15, WOOD_DARK)
    for x in (5, 28):
        for y in (4, 20):
            c.rect(x, y, 3, 5, WOOD_DARK)
            c.rect(x, y, 3, 1, WOOD_EDGE)
            c.rect(x, y + 3, 3, 1, ROPE)
    c.rect(7, 21, 13, 2, WOOD_EDGE)
    # A small scrap-metal weather vane stands above the back rail.
    c.rect(25, 1, 2, 9, WOOD_DARK)
    c.rect(25, 2, 1, 6, WOOD_LIGHT)
    c.line(21, 2, 30, 2, "#89988c")
    c.poly([(20, 2), (24, 0), (23, 4)], "#afb5a0")
    c.rect(28, 1, 3, 3, "#738279")
    # Fixed, unpowered sighting plate, bolted to the upper rail.
    c.rect(12, 5, 8, 3, INK)
    c.rect(13, 5, 6, 2, "#9aa393")
    c.rect(16, 5, 1, 2, SHADOW)
    for x in (22, 29):
        c.line(x, 21, x - 4, 35, WOOD_DARK)
        c.line(x + 1, 21, x - 3, 35, WOOD_EDGE)
    for y, x in [(23, 23), (26, 22), (29, 21), (32, 20)]:
        c.rect(x, y, 6, 2, WOOD)
        c.rect(x, y, 6, 1, WOOD_LIGHT)
    return c


def _snare_body(c: Canvas, ox: int, state: int) -> None:
    c.poly([(4 + ox, 19), (9 + ox, 16), (18 + ox, 16), (24 + ox, 19),
            (22 + ox, 22), (13 + ox, 23), (4 + ox, 21)], SHADOW)
    c.poly([(4 + ox, 19), (9 + ox, 10), (12 + ox, 7), (13 + ox, 9),
            (9 + ox, 17), (7 + ox, 20)], WOOD_DARK)
    c.line(5 + ox, 18, 11 + ox, 8, WOOD_LIGHT)
    c.poly([(17 + ox, 8), (19 + ox, 7), (21 + ox, 12), (23 + ox, 20),
            (20 + ox, 22), (19 + ox, 15)], WOOD_DARK)
    c.line(18 + ox, 9, 21 + ox, 20, WOOD_LIGHT)
    c.line(8 + ox, 10, 18 + ox, 7, WOOD_DARK)
    c.line(8 + ox, 9, 18 + ox, 6, WOOD_EDGE)
    c.rect(9 + ox, 8, 3, 2, ROPE)
    if state == 0:
        # Idle: two loose coils rest beside the empty trigger ground.
        for dx, dy in [(0, 0), (-1, 2)]:
            c.line(12 + dx + ox, 10 + dy, 16 + dx + ox, 9 + dy, ROPE)
            c.line(16 + dx + ox, 9 + dy, 17 + dx + ox, 13 + dy, ROPE)
            c.line(17 + dx + ox, 13 + dy, 14 + dx + ox, 15 + dy, ROPE)
            c.line(14 + dx + ox, 15 + dy, 12 + dx + ox, 13 + dy, ROPE)
            c.line(12 + dx + ox, 13 + dy, 12 + dx + ox, 10 + dy, ROPE)
    elif state == 1:
        # Armed: taut trigger line, a low loop and one visible berry bait.
        c.line(11 + ox, 10, 21 + ox, 19, ROPE)
        c.line(21 + ox, 19, 18 + ox, 22, ROPE)
        c.line(18 + ox, 22, 14 + ox, 19, ROPE)
        c.line(14 + ox, 19, 16 + ox, 16, ROPE)
        c.rect(22 + ox, 20, 2, 2, "#b84f5a")
        c.rect(21 + ox, 19, 2, 1, "#9fbb75")
        c.rect(9 + ox, 20, 4, 1, WOOD_EDGE)
    else:
        # Catch: a cinched cord bundle; no animal or meat is implied by the art.
        c.poly([(13 + ox, 17), (18 + ox, 16), (22 + ox, 18), (23 + ox, 22),
                (19 + ox, 24), (14 + ox, 23), (12 + ox, 20)], WOOD_DARK)
        c.poly([(15 + ox, 18), (19 + ox, 17), (21 + ox, 20), (20 + ox, 23),
                (16 + ox, 23), (14 + ox, 21)], CLOTH)
        c.line(14 + ox, 20, 20 + ox, 22, ROPE)
        c.line(20 + ox, 18, 15 + ox, 22, ROPE)
        c.rect(10 + ox, 20, 3, 1, WOOD_EDGE)


def snare() -> Canvas:
    c = Canvas(84, 28)
    for state in range(3):
        _snare_body(c, state * 28, state)
    return c


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output-dir", type=Path, default=Path(__file__).parent)
    output = parser.parse_args().output_dir
    output.mkdir(parents=True, exist_ok=True)
    for name, draw in [("hut_floor", hut_floor), ("hut_roof", hut_roof), ("medical_cot", medical_cot),
                       ("lookout", lookout), ("snare", snare)]:
        draw().save(output / f"{name}.svg")
