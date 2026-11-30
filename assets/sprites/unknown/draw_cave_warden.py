"""Original CaveWarden pixel atlas and audio, reproduced with Python stdlib only."""

from pathlib import Path
import math
import random
import struct
import wave

SIZE = 48
STATES = ("idle", "walk", "alert", "warning", "pounce", "recover", "hurt", "dead", "remains")
DIRECTIONS = ("down", "left", "right", "up")
INK, DARK, MID, SKIN, LIT = "#202b36", "#35424a", "#566365", "#7f8b83", "#b4bc9d"
BONE, CORE, FLARE = "#aaa38a", "#d2aa69", "#ffe0a0"


def frame(direction, state, step):
    pixels = {}

    def dot(x, y, color):
        if 0 <= x < SIZE and 0 <= y < SIZE:
            pixels[int(x), int(y)] = color

    def rect(x, y, w, h, color):
        for yy in range(y, y+h):
            for xx in range(x, x+w):
                dot(xx, yy, color)

    def oval(x, y, rx, ry, color):
        for yy in range(y-ry, y+ry+1):
            for xx in range(x-rx, x+rx+1):
                if ((xx-x)/rx)**2 + ((yy-y)/ry)**2 <= 1:
                    dot(xx, yy, color)

    if state in ("dead", "remains"):
        oval(24, 39, 20, 5, INK)
        oval(22, 36, 17, 5, DARK)
        oval(18, 34, 12, 5, MID)
        rect(5, 30, 10, 6, SKIN)
        rect(6, 34, 4, 3, INK)
        rect(28, 32, 12, 4, MID)
        rect(29, 35, 14, 3, DARK)
        for x in (17, 21, 25, 29):
            rect(x, 33, 2, 6, BONE if state == "remains" else DARK)
        rect(20, 35, 9, 2, DARK if state == "remains" else CORE)
        if state == "remains":
            rect(5, 31, 10, 4, BONE)
            rect(7, 33, 2, 2, INK)
            rect(35, 35, 7, 2, BONE)
        if direction in ("left", "up"):
            pixels = {(SIZE-1-x, y): c for (x, y), c in pixels.items()}
        return pixels
    sway = (0, 1, 2, 0, -1, -2)[step] if state == "walk" else 0
    bob = (0, 0, -1, -1, 0, 0)[step] if state == "idle" else 0
    crouch = 3 if state == "pounce" else (2-step//3 if state == "recover" else 0)
    arms = step//2 if state == "warning" else (3 if state == "pounce" else 0)
    y = bob+crouch
    side = direction in ("left", "right")
    oval(24, 25+y, 16 if not side else 12, 14, INK)
    oval(24, 22+y, 16 if not side else 12, 12, DARK)
    oval(24, 22+y, 13 if not side else 10, 11, MID)
    oval(21 if not side else 22, 19+y, 10 if not side else 7, 7, SKIN)
    rect(16-sway, 33, 6, 10, INK)
    rect(28+sway, 33, 6, 10, INK)
    rect(17-sway, 34, 4, 6, MID)
    rect(29+sway, 34, 4, 6, SKIN)
    rect(14-sway, 41, 9, 3, DARK)
    rect(28+sway, 41, 10, 3, DARK)
    if side:
        oval(25, 11+y, 8, 7, INK)
        oval(27, 11+y, 7, 5, MID)
        rect(31, 12+y, 7, 4, SKIN)
        rect(32, 10+y, 3, 2, CORE)
        rect(34, 14+y, 5, 2, INK)
        oval(12, 23+y, 5, 9, DARK)
        oval(31+arms, 26-arms+y, 5, 11, INK)
        oval(32+arms, 25-arms+y, 4, 9, MID)
        rect(30+arms, 34-arms+y, 8, 4, BONE)
        for x in (30, 33, 36):
            rect(x+arms, 37-arms+y, 1, 3, LIT)
        rect(33, 21+y, 3, 10, DARK)
        for yy in (21, 24, 27):
            rect(32, yy+y, 5, 2, CORE if state == "warning" else BONE)
        if direction == "left":
            pixels = {(SIZE-1-x, py): c for (x, py), c in pixels.items()}
    else:
        oval(24, 10+y, 10, 8, INK)
        oval(24, 10+y, 8, 6, MID)
        rect(18, 8+y, 12, 4, SKIN)
        oval(9-arms, 24-arms+y, 5, 10, INK)
        oval(39+arms, 24-arms+y, 5, 10, INK)
        oval(10-arms, 24-arms+y, 4, 8, MID)
        oval(38+arms, 24-arms+y, 4, 8, SKIN)
        rect(5-arms, 32-arms+y, 8, 4, BONE)
        rect(35+arms, 32-arms+y, 8, 4, BONE)
        for x in (5, 8, 11, 35, 38, 41):
            rect(x + (-arms if x < 20 else arms), 35-arms+y, 1, 3, LIT)
        if direction == "up":
            oval(24, 12+y, 8, 6, DARK)
            rect(22, 7+y, 3, 23, SKIN)
            for yy in (9, 14, 19, 24, 29):
                rect(21, yy+y, 6, 2, LIT)
            for x in (13, 31):
                rect(x, 18+y, 3, 11, CORE if state == "warning" else DARK)
        else:
            rect(17, 10+y, 4, 2, INK)
            rect(27, 10+y, 4, 2, INK)
            rect(18, 11+y, 2, 1, CORE)
            rect(28, 11+y, 2, 1, CORE)
            rect(20, 14+y, 8, 3, INK)
            oval(24, 25+y, 8, 9, INK)
            glow = FLARE if state == "warning" and step >= 4 else CORE
            rect(21, 19+y, 6, 13, glow if state in ("warning", "pounce") else DARK)
            gap = step//2 if state == "warning" else 0
            for yy, w in ((19, 8), (23, 9), (27, 8), (31, 6)):
                rect(24-w-gap, yy+y, w-2, 2, BONE)
                rect(26+gap, yy+y, w-2, 2, LIT)
            if state == "warning" and step >= 3:
                rect(22, 20+y, 4, 11, FLARE)
    if state == "hurt":
        pixels = {(x-1, min(SIZE-1, yy+1)): c for (x, yy), c in pixels.items() if x > 0}
    return pixels


def write_atlas():
    parts = [f'<svg xmlns="http://www.w3.org/2000/svg" width="{SIZE*6}" height="{SIZE*36}" shape-rendering="crispEdges">']
    for state_index, state in enumerate(STATES):
        for direction_index, direction in enumerate(DIRECTIONS):
            for step in range(6):
                pixels = frame(direction, state, step)
                for y in range(SIZE):
                    x = 0
                    while x < SIZE:
                        color = pixels.get((x, y))
                        end = x+1
                        while end < SIZE and pixels.get((end, y)) == color:
                            end += 1
                        if color:
                            sx, sy = x+step*SIZE, y+(state_index*4+direction_index)*SIZE
                            parts.append(f'<path fill="{color}" d="M{sx} {sy}h{end-x}v1H{sx}z"/>')
                        x = end
    parts.append('</svg>\n')
    Path(__file__).with_name('cave_warden.svg').write_text(''.join(parts), encoding='utf-8', newline='\n')


def write_audio():
    directory = Path(__file__).resolve().parents[2]/'audio'/'warden'
    directory.mkdir(parents=True, exist_ok=True)
    rate = 22050
    for name, duration in (("warning", 1.2), ("pounce", 0.5), ("heavy", 0.35), ("hurt", 0.18), ("death", 0.7)):
        rng, noise, samples = random.Random(8340), 0.0, []
        for i in range(round(rate*duration)):
            t, age = i/rate, i/(rate*duration)
            noise = noise*0.82 + rng.uniform(-1, 1)*0.18
            low = math.sin(math.tau*(48*t+9*t*t))
            if name == "warning":
                voice = low*0.5 + math.sin(math.tau*(114*t+28*t*t))*0.25 + noise*0.25
                envelope = min(1, age*5) * (0.25+age*0.6) * min(1, (1-age)*20)
            elif name == "pounce":
                voice = noise*0.9 + math.sin(math.tau*(76*t-21*t*t))*0.25
                envelope = math.sin(math.pi*age)**0.5
            elif name == "heavy":
                voice = math.sin(math.tau*(91*t-70*t*t))*0.8 + noise*0.6
                envelope = min(1, age*30) * (1-age)**2
            elif name == "hurt":
                voice = noise*0.8 + math.sin(math.tau*(175*t-50*t*t))*0.3
                envelope = math.sin(math.pi*age) * (1-age)
            else:
                voice = math.sin(math.tau*(65*t-23*t*t))*0.6 + noise*0.45
                envelope = math.sin(math.pi*age)**0.5 * (1-age)
            samples.append(round(math.tanh(voice*1.7)*envelope*15000))
        with wave.open(str(directory/(name+'.wav')), 'wb') as output:
            output.setnchannels(1)
            output.setsampwidth(2)
            output.setframerate(rate)
            output.writeframes(b''.join(struct.pack('<h', value) for value in samples))


if __name__ == '__main__':
    write_atlas()
    write_audio()
