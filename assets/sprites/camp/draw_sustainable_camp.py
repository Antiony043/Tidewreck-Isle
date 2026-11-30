"""Original sustainable-camp pixel art; standard-library SVG output."""

import argparse
from pathlib import Path

from draw_camp import (
    Canvas,
    FIBER_DARK,
    INK,
    ROPE,
    SHADOW,
    WOOD,
    WOOD_DARK,
    WOOD_EDGE,
    WOOD_LIGHT,
)


SOIL = "#68533c"
SOIL_DARK = "#493f32"
LEAF_DARK = "#465e3e"
LEAF = "#6d8549"
LEAF_LIGHT = "#a2ac65"


def barrel(state: int) -> Canvas:
    """Collect empty/water, evaporate empty/seawater, then salt ready."""
    c = Canvas(32, 32)
    c.poly([(7, 13), (10, 9), (23, 9), (27, 14), (27, 22),
            (24, 27), (10, 27), (6, 23), (6, 16)], SHADOW)
    c.poly([(7, 11), (11, 7), (22, 7), (26, 11), (27, 17),
            (25, 23), (21, 26), (12, 26), (7, 22), (5, 17)], INK)
    # Short south-facing depth, not a tall front-view or an iron-banded cask.
    c.poly([(7, 16), (25, 16), (25, 22), (21, 25), (12, 25),
            (8, 22)], WOOD_DARK)
    c.rect(10, 20, 3, 4, WOOD)
    c.rect(14, 21, 3, 4, WOOD_LIGHT)
    c.rect(18, 21, 2, 4, WOOD)
    c.rect(22, 19, 2, 4, WOOD)
    c.line(9, 21, 13, 24, ROPE)
    c.line(13, 24, 21, 24, ROPE)
    c.line(21, 24, 24, 21, FIBER_DARK)
    # The round stave rim and its unchanged inner well are seen from above.
    c.poly([(7, 11), (11, 7), (21, 7), (25, 11), (26, 16),
            (23, 21), (19, 23), (12, 22), (7, 18), (6, 14)], WOOD)
    c.poly([(8, 11), (11, 8), (21, 8), (24, 11), (25, 16),
            (22, 20), (19, 22), (12, 21), (8, 17), (7, 14)], WOOD_LIGHT)
    c.line(11, 8, 20, 8, WOOD_EDGE)
    c.line(8, 11, 8, 15, WOOD_EDGE)
    c.line(23, 11, 24, 15, WOOD_DARK)
    c.line(12, 21, 20, 21, WOOD_DARK)
    for x, y in [(11, 8), (17, 8), (23, 11), (24, 17), (20, 21),
                 (13, 20), (8, 16)]:
        c.rect(x, y, 1, 2, WOOD_DARK)
    c.poly([(10, 12), (12, 10), (20, 10), (23, 13), (23, 17),
            (20, 20), (13, 20), (10, 17)], WOOD_DARK)
    c.poly([(11, 13), (13, 11), (20, 11), (22, 13), (22, 17),
            (19, 19), (13, 19), (11, 17)], "#424737")
    if state in (0, 2):
        c.poly([(13, 14), (20, 14), (22, 17), (19, 19),
                (13, 19), (11, 17)], "#766746")
        c.line(14, 15, 14, 18, WOOD_DARK)
        c.line(18, 15, 19, 18, WOOD_DARK)
        c.rect(13, 15, 5, 1, "#9d8a5a")
    elif state in (1, 3):
        # Water is qualitative, never a claimed exact fill level or an outlet flow.
        c.poly([(12, 12), (20, 12), (22, 14), (22, 17), (19, 19),
                (13, 19), (11, 17), (11, 14)], "#395c57")
        c.poly([(13, 12), (20, 12), (22, 14), (21, 17),
                (18, 18), (12, 17), (11, 14)], "#547e72")
        c.rect(13, 13, 5, 1, "#a0b9a0")
        c.rect(12, 14, 2, 1, "#7fa591")
        c.rect(19, 16, 2, 1, "#779b83")
        if state == 3:
            c.rect(17, 14, 3, 1, "#b4ae7a")
            c.rect(14, 17, 3, 1, "#8d9b75")
    else:
        c.poly([(12, 14), (20, 14), (22, 17), (19, 19),
                (13, 19), (11, 17)], "#8b7c52")
        # The actual salt harvest is four; no blue pool remains when ready.
        for x, y in [(12, 14), (17, 13), (14, 17), (19, 17)]:
            c.poly([(x, y + 1), (x + 1, y), (x + 3, y + 1),
                    (x + 2, y + 2), (x, y + 2)], "#b4b49a")
            c.rect(x + 1, y, 1, 1, "#f0e9cd")
            c.rect(x, y + 1, 2, 1, "#d8d5b8")
    if state < 2:
        # Cloth from the actual recipe forms a lashed rain-catching fold.
        c.poly([(5, 4), (11, 5), (15, 8), (13, 11), (8, 9),
                (4, 8)], "#747d5a")
        c.poly([(5, 4), (10, 5), (14, 8), (12, 9), (7, 7),
                (4, 7)], "#b6b38a")
        c.line(5, 4, 10, 5, "#d0c89c")
        c.line(6, 6, 12, 8, "#8d9670")
        c.rect(12, 9, 2, 2, "#646f51")
        c.line(4, 7, 7, 12, FIBER_DARK)
    else:
        # Rolled cloth exposes the top for sunlight in salt mode.
        c.rect(5, 5, 10, 4, "#666f51")
        c.rect(5, 5, 9, 2, "#b9b58a")
        c.rect(6, 5, 7, 1, "#d0c89c")
        c.rect(7, 5, 1, 4, ROPE)
        c.rect(12, 5, 1, 4, ROPE)
        c.rect(5, 7, 2, 1, "#929b70")
    # Wooden plug, lash knots and a low contact edge stay fixed in all states.
    c.rect(19, 23, 4, 2, WOOD_DARK)
    c.rect(20, 23, 3, 1, WOOD_EDGE)
    c.rect(22, 24, 1, 2, WOOD)
    c.rect(7, 11, 2, 2, ROPE)
    c.rect(24, 14, 2, 2, FIBER_DARK)
    c.rect(24, 14, 1, 1, ROPE)
    return c


