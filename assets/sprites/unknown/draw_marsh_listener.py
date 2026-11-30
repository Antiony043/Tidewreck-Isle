"""Original blind-listener pixel atlas; reproducible SVG with Python stdlib."""

from pathlib import Path

W, H = 24, 32
STATES = ("idle", "walk", "alert", "warning", "attack", "recover", "hurt", "dead", "remains")
DIRECTIONS = ("down", "left", "right", "up")
INK, SHADE, BODY, LIGHT = "#243a3d", "#365052", "#617775", "#899b88"
MEMBRANE, MEMBRANE_DARK, BONE, EDGE = "#969a73", "#5e756c", "#b4b495", "#c2ab77"


def frame(direction: str, state: str, step: int) -> dict[tuple[int, int], str]:
    pixels = {}

    def rect(x: int, y: int, width: int, height: int, color: str) -> None:
        for py in range(y, y + height):
            for px in range(x, x + width):
                if 0 <= px < W and 0 <= py < H:
                    pixels[px, py] = color

    def line(x: int, y: int, tx: int, ty: int, color: str, width: int = 1) -> None:
        distance = max(abs(tx - x), abs(ty - y), 1)
        for index in range(distance + 1):
            rect(round(x + (tx - x) * index / distance),
                 round(y + (ty - y) * index / distance), width, width, color)

    def polygon(points: tuple, color: str) -> None:
        for y in range(max(0, min(p[1] for p in points)), min(H, max(p[1] for p in points) + 1)):
            for x in range(max(0, min(p[0] for p in points)), min(W, max(p[0] for p in points) + 1)):
                inside = False
                previous = points[-1]
                for point in points:
                    if (point[1] > y) != (previous[1] > y):
                        crossing = point[0] + (y - point[1]) * (previous[0] - point[0]) / (previous[1] - point[1])
                        if x < crossing:
                            inside = not inside
                    previous = point
                if inside:
                    pixels[x, y] = color

    def limb(shoulder: tuple, elbow: tuple, hand: tuple, near: bool = True) -> None:
        line(*shoulder, *elbow, INK, 3)
        line(*elbow, *hand, INK, 3)
        line(shoulder[0] + 1, shoulder[1], elbow[0] + 1, elbow[1], BODY if near else SHADE)
        line(elbow[0] + 1, elbow[1], hand[0] + 1, hand[1], LIGHT if near else BODY)
        rect(hand[0], hand[1], 3, 2, BONE if near else LIGHT)
        for claw in (0, 2):
            line(hand[0] + claw, hand[1] + 1, hand[0] + claw - 1, hand[1] + 3, EDGE)

    if state in ("dead", "remains"):
        # Thin curled spine, collapsed fan and doubled-back forearm, all on the ground.
        polygon(((2, 27), (5, 24), (14, 24), (20, 26), (22, 29), (18, 31), (3, 30)), INK)
        polygon(((5, 25), (10, 24), (17, 26), (19, 29), (9, 29), (5, 28)), SHADE)
        line(7, 25, 16, 28, BODY, 2)
        polygon(((3, 24), (2, 20), (6, 22), (8, 25), (6, 28)), MEMBRANE_DARK)
        line(2, 20, 4, 26, MEMBRANE)
        line(3, 23, 6, 25, EDGE)
        rect(4, 25, 5, 3, LIGHT)
        rect(4, 27, 3, 1, INK)
        line(12, 27, 20, 29, LIGHT, 2)
        line(20, 29, 15, 30, BODY)
        line(10, 28, 9, 30, SHADE, 2)
        line(13, 28, 16, 30, SHADE, 2)
        for x in (18, 20, 22):
            line(x, 29, x - 1, 31, BONE)
        if state == "remains":
            polygon(((8, 25), (14, 25), (18, 28), (16, 30), (8, 29)), INK)
            line(7, 25, 17, 28, BONE)
            for x in (9, 12, 15):
                line(x, 25 + (x - 9) // 3, x - 1, 29, LIGHT)
                rect(x + 1, 28, 1, 2, BONE)
            rect(4, 25, 4, 3, BONE)
            rect(4, 26, 1, 1, INK)
            rect(6, 27, 2, 1, INK)
            line(2, 22, 5, 25, SHADE)
            line(16, 30, 21, 29, BONE)
        if direction in ("left", "up"):
            pixels = {(W - 1 - x, y): color for (x, y), color in pixels.items()}
        return pixels

    walking = state == "walk"
    stride = (0, 1, 2, 0, -1, -2)[step] if walking else 0
    bob = -int(step in (1, 4)) if walking else 0
    if state == "idle":
        bob = -int(step in (2, 3))
    crouch = int(state == "attack") + int(state == "hurt" and step < 4)
    if state == "recover":
        crouch = 2 - step // 2
    y = bob + crouch
    listening = state == "alert"
    ear_open = step // 2 if listening else 0
    fold = int(state in ("warning", "attack", "hurt"))
    side = direction in ("left", "right")

    if side:
        # Digitigrade hind legs and an arched spine; no human clothing/body base.
        limb((12, 21), (16 + stride, 25), (14 + stride, 27), False)
        line(13 + stride, 29, 17 + stride, 29, SHADE)
        polygon(((9, 9 + y), (13, 10 + y), (16, 17 + y), (15, 23),
                 (11, 24), (8, 18 + y), (7, 12 + y)), INK)
        polygon(((9, 10 + y), (12, 11 + y), (15, 18 + y), (14, 22),
                 (11, 22), (9, 16 + y)), BODY)
        line(8, 10 + y, 12, 22, LIGHT)
        for by in (11, 14, 17, 20):
            rect(8 + (by - 11) // 4, by + y, 3, 1, BONE)
        limb((11, 22), (7 - stride, 25), (9 - stride, 27))
        line(8 - stride, 30 - int(walking and step < 3), 12 - stride, 30 - int(walking and step < 3), INK)

        # The far membrane peeks above the short blind snout.
        polygon(((15, 7 + y), (17, 2 + fold + y), (20, 5 + y), (19, 10 + y)), MEMBRANE_DARK)
        line(17, 3 + fold + y, 18, 8 + y, LIGHT)
        polygon(((12, 5 + y), (16, 4 + y), (20, 8 + y), (20, 12 + y),
                 (17, 13 + y), (13, 11 + y)), INK)
        rect(14, 6 + y, 4, 5, BODY)
        line(15, 6 + y, 18, 8 + y, BONE, 2)
        rect(18, 9 + y, 3, 3, SHADE)
        rect(19, 11 + y, 2, 1, INK)
        # Near ear is a notched fan, not a humanoid pointed ear.
        polygon(((13, 9 + y), (8 - ear_open + fold, 2 + y),
                 (7 - ear_open + fold, 5 + y), (5 - ear_open + fold, 5 + y),
                 (7 - ear_open + fold, 11 + y), (11, 13 + y)), INK)
        polygon(((12, 9 + y), (8 - ear_open + fold, 4 + y),
                 (7 - ear_open + fold, 6 + y), (8 - ear_open + fold, 10 + y), (11, 11 + y)), MEMBRANE)
        line(8 - ear_open + fold, 4 + y, 12, 11 + y, EDGE)
        line(7 - ear_open + fold, 7 + y, 11, 11 + y, MEMBRANE_DARK)

        limb((8, 13 + y), (4, 20 - stride // 2 + y), (5 - stride // 2, 25), False)
        hand = (17 + stride // 2, 25)
        elbow = (18, 19 + stride // 2 + y)
        if state == "warning":
            hand = (17 + step // 2, 22 - step * 3)
            elbow = (18, 15 - step // 2 + y)
        elif state == "attack":
            hand = ((17, 3), (20, 7), (21, 13), (20, 19), (17, 24), (14, 25))[step]
            elbow = (17 + step // 3, 12 + step + y)
        elif state == "recover":
            hand = (13 + step, 25 - int(step < 2))
            elbow = (16 + step // 3, 19 + y)
        elif state == "hurt":
            hand = (12 + step // 2, 20 + step // 2)
            elbow = (16, 15 + y)
        limb((13, 12 + y), elbow, hand)
        if direction == "left":
            pixels = {(W - 1 - x, py): color for (x, py), color in pixels.items()}
    else:
        up = direction == "up"
        # The narrow waist and low bent shins leave air between the limbs.
        for x, sign in ((9, -1), (14, 1)):
            foot = x + stride * sign
            line(x, 21 + y, foot + sign, 25, INK, 3)
            line(foot + sign, 25, foot, 29 - int(walking and (sign < 0) == (step < 3)), BODY, 2)
            rect(foot - 1, 29 - int(walking and (sign < 0) == (step < 3)), 4, 2, INK)
            rect(foot, 29 - int(walking and (sign < 0) == (step < 3)), 2, 1, LIGHT)
        polygon(((8, 10 + y), (15, 9 + y), (17, 14 + y), (14, 21 + y),
                 (15, 23), (9, 24), (8, 21 + y), (6, 15 + y)), INK)
        polygon(((9, 11 + y), (14, 10 + y), (15, 15 + y), (12, 21 + y),
                 (10, 22), (8, 16 + y)), BODY)
        line(8, 13 + y, 10, 20 + y, LIGHT)
        if up:
            line(12, 9 + y, 11, 23, SHADE, 2)
            for by in (11, 14, 17, 20):
                rect(11, by + y, 3, 1, BONE)
        else:
            line(12, 12 + y, 11, 18 + y, SHADE)
            for by in (13, 16, 19):
                line(8, by + y, 11, by + 1 + y, LIGHT)

        # Asymmetry makes front/back identifiable even at native size.
        left_tip = 3 - ear_open + fold
        right_tip = 19 - fold
        polygon(((9, 5 + y), (left_tip, 2 + y), (left_tip - 1, 7 + y),
                 (4, 11 + y), (9, 12 + y)), INK)
        polygon(((8, 6 + y), (left_tip + 1, 4 + y), (left_tip, 7 + y),
                 (5, 10 + y), (8, 10 + y)), MEMBRANE)
        line(left_tip + 1, 4 + y, 8, 10 + y, EDGE)
        line(left_tip, 7 + y, 8, 10 + y, MEMBRANE_DARK)
        polygon(((14, 5 + y), (right_tip, 3 + y), (21, 8 + y),
                 (18, 10 + y), (14, 11 + y)), INK)
        polygon(((15, 6 + y), (right_tip, 4 + y), (19, 8 + y), (16, 9 + y)), MEMBRANE_DARK)
        line(right_tip, 4 + y, 16, 9 + y, LIGHT)
        polygon(((10, 3 + y), (14, 3 + y), (16, 7 + y),
                 (14, 12 + y), (10, 12 + y), (8, 8 + y)), INK)
        rect(10, 5 + y, 4, 6, BODY if up else SHADE)
        rect(10, 4 + y, 4, 2, LIGHT)
        if up:
            line(11, 6 + y, 11, 11 + y, BONE)
        else:
            rect(10, 6 + y, 4, 2, BONE)
            rect(10, 8 + y, 4, 2, SHADE)
            rect(11, 10 + y, 2, 1, INK)

        limb((7, 13 + y), (3, 20 + stride // 2 + y), (4, 25 + stride // 2), False)
        hand = (17, 25 - stride // 2)
        elbow = (18, 19 - stride // 2 + y)
        if state == "warning":
            hand = (18 + step // 3, 23 - step * 3)
            elbow = (18, 15 - step // 2 + y)
        elif state == "attack":
            hand = (((20, 10), (18, 6), (14, 3), (9, 6), (5, 10), (3, 14))
                    if up else ((20, 12), (19, 16), (15, 20), (10, 23), (5, 24), (3, 25)))[step]
            elbow = (16 - step, 13 + step + y)
        elif state == "recover":
            hand = (5 + step * 2, 24 + int(step >= 3))
            elbow = (12 + step, 18 + y)
        elif state == "hurt":
            hand = (12 + step // 2, 20 + step // 2)
            elbow = (17, 15 + y)
        limb((14, 12 + y), elbow, hand)
    if state == "hurt":
        recoil = (-1, -1, -2, -2, -1, 0)[step]
        pixels = {(x + recoil, py): color for (x, py), color in pixels.items() if 0 <= x + recoil < W}
    return pixels


def write_atlas() -> None:
    pieces = [f'<svg xmlns="http://www.w3.org/2000/svg" width="{W * 6}" '
              f'height="{H * 36}" shape-rendering="crispEdges">']
    for state_index, state in enumerate(STATES):
        for direction_index, direction in enumerate(DIRECTIONS):
            for step in range(6):
                pixels = frame(direction, state, step)
                for y in range(H):
                    x = 0
                    while x < W:
                        color = pixels.get((x, y))
                        end = x + 1
                        while end < W and pixels.get((end, y)) == color:
                            end += 1
                        if color:
                            sx = x + step * W
                            sy = y + (state_index * 4 + direction_index) * H
                            pieces.append(f'<path fill="{color}" d="M{sx} {sy}h{end - x}v1H{sx}z"/>')
                        x = end
    pieces.append('</svg>\n')
    Path(__file__).with_name('marsh_listener.svg').write_text(
        ''.join(pieces), encoding='utf-8', newline='\n')


if __name__ == '__main__':
    write_atlas()
