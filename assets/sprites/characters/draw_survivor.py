"""Original integer-pixel survivor atlas. Run from any directory; no dependencies."""

from pathlib import Path

W, H = 24, 32
PALETTE = {
    "outline": "#192d34", "shadow": "#293e40", "boot": "#293336",
    "sole": "#172c32", "trouser": "#49616a", "seam": "#617982",
    "shirt": "#bc794e", "shirt_light": "#d79d66", "shirt_dark": "#8a573e",
    "skin": "#dcb38b", "skin_light": "#f1d2a8", "skin_dark": "#b98062",
    "hair": "#3a3430", "hair_light": "#615044", "pack": "#667752",
    "pack_dark": "#424f3d", "strap": "#b5ad78", "water": "#6db9be",
    "cloth": "#f0e5c1", "bread": "#dbad64", "bread_dark": "#986333",
}


def frame(direction, state, phase):
    pixels = {}

    def rect(x, y, w, h, color):
        for py in range(y, y + h):
            for px in range(x, x + w):
                if 0 <= px < W and 0 <= py < H:
                    pixels[px, py] = PALETTE.get(color, color)

    moving = state in ("walk", "sprint", "sneak")
    stride = [0, 1, 2, 0, -1, -2][phase] if moving else 0
    if state == "sprint":
        stride = [0, 2, 3, 0, -2, -3][phase]
    working = state in ("search", "craft")
    crouch = 3 if state == "search" else (2 if state == "sneak" else 0)
    bob = (1 if phase in (1, 4) else 0) if moving else (1 if phase >= 4 else 0)
    if working:
        bob = [0, 1, 2, 2, 1, 0][phase] if state == "search" else [0, 0, 1, 1, 0, 0][phase]
    y = crouch + bob
    side = direction in ("left", "right")

    # Boots remain close to the physical contact point; upper body carries the gait.
    rect(6, 27, 12, 3, "shadow")
    if side:
        rect(8 + stride, 21 + crouch, 4, 6 - crouch, "outline")
        rect(12 - stride, 21 + crouch, 4, 6 - crouch, "outline")
        rect(9 + stride, 21 + crouch, 2, 5 - crouch, "trouser")
        rect(13 - stride, 21 + crouch, 2, 5 - crouch, "seam")
        rect(8 + stride, 26, 5, 3, "boot")
        rect(12 - stride, 26, 5, 3, "boot")
        rect(8 + stride, 28, 5, 1, "sole")
        rect(12 - stride, 28, 5, 1, "sole")
    else:
        rect(7, 21 + y, 4, 7 - y + min(0, stride), "outline")
        rect(13, 21 + y, 4, 7 - y - max(0, stride), "outline")
        rect(8, 22 + y, 2, 4 - y + min(0, stride), "trouser")
        rect(14, 22 + y, 2, 4 - y - max(0, stride), "seam")
        rect(6, 27 + min(0, stride), 5, 2, "boot")
        rect(13, 27 - max(0, stride), 5, 2, "boot")
        rect(6, 28 + min(0, stride), 5, 1, "sole")
        rect(13, 28 - max(0, stride), 5, 1, "sole")

    # Worn orange field shirt, collar, hip belt and small shoulder satchel.
    rect(7, 12 + y, 10, 11, "outline")
    rect(8, 13 + y, 8, 8, "shirt")
    rect(8, 13 + y, 2, 7, "shirt_light")
    rect(14, 13 + y, 2, 8, "shirt_dark")
    rect(8, 21 + y, 8, 1, "pack_dark")
    rect(11, 21 + y, 2, 1, "strap")
    rect(11, 12 + y, 2, 2, "skin_dark")
    if direction == "up":
        rect(6, 13 + y, 12, 3, "shirt")
        rect(8, 13 + y, 8, 9, "pack_dark")
        rect(9, 14 + y, 6, 7, "pack")
        rect(9, 15 + y, 6, 1, "strap")
        rect(11, 15 + y, 2, 5, "pack_dark")
        rect(9, 19 + y, 2, 2, "strap")
    elif side:
        rect(6, 13 + y, 4, 8, "pack_dark")
        rect(6, 14 + y, 3, 6, "pack")
        rect(9, 13 + y, 1, 8, "strap")
    else:
        rect(8, 13 + y, 1, 7, "strap")
        rect(15, 13 + y, 1, 7, "strap")
        rect(10, 14 + y, 1, 1, "shirt_dark")
        rect(12, 17 + y, 1, 1, "shirt_dark")
        rect(13, 18 + y, 2, 2, "shirt_light")

    # Bend the head towards the rummaging hands, keeping the feet planted.
    body_y = y
    if state == "search":
        y += 3
    # Hair silhouette and side-specific nose/ear. Up has no fake face.
    rect(8, 3 + y, 8, 10, "outline")
    rect(7, 5 + y, 10, 5, "hair")
    rect(9, 3 + y, 6, 1, "hair_light")
    rect(8, 4 + y, 8, 4, "hair")
    rect(9, 5 + y, 5, 1, "hair_light")
    if direction == "up":
        rect(8, 7 + y, 8, 4, "hair")
        rect(9, 10 + y, 6, 1, "hair_light")
        rect(10, 11 + y, 4, 2, "skin_dark")
        rect(7, 9 + y, 1, 2, "skin")
        rect(16, 9 + y, 1, 2, "skin")
    elif side:
        rect(11, 7 + y, 5, 5, "skin")
        rect(16, 9 + y, 2, 2, "skin_light")
        rect(10, 8 + y, 2, 3, "skin_dark")
        rect(11, 8 + y, 1, 2, "skin_light")
        rect(14, 8 + y, 1, 1, "outline")
        rect(13, 11 + y, 3, 1, "skin_dark")
    else:
        rect(9, 7 + y, 6, 5, "skin")
        rect(10, 8 + y, 1, 1, "outline")
        rect(14, 8 + y, 1, 1, "outline")
        rect(12, 9 + y, 1, 1, "skin_light")
        rect(11, 11 + y, 3, 1, "skin_dark")
        rect(8, 8 + y, 1, 2, "skin_dark")

    y = body_y
    # Arms swing in opposition to legs. Sneak tucks the arms and lowers shoulders.
    swing = stride if moving else 0
    if not working:
        rect(5 if not side else 11, 14 + y, 3, 4, "shirt_dark")
        rect(5 if not side else 11, 18 + y - swing, 3, 4, "skin_dark")
        rect(16 if not side else 14, 14 + y, 3, 4, "shirt_light")
        rect(16 if not side else 14, 18 + y + swing, 3, 4, "skin")
        rect(17 if not side else 15, 18 + y + swing, 1, 2, "skin_light")

    if state == "search":
        # One hand braces an open pouch; the other reaches, sweeps and lifts.
        reach = [0, 1, 3, 2, 0, -1][phase]
        ax = 16 if side else (6 if direction == "up" else 13)
        ay = 20 if direction == "up" else 23
        rect(ax - 2, ay, 8, 5, "outline")
        rect(ax - 1, ay + 1, 6, 3, "pack_dark")
        rect(ax, ay + 2, 4, 1, "strap")
        rect(ax - 3, ay - 3, 3, 5, "shirt_dark")
        rect(ax - 2, ay, 3, 2, "skin_dark")
        rect(14 if side else 6, 16 + y, 4, 4, "shirt_light")
        rect(15 if side else 7, 19 + y, 3, 3, "skin")
        rect(ax + reach, ay - 2 + (1 if phase in (1, 2) else 0), 3, 3, "skin_light")
        if phase in (3, 4):
            rect(ax + reach + 1, ay - 3, 2, 2, "cloth")
    elif state == "craft":
        # Opposed hands hold a short workpiece and draw a binding across it.
        pull = [0, 1, 2, 3, 2, 0][phase]
        ax = 15 if side else 9
        ay = 16 if direction == "up" else 19
        rect(ax - 1, ay, 8, 4, "outline")
        rect(ax, ay + 1, 6, 2, "bread_dark")
        rect(ax + 1, ay + 1, 4, 1, "bread")
        rect(ax + 3, ay, 1, 4, "strap")
        rect(11 if side else 5, 14 + y, 3, 4, "shirt_dark")
        rect(ax - 2, ay, 4, 3, "skin_dark")
        rect(14 if side else 16, 14 + y, 3, 4, "shirt_light")
        rect(ax + 3 + pull, ay - 2 + phase % 2, 3, 3, "skin")
        rect(ax + 3, ay + 1, 1 + pull, 1, "cloth")
        rect(ax + 4 + pull, ay - 2 + phase % 2, 1, 2, "skin_light")

    if state in ("eat", "drink", "treat"):
        raised = phase in (1, 2, 3, 4)
        if state == "eat":
            ax, ay = (15, 9) if side else (13, 10)
            if not raised:
                ay += 6
            rect(ax, ay + 2, 3, 5, "skin")
            rect(ax - 1, ay, 5, 3, "bread_dark")
            rect(ax, ay, 4, 2, "bread")
            rect(ax, ay, 1, 1, "cloth")
            if phase == 3:
                rect(ax + 3, ay + 4, 1, 1, "bread")
        elif state == "drink":
            ax, ay = (16, 8) if side else (14, 9)
            if not raised:
                ay += 7
            rect(ax - 1, ay + 3, 3, 5, "skin")
            rect(ax, ay, 5, 6, "outline")
            rect(ax + 1, ay + 1, 3, 4, "pack")
            rect(ax + 1, ay + 1, 1, 3, "water")
            rect(ax - 1 if raised else ax + 1, ay - 1, 3, 2, "strap")
        else:
            # White bandage is wound around the opposite forearm at chest height.
            rect(8, 17 + y, 10, 3, "skin_dark")
            rect(10 + phase % 2, 17 + y, 3, 3, "cloth")
            rect(11 + phase % 2, 17 + y, 1, 3, "strap")
            rect(12, 15 + y, 4, 3, "skin")
            rect(16, 20 + y, 3, 3, "cloth")

    if direction == "left":
        pixels = {(W - 1 - x, py): c for (x, py), c in pixels.items()}
        # Shoulder patch identifies the left profile independently of the right.
        for x in range(7, 9):
            pixels[x, 14 + y] = PALETTE["cloth"]
    return pixels


def main():
    states = ("idle", "walk", "sprint", "sneak", "eat", "drink", "treat", "search", "craft")
    directions = ("down", "left", "right", "up")
    parts = [f'<svg xmlns="http://www.w3.org/2000/svg" width="{W * 6}" height="{H * len(states) * 4}" shape-rendering="crispEdges">']
    for state_index, state in enumerate(states):
        for direction_index, direction in enumerate(directions):
            row = state_index * 4 + direction_index
            for phase in range(6):
                pixels = frame(direction, state, phase)
                # Coalesce same-color horizontal pixels, retaining exact integer edges.
                for py in range(H):
                    x = 0
                    while x < W:
                        color = pixels.get((x, py))
                        end = x + 1
                        while end < W and pixels.get((end, py)) == color:
                            end += 1
                        if color:
                            parts.append(f'<path fill="{color}" d="M{x + phase * W} {py + row * H}h{end - x}v1H{x + phase * W}z"/>')
                        x = end
    parts.append("</svg>\n")
    Path(__file__).with_name("survivor_actions.svg").write_text("".join(parts), encoding="utf-8", newline="\n")


if __name__ == "__main__":
    main()