def fish_trap(state: int) -> Canvas:
    """Idle, baited deployment, or an opaque collection bag of unknown contents."""
    c = Canvas(32, 32)
    c.poly([(5, 14), (10, 10), (23, 10), (28, 14), (28, 20),
            (23, 24), (9, 24), (4, 20)], "#37514a")
    c.poly([(5, 13), (10, 9), (22, 9), (27, 13), (28, 18),
            (24, 22), (10, 23), (5, 20), (3, 16)], INK)
    c.poly([(6, 13), (10, 10), (22, 10), (26, 13), (27, 18),
            (23, 21), (10, 22), (6, 19), (4, 16)], WOOD)
    c.poly([(7, 14), (11, 11), (21, 11), (25, 14), (25, 18),
            (22, 20), (10, 20), (6, 17)], "#3d5141")
    c.poly([(10, 12), (21, 12), (24, 14), (24, 18), (21, 19),
            (10, 19), (7, 16)], "#596449")
    # Crossed reed strands, closed tail hoops and inward funnel mouth.
    for x in (10, 14, 18, 22):
        c.line(x, 11, x - 1, 19, WOOD_DARK)
        c.line(x + 1, 11, x, 19, WOOD_LIGHT)
        c.rect(x, 12, 1, 1, WOOD_EDGE)
    for y in (14, 17):
        c.line(8, y, 24, y, FIBER_DARK)
        c.line(9, y - 1, 23, y - 1, "#9b9c6a")
    c.poly([(5, 13), (8, 14), (10, 16), (8, 18), (5, 19),
            (4, 16)], WOOD_DARK)
    c.poly([(5, 14), (7, 15), (8, 16), (6, 17), (5, 17)], "#293f37")
    c.line(5, 12, 4, 16, ROPE)
    c.line(4, 16, 6, 20, WOOD_LIGHT)
    c.line(24, 12, 26, 15, WOOD_EDGE)
    c.line(26, 15, 25, 19, WOOD_DARK)
    c.line(9, 21, 22, 21, ROPE)
    c.rect(10, 20, 1, 3, FIBER_DARK)
    c.rect(21, 19, 1, 3, FIBER_DARK)
    # A small wooden float is lashed to the same northern anchor.
    c.rect(22, 3, 5, 3, WOOD_DARK)
    c.rect(22, 3, 4, 2, WOOD_LIGHT)
    c.rect(23, 3, 2, 1, WOOD_EDGE)
    c.rect(24, 3, 1, 3, ROPE)
    if state == 0:
        c.line(24, 6, 25, 8, ROPE)
        c.line(25, 8, 21, 9, ROPE)
        c.line(21, 9, 21, 7, ROPE)
        c.line(21, 7, 24, 7, FIBER_DARK)
        c.rect(16, 16, 3, 1, "#74805a")
    elif state == 1:
        c.line(24, 6, 22, 10, ROPE)
        c.line(22, 10, 18, 14, ROPE)
        c.rect(15, 14, 5, 4, WOOD_DARK)
        c.rect(16, 14, 3, 3, "#8c7750")
        c.line(16, 14, 18, 17, "#b5aa7a")
        c.rect(17, 13, 1, 2, ROPE)
        c.rect(14, 18, 7, 1, FIBER_DARK)
    else:
        # Catch count also includes rotten output. Keep all contents opaque.
        c.line(24, 6, 24, 10, ROPE)
        c.line(24, 10, 21, 13, ROPE)
        c.poly([(15, 15), (23, 14), (28, 18), (28, 23),
                (24, 27), (17, 27), (13, 23), (13, 19)], INK)
        c.poly([(16, 16), (23, 15), (27, 19), (26, 23),
                (23, 26), (17, 25), (14, 22), (14, 19)], FIBER_DARK)
        c.poly([(16, 17), (22, 16), (25, 19), (24, 23),
                (18, 24), (15, 21)], "#81866a")
        for x1, y1, x2, y2 in [(16, 17, 24, 23), (14, 20, 21, 25),
                               (20, 16, 15, 22), (24, 18, 19, 25)]:
            c.line(x1, y1, x2, y2, "#a4a17b")
        c.rect(23, 14, 2, 3, ROPE)
        c.rect(24, 15, 2, 1, WOOD_LIGHT)
        c.line(16, 25, 22, 26, "#4d6148")
    return c


