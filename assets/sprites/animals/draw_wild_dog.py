"""Original reproducible 24px wild-dog atlas and 0.6s growl; Python stdlib only."""

from pathlib import Path
import math
import random
import struct
import wave

WIDTH = HEIGHT = 24
STATES = ("idle", "walk", "alert", "warning", "pounce", "recover", "hurt", "dead", "remains")
DIRECTIONS = ("down", "left", "right", "up")
OUTLINE = "#293634"
DARK = "#493f36"
FUR = "#89745a"
LIGHT = "#b4a080"
CHEST = "#d1c3a0"


def frame(direction, state, phase):
    pixels = {}

    def rect(x, y, width, height, color):
        for py in range(y, y + height):
            for px in range(x, x + width):
                if 0 <= px < WIDTH and 0 <= py < HEIGHT:
                    pixels[px, py] = color

    if state in ("dead", "remains"):
        rect(2, 20, 20, 3, OUTLINE)
        rect(4, 15, 13, 6, DARK)
        rect(5, 15, 11, 4, FUR)
        rect(16, 15, 6, 4, DARK)
        rect(19, 17, 4, 2, CHEST)
        rect(2, 12, 2, 7, DARK)
        rect(7, 20, 3, 2, CHEST)
        rect(14, 19, 2, 3, FUR)
        rect(16, 15, 2, 2, OUTLINE)
        if state == "remains":
            rect(6, 16, 9, 3, OUTLINE)
            for x in (7, 10, 13):
                rect(x, 15, 1, 5, CHEST)
            rect(18, 16, 4, 3, CHEST)
            rect(19, 16, 1, 1, OUTLINE)
            rect(22, 18, 1, 1, OUTLINE)
        if direction in ("left", "up"):
            pixels = {(23-x, y): color for (x, y), color in pixels.items()}
        return pixels

    walk = (0, -1, -2, 0, 1, 2)[phase] if state == "walk" else 0
    lowered = (1 + int(phase >= 3)) if state == "warning" else (-1 if state == "alert" else (1 if state in ("recover", "hurt") else 0))
    stretch = state == "pounce"
    ears_back = state in ("warning", "pounce", "hurt")
    if direction in ("right", "left"):
        y = 11 + lowered
        rect(4, y, 13 + int(stretch), 7, OUTLINE)
        rect(5, y, 11, 5, FUR)
        rect(5, y+1, 6, 2, LIGHT)
        rect(8, y+4, 8, 2, DARK)
        rect(3, y-3, 2, 7, DARK)
        rect(2, y-5, 2, 4, FUR)
        rect(4, y-3, 1, 3, LIGHT)
        back, front = 6-walk, 14+walk
        if stretch:
            back, front = 3+phase//3, 18-phase//3
        rect(back, y+5, 2, 6-lowered, OUTLINE)
        rect(back+1, y+5, 1, 4-lowered, FUR)
        rect(front, y+5, 2, 6-lowered, OUTLINE)
        rect(front, y+5, 1, 4-lowered, CHEST)
        rect(15, y-4, 6, 8, DARK)
        rect(16, y-3, 4, 6, FUR)
        rect(17, y, 6, 3, CHEST)
        rect(22, y, 1, 2, OUTLINE)
        rect(17, y-1, 1, 1, OUTLINE)
        rect(18, y-1, 1, 1, "#d2b878")
        rect(15, y-7 if not ears_back else y-4, 2, 4 if not ears_back else 2, OUTLINE)
        rect(16, y-6 if not ears_back else y-4, 1, 2, FUR)
        rect(19, y-6 if not ears_back else y-4, 2, 3 if not ears_back else 1, DARK)
        rect(15, y+3, 3, 3, CHEST)
        if state == "warning":
            rect(11, y-2-phase//3, 2, 3, DARK)
            rect(13, y-1, 2, 2, DARK)
            rect(20, y+2, 2, 1, "#e6d8b7")
        elif state == "recover" and phase >= 2:
            rect(20, y+3, 2, 2, "#9b7660")
        if direction == "left":
            pixels = {(23-x, py): color for (x, py), color in pixels.items()}
    else:
        up = direction == "up"
        rect(7, 8+lowered, 10, 11-lowered, OUTLINE)
        rect(8, 9+lowered, 8, 8-lowered, FUR)
        rect(9, 9+lowered, 3, 7-lowered, LIGHT)
        rect(13, 10+lowered, 2, 7-lowered, DARK)
        rect(7, 17+walk//2, 3, 5-walk//2, OUTLINE)
        rect(14, 17-walk//2, 3, 5+walk//2, OUTLINE)
        rect(8, 18+walk//2, 2, 3-walk//2, FUR)
        rect(14, 18-walk//2, 2, 3+walk//2, CHEST)
        if up:
            rect(8, 4+lowered, 8, 8, DARK)
            rect(9, 5+lowered, 6, 5, FUR)
            rect(8, 2+lowered, 2, 5, OUTLINE)
            rect(14, 2+lowered, 2, 5, OUTLINE)
            rect(9, 3+lowered, 1, 3, LIGHT)
            rect(14, 3+lowered, 1, 3, LIGHT)
            rect(11, 18, 2, 5, DARK)
            rect(10, 21, 2, 2, FUR)
        else:
            rect(10, 3, 2, 7, DARK)
            rect(9, 2, 2, 3, FUR)
            rect(7, 12+lowered, 10, 7, DARK)
            rect(8, 13+lowered, 8, 5, FUR)
            rect(7, 9+lowered if not ears_back else 12+lowered, 3, 6 if not ears_back else 2, OUTLINE)
            rect(14, 9+lowered if not ears_back else 12+lowered, 3, 6 if not ears_back else 2, OUTLINE)
            rect(8, 10+lowered, 1, 3, LIGHT)
            rect(15, 10+lowered, 1, 3, LIGHT)
            rect(9, 17+lowered, 6, 4, CHEST)
            rect(10, 18+lowered, 4, 2, OUTLINE)
            rect(9, 15+lowered, 1, 1, "#d2b878")
            rect(14, 15+lowered, 1, 1, "#d2b878")
            if state == "warning":
                rect(9, 20+lowered, 2, 1, "#e6d8b7")
                rect(13, 20+lowered, 2, 1, "#e6d8b7")
        if stretch:
            reach = (0, 1, 2, 2, 1, 0)[phase]
            for paw in (7, 14):
                rect(paw, 3-reach if up else 19+reach, 3, 3, OUTLINE)
                rect(paw+1, 4-reach if up else 20+reach, 1, 1, CHEST)
            pixels = {(x, max(0, min(23, y + (1 if up else -1)))): c for (x, y), c in pixels.items()}
        elif state == "recover" and not up and phase >= 2:
            rect(11, 20+lowered, 2, 2, "#9b7660")
    if state == "hurt":
        pixels = {(x+(-1 if phase < 3 else 0), min(23, y+1)): c for (x, y), c in pixels.items() if x > 0}
    return pixels


def write_atlas():
    pieces = [f'<svg xmlns="http://www.w3.org/2000/svg" width="{WIDTH*6}" height="{HEIGHT*36}" shape-rendering="crispEdges">']
    for state_index, state in enumerate(STATES):
        for direction_index, direction in enumerate(DIRECTIONS):
            for phase in range(6):
                pixels = frame(direction, state, phase)
                for y in range(HEIGHT):
                    x = 0
                    while x < WIDTH:
                        color = pixels.get((x, y))
                        end = x+1
                        while end < WIDTH and pixels.get((end, y)) == color:
                            end += 1
                        if color:
                            sx, sy = x + phase*WIDTH, y + (state_index*4+direction_index)*HEIGHT
                            pieces.append(f'<path fill="{color}" d="M{sx} {sy}h{end-x}v1H{sx}z"/>')
                        x = end
    pieces.append('</svg>\n')
    Path(__file__).with_name('wild_dog.svg').write_text(''.join(pieces), encoding='utf-8', newline='\n')


def write_audio():
    rate, duration = 22050, 0.6
    rng = random.Random(320608)
    samples = bytearray()
    filtered = 0.0
    for i in range(round(rate*duration)):
        t = i/rate
        age = t/duration
        filtered = filtered*0.77 + rng.uniform(-1, 1)*0.23
        pitch = 91*t - 9*t*t
        growl = math.sin(math.tau*pitch)*0.38 + math.sin(math.tau*2.07*pitch)*0.18
        growl += math.sin(math.tau*4.1*pitch)*0.06 + filtered*0.48
        roughness = 0.72 + 0.28*math.sin(math.tau*29*t)**2
        envelope = math.sin(math.pi*age)**0.65
        samples.extend(struct.pack('<h', round(math.tanh(growl*1.5)*roughness*envelope*13000)))
    target = Path(__file__).resolve().parents[2]/'audio'/'dog_growl.wav'
    with wave.open(str(target), 'wb') as output:
        output.setnchannels(1)
        output.setsampwidth(2)
        output.setframerate(rate)
        output.writeframes(samples)


if __name__ == '__main__':
    write_atlas()
    write_audio()
