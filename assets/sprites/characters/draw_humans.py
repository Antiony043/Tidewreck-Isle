"""Reproducible original human enemy atlases and telegraphs; standard library only."""

from pathlib import Path
import math
import struct
import wave

from draw_survivor import PALETTE, frame as survivor_frame

W, H = 24, 32
STATES = ("idle", "walk", "alert", "warning", "attack", "recover", "hurt", "dead", "remains")
DIRECTIONS = ("down", "left", "right", "up")
COATS = {
    "scavenger": ("#92745a", "#b99b71", "#634f43", "#6c6b55"),
    "archer": ("#52766e", "#759485", "#344f4e", "#434e50"),
    "brute": ("#687c7b", "#a7b8ac", "#3d5056", "#665e51"),
}


def frame(role, direction, state, phase):
    coat, light, shade, pants = COATS[role]
    source = survivor_frame(direction, "walk" if state == "walk" else "idle", phase)
    mapping = {
        PALETTE["shirt"]: coat, PALETTE["shirt_light"]: light,
        PALETTE["shirt_dark"]: shade, PALETTE["trouser"]: pants,
        PALETTE["pack"]: "#745d43", PALETTE["pack_dark"]: "#493f36",
        PALETTE["strap"]: "#baa777",
    }
    pixels = {point: mapping.get(color, color) for point, color in source.items()}

    def rect(x, y, width, height, color):
        for py in range(y, y + height):
            for px in range(x, x + width):
                if 0 <= px < W and 0 <= py < H:
                    pixels[px, py] = color

    def line(x, y, end_x, end_y, color, thick=1):
        steps = max(abs(end_x - x), abs(end_y - y), 1)
        for step in range(steps + 1):
            rect(round(x + (end_x-x)*step/steps), round(y + (end_y-y)*step/steps), thick, thick, color)

    if state in ("dead", "remains"):
        pixels.clear()
        rect(2, 26, 20, 3, "#293e40")
        rect(4, 22, 16, 5, "#192d34")
        rect(7, 23, 9, 4, shade)
        rect(8, 23, 6, 2, coat)
        rect(4, 20, 5, 5, "#3a3430")
        rect(4, 23, 3, 2, "#b98062")
        rect(15, 24, 5, 2, pants)
        rect(19, 25, 3, 2, "#293336")
        rect(10, 26, 4, 1, "#baa777")
        if state == "remains":
            rect(4, 23, 3, 2, "#b5b09a")
            rect(8, 23, 5, 3, "#3e4b46")
            rect(12, 24, 4, 1, "#a4a38d")
            rect(8, 26, 2, 1, "#a4a38d")
        if role == "brute":
            rect(10, 21, 6, 4, shade)
            rect(10, 21, 6, 1, light)
        if role == "archer":
            line(17, 19, 21, 24, "#b29b6e")
            line(17, 19, 17, 25, "#6f573c")
        else:
            line(13, 29, 22, 28, "#7c8f8b", 1 if role == "scavenger" else 2)
        if direction in ("left", "up"):
            pixels = {(W-1-x, y): c for (x, y), c in pixels.items()}
        return pixels

    # Hood, quiver and plated shoulders change the silhouette, not just the colors.
    if role == "archer":
        rect(7, 2, 10, 6, shade)
        rect(8, 2, 8, 2, coat)
        rect(7, 5, 2, 8, coat)
        rect(15, 5, 2, 8, coat)
        if direction == "up":
            rect(8, 6, 8, 7, coat)
            rect(9, 10, 6, 2, shade)
            rect(15, 12, 4, 10, "#493f36")
            for i in range(3):
                line(15+i, 7+i%2, 16+i, 15, "#c4b18b")
                rect(14+i, 7+i%2, 2, 2, "#e3d6b5")
        else:
            rect(5 if direction != "left" else 16, 11, 3, 10, "#493f36")
            rect(5 if direction != "left" else 16, 8, 1, 6, "#c4b18b")
    elif role == "brute":
        rect(5, 12, 14, 10, shade)
        rect(6, 13, 12, 6, coat)
        rect(6, 13, 12, 1, light)
        rect(4, 12, 4, 5, shade)
        rect(16, 12, 4, 5, shade)
        rect(4, 12, 4, 1, light)
        rect(16, 12, 4, 1, light)
        rect(8, 2, 8, 4, shade)
        rect(8, 2, 8, 1, light)
        rect(7, 5, 10, 3, coat)
        if direction != "up":
            rect(9, 7, 6, 2, "#192d34")
            rect(10, 8, 1, 1, "#dcb38b")
        else:
            rect(8, 6, 8, 5, shade)
        rect(11, 13, 2, 8, "#baa777")
    else:
        # Short coat, neck scarf, side satchel and exposed pipe identify the scavenger.
        rect(7, 12, 10, 2, "#b9aa7c")
        rect(14 if direction != "left" else 8, 13, 2, 5, "#91825e")
        rect(5 if direction != "left" else 16, 18, 4, 5, "#574b3b")
        rect(5 if direction != "left" else 16, 18, 4, 1, "#bea678")

    side = direction in ("left", "right")
    attack = state in ("warning", "attack", "recover")
    if role == "archer":
        bx, by = (18, 14) if side else (17, 15)
        if direction == "left":
            bx = 5
        if direction == "up":
            by = 10
        if attack:
            pull = phase//2 if state == "warning" else (0 if state == "attack" else 2-phase//3)
            if not side:
                sign = -1 if direction == "up" else 1
                by = 11 if direction == "up" else 20
                line(8, 15, 7, by, "#dcb38b", 2)
                line(15, 15, 12, by-sign*pull, "#dcb38b", 2)
                line(6, by, 12, by+sign*3, "#b79d6b")
                line(12, by+sign*3, 18, by, "#b79d6b")
                line(6, by, 12, by-sign*pull, "#d8cdb0")
                line(12, by-sign*pull, 18, by, "#d8cdb0")
                line(12, by-sign*(pull+4), 12, by+sign*8, "#b3a27c")
                rect(11, by-sign*pull, 3, 2, "#f1d2a8")
            else:
                sign = -1 if direction == "left" else 1
                rect(12, 13, 4, 3, coat)
                line(12, 16, bx, by+3, "#dcb38b", 2)
                line(bx, by-5, bx+sign*3, by, "#b79d6b")
                line(bx+sign*3, by, bx, by+7, "#b79d6b")
                line(bx, by-5, bx-sign*pull, by+1, "#d8cdb0")
                line(bx-sign*pull, by+1, bx, by+7, "#d8cdb0")
                rect(bx-sign*(pull+3), by, 3, 2, "#f1d2a8")
                line(bx-sign*(pull+4), by+1, bx+sign*5, by+1, "#b3a27c")
        else:
            line(bx, by, bx+2, by+5, "#b79d6b")
            line(bx+2, by+5, bx, by+11, "#b79d6b")
            line(bx, by, bx, by+11, "#d8cdb0")
    else:
        wx = 18 if direction != "left" else 4
        wy = 14
        if state == "warning":
            wy = 11-phase//3 if direction == "up" else 8-phase//2
            wx = 15 if direction != "left" else 7
            rect(9, 12, 4, 4, coat)
            line(11, 14, wx, wy+3, "#dcb38b", 2)
            rect(wx-1, wy+3, 3, 3, "#f1d2a8")
        elif state == "attack":
            wx = (17 if direction != "left" else 5) + (phase//2 if direction != "left" else -phase//2)
            wy = 17-phase*2 if direction == "up" else 10+phase*2
            line(11, 15, wx, wy, "#dcb38b", 2)
        elif state == "recover":
            wy = 21-phase//3
            line(14, 17, wx, wy, "#b98062", 2)
        line(wx, wy-6, wx, wy+5, "#81918c", 2)
        line(wx, wy-6, wx, wy+2, "#c0c6b0")
        if role == "brute":
            rect(wx-3, wy-7, 7, 5, "#3d5056")
            rect(wx-3, wy-7, 7, 1, "#b8c2b5")
            rect(wx-2, wy-5, 5, 2, "#718581")

    if state == "alert":
        rect(14 if direction != "left" else 7, 9, 3, 3, "#f1d2a8")
        rect(15 if direction != "left" else 6, 13, 3, 3, coat)
    if state == "hurt":
        pixels = {(x+(-1 if phase < 3 else 0), y+1): color for (x,y),color in pixels.items() if y < H-1 and x > 0}
        rect(4, 14, 3, 3, "#b98062")
    return pixels


def write_atlas(role):
    pieces = [f'<svg xmlns="http://www.w3.org/2000/svg" width="{W*6}" height="{H*36}" shape-rendering="crispEdges">']
    for state_index, state in enumerate(STATES):
        for direction_index, direction in enumerate(DIRECTIONS):
            row = state_index*4+direction_index
            for phase in range(6):
                pixels = frame(role, direction, state, phase)
                for y in range(H):
                    x = 0
                    while x < W:
                        color = pixels.get((x,y))
                        end = x+1
                        while end < W and pixels.get((end,y)) == color:
                            end += 1
                        if color:
                            sx, sy = x+phase*W, y+row*H
                            pieces.append(f'<path fill="{color}" d="M{sx} {sy}h{end-x}v1H{sx}z"/>')
                        x = end
    pieces.append('</svg>\n')
    Path(__file__).with_name(f'human_{role}.svg').write_text(''.join(pieces), encoding='utf-8', newline='\n')


def write_audio():
    directory = Path(__file__).resolve().parents[2]/'audio'
    rate = 22050
    for name, duration in [('human_alert',0.5),('human_melee',0.9),('human_bow_draw',0.9),('human_brute',1.1)]:
        samples = bytearray()
        for i in range(round(rate*duration)):
            t = i/rate
            age = t/duration
            envelope = math.sin(math.pi*age)**0.6
            voice = math.sin(2*math.pi*(118*t+9*t*t))*0.35
            voice += math.sin(2*math.pi*(237*t+14*t*t))*0.12
            if name == 'human_bow_draw':
                voice = (math.sin(2*math.pi*(195*t+90*t*t))*0.13+math.sin(2*math.pi*320*t)*0.09)*(0.3+age)
            elif name == 'human_brute':
                voice = math.sin(2*math.pi*(75*t+11*t*t))*0.35+math.sin(2*math.pi*161*t)*math.exp(-t*9)*0.2
            elif name == 'human_melee':
                voice += math.sin(2*math.pi*181*t)*math.exp(-t*11)*0.16
            samples.extend(struct.pack('<h', round(voice*envelope*13000)))
        with wave.open(str(directory/(name+'.wav')),'wb') as output:
            output.setnchannels(1)
            output.setsampwidth(2)
            output.setframerate(rate)
            output.writeframes(samples)


if __name__ == '__main__':
    for character in COATS:
        write_atlas(character)
    write_audio()