def garden_bed() -> Canvas:
    c = Canvas(32, 32)
    c.rect(2, 3, 29, 28, SHADOW)
    c.rect(1, 1, 30, 29, INK)
    c.rect(3, 3, 26, 25, SOIL_DARK)
    # Four real planting holes align with WorldView's unchanged child offsets.
    for ox, oy in [(4, 3), (17, 3), (4, 16), (17, 16)]:
        c.rect(ox, oy + 1, 12, 11, SOIL)
        c.rect(ox + 1, oy + 1, 10, 1, "#836745")
        c.rect(ox, oy + 10, 11, 1, "#554832")
        for dx, dy, width in [(1, 3, 3), (6, 2, 2), (3, 6, 4),
                               (8, 8, 2), (1, 9, 2)]:
            c.rect(ox + dx, oy + dy, width, 1, "#755e40")
        c.rect(ox + 8, oy + 5, 2, 1, "#9d8053")
    # Irregular rough rails, not a factory planter with metal fasteners.
    c.rect(1, 1, 30, 3, WOOD_DARK)
    c.rect(2, 1, 28, 1, WOOD_EDGE)
    c.rect(3, 2, 25, 1, WOOD_LIGHT)
    c.rect(1, 3, 3, 25, WOOD_DARK)
    c.rect(1, 4, 1, 23, WOOD_LIGHT)
    c.rect(29, 3, 2, 26, WOOD_DARK)
    c.rect(29, 4, 1, 22, WOOD)
    c.rect(2, 28, 28, 2, WOOD_DARK)
    c.rect(3, 28, 25, 1, WOOD_LIGHT)
    c.rect(15, 4, 2, 24, "#514a35")
    c.rect(4, 15, 24, 1, "#514a35")
    c.rect(6, 2, 4, 1, "#8b7551")
    c.rect(22, 29, 4, 1, "#6a5e42")
    for x, y in [(1, 1), (28, 1), (1, 27), (28, 27)]:
        c.rect(x, y, 3, 3, WOOD)
        c.line(x, y, x + 2, y + 2, ROPE)
        c.rect(x + 1, y, 1, 2, "#d0c092")
    return c


