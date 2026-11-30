"""Original 24px forest fauna; reproducible integer-pixel SVG, stdlib only."""

from pathlib import Path

SIZE = 24
STATES = ("idle", "walk", "alert", "warning", "charge", "recover", "hurt", "dead", "remains")
DIRECTIONS = ("down", "left", "right", "up")
INK = "#273735"
BONE = "#c6bea0"
PALE = "#e2d1aa"
PALETTES = {
    "boar": ("#796451", "#a18b6b", "#51493f", "#969e8a"),
    "deer": ("#aa8457", "#ccb17a", "#705e49", "#ddd0a6"),
}


def frame(species: str, direction: str, state: str, phase: int) -> dict[tuple[int, int], str]:
    pixels = {}
    fur, light, dark, marking = PALETTES[species]
    boar = species == "boar"

    def rect(x: int, y: int, width: int, height: int, color: str) -> None:
        for py in range(y, y + height):
            for px in range(x, x + width):
                if 0 <= px < SIZE and 0 <= py < SIZE:
                    pixels[px, py] = color

    def line(x: int, y: int, end_x: int, end_y: int, color: str) -> None:
        length = max(abs(end_x - x), abs(end_y - y), 1)
        for step in range(length + 1):
            rect(round(x + (end_x - x) * step / length),
                 round(y + (end_y - y) * step / length), 1, 1, color)

    def antlers(x: int, y: int) -> None:
        line(x, y + 5, x - 2, y, dark)
        line(x - 2, y + 2, x - 4, y + 1, dark)
        line(x - 1, y + 3, x + 1, y + 1, marking)
        line(x + 4, y + 5, x + 5, y, dark)
        line(x + 5, y + 2, x + 7, y + 1, marking)
        line(x + 4, y + 3, x + 2, y + 1, marking)

    if state in ("dead", "remains"):
        # A broad boar flank and a long deer neck keep both carcasses identifiable.
        rect(3, 19, 17, 3, INK)
        rect(4, 14 if boar else 16, 13, 6 if boar else 4, dark)
        rect(5, 14 if boar else 16, 10, 4 if boar else 3, fur)
        rect(6, 14 if boar else 16, 5, 2, light)
        rect(15, 15 if boar else 17, 3, 5 if boar else 3, dark)
        rect(17, 15 if boar else 15, 5, 5 if boar else 4, dark)
        rect(18, 16, 4, 3 if boar else 2, fur)
        rect(21, 17, 2, 2, marking)
        rect(6, 20, 2, 3, dark)
        rect(13, 19, 2, 4, dark)
        rect(2, 15, 2, 5, dark)
        if boar:
            for x, y in ((6, 12), (9, 13), (12, 12)):
                rect(x, y, 2, 3, marking)
            rect(19, 19, 2, 2, PALE)
        else:
            rect(4, 17, 2, 2, marking)
            antlers(15, 9)
            rect(5, 12, 1, 5, dark)
            rect(10, 13, 1, 5, dark)
            rect(20, 16, 1, 1, INK)
        if state == "remains":
            rect(5, 15 if boar else 16, 10, 5 if boar else 4, INK)
            line(5, 18, 16, 18, BONE)
            for x in (6, 9, 12):
                rect(x, 15 if boar else 16, 1, 5 if boar else 4, BONE)
                rect(x + 1, 15 if boar else 16, 1, 1, marking)
            rect(17, 16, 5, 3, BONE)
            rect(18, 17, 1, 1, INK)
            rect(21, 18, 2, 1, INK)
            line(6, 21, 9, 22, BONE)
            line(12, 21, 15, 22, BONE)
        if direction in ("left", "up"):
            pixels = {(23 - x, y): color for (x, y), color in pixels.items()}
        return pixels

    running = state == "charge"
    stride = (0, 1, 2, 0, -1, -2)[phase] if state == "walk" else 0
    if running:
        stride = (2, 1, -1, -2, -1, 1)[phase]
    bob = int(phase in (1, 4)) if state in ("walk", "charge") else 0
    brace = min(2, phase // 2) if state == "warning" else 0
    sag = 1 if state == "recover" else 0
    hurt = state == "hurt"
    head_shift = -1 if state == "alert" else brace + sag + int(hurt and phase < 4)

    if direction in ("left", "right"):
        y = 9 + bob if boar else 11 + bob
        # Four separately placed feet: far pair first, near pair over the flank.
        for x, swing in ((6, -stride), (15, stride)):
            reach = swing * (2 if running and not boar else 1)
            line(x, y + 2, x + reach, y - 2, dark)
            rect(x + reach - 1, y - 3, 2, 2, INK)
        rect(4, y, 13, 9 if boar else 7, INK)
        rect(3, y + 2, 15, 5, INK)
        rect(5, y, 10, 8 if boar else 6, fur)
        rect(4, y + 2, 12, 4, fur)
        rect(5, y + 1, 7, 2, light)
        rect(5, y + 5, 11, 2, dark)
        rect(2, y + 2, 2, 2, dark)
        rect(1, y + 1, 2, 1, light if boar else marking)
        if boar:
            # Hard shoulder bristles and chipped gray plates identify the rock back.
            for x, rise in ((7, 1), (10, 2), (13, 1)):
                rect(x, y - rise, 2, 3, INK)
                rect(x, y - rise, 1, 2, marking)
            rect(12, y + 1, 4, 4, dark)
            rect(12, y + 1, 3, 2, marking)
            rect(13, y + 3, 2, 1, light)
            hy = y + head_shift
            rect(16, hy + 1, 6, 7, INK)
            rect(17, hy + 2, 5, 5, fur)
            rect(21, hy + 4, 3, 3, dark)
            rect(22, hy + 4, 2, 2, "#b29577")
            rect(17, hy - 1, 3, 4, INK)
            rect(18, hy, 1, 2, dark)
            rect(19, hy + 3, 1, 1, INK)
            rect(20, hy + 6, 1, 3, PALE)
            rect(21, hy + 6, 1, 1, PALE)
        else:
            rect(4, y + 3, 3, 3, marking)
            for x in (8, 11, 14):
                rect(x, y + 2 + (x % 2), 1, 1, marking)
            hy = 6 + head_shift + bob
            rect(15, hy + 3, 4, 9 - head_shift, INK)
            rect(16, hy + 3, 2, 7 - head_shift, light)
            rect(17, hy, 6, 6, INK)
            rect(18, hy + 1, 4, 4, fur)
            rect(21, hy + 4, 3, 2, dark)
            rect(19, hy + 2, 1, 1, INK)
            rect(15, hy - 1, 4, 2, dark)
            rect(16, hy - 1, 2, 1, marking)
            antlers(17, max(0, hy - 6))
        for x, swing in ((6, stride), (15, -stride)):
            reach = swing * (2 if running and not boar else 1)
            knee = y + (9 if boar else 8) - int(running and phase in (1, 2))
            if state == "walk":
                knee -= int((x == 6) == (phase < 3))
            elif hurt:
                knee -= 2 if phase < 4 else int(phase == 4)
            line(x, y + 5, x + reach, knee, dark)
            line(x + 1, y + 5, x + reach + 1, knee, fur)
            rect(x + reach - 1, knee, 3 if boar else 2, 2, INK)
        if state == "warning":
            rect(14 + phase % 2, y + 9, 3, 1, light)
            rect(12 + phase % 3, y + 10, 2, 1, dark)
        elif state == "recover" and phase in (2, 3):
            rect(21, y + 8, 1, 2, "#b29577")
        if direction == "left":
            pixels = {(23 - x, py): color for (x, py), color in pixels.items()}
    else:
        up = direction == "up"
        body_y = 7 + bob if up else 4 + bob
        width = 10 if boar else 8
        bx = 7 if boar else 8
        # The back-facing animal exposes rump/tail; forward-facing exposes muzzle.
        for x, sign in ((bx - 1, 1), (bx + width, -1)):
            for base, swing in ((body_y + 2, stride), (body_y + 9, -stride)):
                reach = swing * sign * (2 if running and not boar else 1)
                raised = state == "walk" and ((base == body_y + 2) == (sign > 0)) == (phase < 3)
                rect(x - 1 if sign == 1 else x, base + reach, 2, 3, INK)
                rect(x if sign == 1 else x, base + reach, 1, 2, fur)
                if raised:
                    rect(x - 1 if sign == 1 else x, base + reach + 2, 2, 1, light)
        rect(bx, body_y, width, 12 if boar else 11, INK)
        rect(bx - 1, body_y + 3, width + 2, 6, INK)
        rect(bx + 1, body_y, width - 2, 11 if boar else 10, fur)
        rect(bx, body_y + 3, width, 5, fur)
        rect(bx + 1, body_y + 2, 2, 7, light)
        rect(bx + width - 3, body_y + 3, 2, 7, dark)
        for corner in ((bx, body_y), (bx + width - 1, body_y),
                       (bx, body_y + 11), (bx + width - 1, body_y + 11)):
            pixels.pop(corner, None)
        if boar:
            for px, dy, w in ((10, 1, 3), (9, 4, 4), (12, 7, 3)):
                rect(px, body_y + dy, w, 3, dark)
                rect(px, body_y + dy, w - 1, 2, marking)
                rect(px + 1, body_y + dy - 1, 1, 1, light)
            tail_y = body_y + 12 if up else 1
            rect(11, tail_y, 2, 3, dark)
            rect(10, tail_y + (2 if up else 0), 2, 1, light)
            hy = max(1, 2 - head_shift) if up else 13 + head_shift
            rect(7, hy + 1, 10, 7, INK)
            rect(8, hy + 1, 8, 6, fur)
            rect(6, hy + (4 if up else 0), 3, 3, dark)
            rect(15, hy + (4 if up else 0), 3, 3, dark)
            rect(9, hy if up else hy + 6, 6, 3, dark)
            rect(10, hy if up else hy + 7, 4, 1, "#b29577")
            if not up:
                rect(9, hy + 3, 1, 1, INK)
                rect(14, hy + 3, 1, 1, INK)
                rect(8, hy + 6, 1, 3, PALE)
                rect(15, hy + 6, 1, 3, PALE)
            else:
                rect(9, hy + 2, 1, 1, INK)
                rect(14, hy + 2, 1, 1, INK)
                rect(8, hy + 1, 1, 3, PALE)
                rect(15, hy + 1, 1, 3, PALE)
                rect(10, hy + 5, 4, 1, light)
        else:
            rump_y = body_y + 7 if up else body_y + 1
            rect(10, rump_y, 4, 3, marking)
            rect(11, body_y + 10 if up else 1, 2, 4, dark)
            rect(11, body_y + 10 if up else 1, 1, 2, marking)
            for x, y in ((9, body_y + 4), (13, body_y + 5), (10, body_y + 7)):
                rect(x, y, 1, 1, marking)
            hy = 3 if up else 15 + min(1, head_shift)
            rect(9, hy, 6, 7, INK)
            rect(10, hy, 4, 6, fur)
            rect(10, hy + (0 if up else 5), 4, 2, dark)
            rect(6, hy + 1, 4, 2, dark)
            rect(14, hy + 1, 4, 2, dark)
            rect(7, hy + 1, 2, 1, marking)
            rect(15, hy + 1, 2, 1, marking)
            # Antlers fan out around the head rather than copying the side profile.
            antlers(10, 0 if up else 9)
            if not up:
                rect(9, hy + 3, 1, 1, INK)
                rect(14, hy + 3, 1, 1, INK)
        if state == "warning":
            rect(5 + phase % 2, 19 if not up else 8, 2, 1, light)
        if state == "recover":
            pixels = {(x + (1 if phase in (1, 3) and x < 22 else 0), y): color
                      for (x, y), color in pixels.items()}
    if hurt:
        recoil = (-1, -1, -2, -2, 0, 0)[phase]
        pixels = {(max(0, min(23, x + recoil)), min(23, y + 1)): color
                  for (x, y), color in pixels.items()}
    return pixels


def write_atlas(species: str) -> None:
    pieces = [f'<svg xmlns="http://www.w3.org/2000/svg" width="{SIZE * 6}" '
              f'height="{SIZE * 36}" shape-rendering="crispEdges">']
    for state_index, state in enumerate(STATES):
        for direction_index, direction in enumerate(DIRECTIONS):
            for phase in range(6):
                pixels = frame(species, direction, state, phase)
                for y in range(SIZE):
                    x = 0
                    while x < SIZE:
                        color = pixels.get((x, y))
                        end = x + 1
                        while end < SIZE and pixels.get((end, y)) == color:
                            end += 1
                        if color:
                            sx = x + phase * SIZE
                            sy = y + (state_index * 4 + direction_index) * SIZE
                            pieces.append(f'<path fill="{color}" d="M{sx} {sy}h{end-x}v1H{sx}z"/>')
                        x = end
    pieces.append('</svg>\n')
    Path(__file__).with_name(f'forest_{species}.svg').write_text(
        ''.join(pieces), encoding='utf-8', newline='\n')


if __name__ == '__main__':
    for animal in PALETTES:
        write_atlas(animal)