def crop(stage: int) -> Canvas:
    """GardenBed enum: EMPTY, SPROUT, DRY, LEAVES, RIPE, ROTTEN."""
    c = Canvas(12, 12)
    if stage == 0:
        return c
    # Four plants in each hole agree with the actual four-root ripe harvest.
    for x, y in [(3, 3), (8, 3), (3, 8), (8, 8)]:
        if stage == 1:
            c.rect(x, y + 1, 1, 2, LEAF_DARK)
            c.rect(x - 1, y, 2, 1, LEAF)
            c.rect(x + 1, y - 1, 2, 1, LEAF)
            c.rect(x - 1, y, 1, 1, LEAF_LIGHT)
            c.rect(x + 1, y - 1, 1, 1, "#bac17e")
        elif stage == 2:
            c.rect(x, y, 1, 3, "#7e794b")
            c.line(x - 2, y + 1, x, y, "#9c9561")
            c.line(x, y, x + 2, y + 2, "#9c9561")
            c.rect(x - 2, y + 2, 1, 1, "#746b42")
            c.rect(x + 2, y + 3, 1, 1, "#746b42")
            c.rect(x - 1, y + 3, 2, 1, "#a38c58")
        elif stage == 3:
            c.rect(x, y, 1, 3, LEAF_DARK)
            c.poly([(x - 2, y - 1), (x, y - 1), (x + 1, y + 1),
                    (x, y + 2), (x - 2, y + 1)], LEAF)
            c.poly([(x + 1, y), (x + 2, y - 2), (x + 3, y - 2),
                    (x + 3, y), (x + 1, y + 2)], LEAF)
            c.rect(x - 1, y - 1, 1, 2, LEAF_LIGHT)
            c.rect(x + 2, y - 2, 1, 2, "#b1b571")
        elif stage == 4:
            # Distinct shoulders and one-pixel tips: four, never one giant root.
            c.rect(x - 1, y + 1, 3, 2, "#986f48")
            c.rect(x, y + 3, 1, 1, "#986f48")
            c.rect(x - 1, y + 1, 2, 1, "#e0b77d")
            c.rect(x, y + 2, 2, 1, "#c9955c")
            c.line(x - 2, y - 1, x, y, LEAF)
            c.line(x, y - 2, x, y + 1, LEAF_DARK)
            c.line(x + 2, y - 1, x, y, LEAF)
            c.rect(x - 2, y - 1, 1, 1, LEAF_LIGHT)
            c.rect(x, y - 2, 1, 1, LEAF_LIGHT)
        else:
            c.line(x - 2, y + 1, x, y + 2, "#6e7251")
            c.line(x, y + 2, x + 2, y + 1, "#83805c")
            c.rect(x - 1, y + 2, 3, 2, "#6e5a40")
            c.rect(x, y + 3, 2, 1, SOIL_DARK)
            c.rect(x - 1, y + 2, 1, 1, "#9b8960")
            c.rect(x + 1, y + 2, 1, 1, "#8a9272")
    if stage == 2:
        c.line(5, 1, 5, 4, SOIL_DARK)
        c.rect(4, 3, 1, 1, SOIL_DARK)
        c.line(5, 7, 6, 10, SOIL_DARK)
    if stage == 5:
        c.rect(5, 4, 2, 1, "#535b40")
        c.rect(0, 9, 2, 1, "#6a6246")
    return c


def artworks() -> dict[str, Canvas]:
    barrels = Canvas(160, 32)
    for frame in range(5):
        barrels.paste(barrel(frame), frame * 32)
    traps = Canvas(96, 32)
    for frame in range(3):
        traps.paste(fish_trap(frame), frame * 32)
    growth = Canvas(72, 12)
    for frame in range(6):
        growth.paste(crop(frame), frame * 12)
    return {
        "rain_barrel.svg": barrels,
        "fish_trap.svg": traps,
        "garden_bed.svg": garden_bed(),
        "garden_growth.svg": growth,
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
