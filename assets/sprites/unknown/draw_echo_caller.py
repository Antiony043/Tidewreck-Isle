"""Original EchoCaller pixel atlas and telegraphs; reproducible Python stdlib source."""

from pathlib import Path
import math
import random
import struct
import wave

W, H = 28, 32
STATES = ("idle", "walk", "alert", "call_warning", "call", "melee_warning", "melee", "hurt", "dead", "remains")
DIRECTIONS = ("down", "left", "right", "up")
OUTLINE, SHADE, BODY, LIGHT = "#243a3d", "#365052", "#617775", "#899b88"
SAC, SAC_LIGHT, SAC_SHADE = "#a9905f", "#d3bd7b", "#71664c"


def frame(direction, state, phase):
    pixels = {}

    def rect(x, y, width, height, color):
        for py in range(y, y + height):
            for px in range(x, x + width):
                if 0 <= px < W and 0 <= py < H:
                    pixels[px, py] = color

    if state in ("dead", "remains"):
        rect(3, 27, 22, 3, OUTLINE)
        rect(5, 23, 17, 5, SHADE)
        rect(6, 22, 11, 4, BODY)
        rect(4, 20, 6, 5, SHADE)
        rect(4, 22, 3, 2, LIGHT)
        rect(15, 23, 7, 4, SAC_SHADE)
        rect(17, 24, 4, 2, SAC)
        rect(8, 27, 6, 2, SHADE)
        if state == "remains":
            rect(6, 24, 15, 3, OUTLINE)
            for x in (8, 11, 14, 17):
                rect(x, 22, 1, 6, LIGHT)
            rect(4, 22, 4, 3, LIGHT)
            rect(5, 22, 1, 1, OUTLINE)
            rect(19, 25, 4, 2, SAC_SHADE)
        if direction in ("left", "up"):
            pixels = {(W-1-x, y): c for (x, y), c in pixels.items()}
        return pixels
    sway = (0, 1, 1, 0, -1, -1)[phase] if state == "walk" else 0
    inhale = phase if state == "call_warning" else (5-phase if state == "call" else 0)
    arm = phase if state == "melee_warning" else (5-phase if state == "melee" else 0)
    bob = -1 if state == "alert" else (1 if state == "hurt" else 0)
    if direction in ("left", "right"):
        rect(9, 6+bob, 10, 18, OUTLINE)
        rect(8, 9+bob, 11, 13, SHADE)
        rect(9, 8+bob, 7, 11, BODY)
        rect(10, 9+bob, 3, 9, LIGHT)
        rect(9-sway, 22, 4, 7, OUTLINE)
        rect(16+sway, 21, 4, 8, OUTLINE)
        rect(10-sway, 22, 2, 5, BODY)
        rect(17+sway, 22, 2, 5, SHADE)
        rect(13, 2+bob, 8, 9, SHADE)
        rect(14, 3+bob, 6, 6, BODY)
        rect(19, 6+bob, 5, 4, LIGHT)
        rect(21, 7+bob, 2, 2, OUTLINE)
        rect(18, 4+bob, 2, 1, SAC_LIGHT)
        rect(11, 3+bob, 2, 4, SHADE)
        rect(7, 8+bob, 2, 4, SHADE)
        width = 4+inhale//2
        rect(18, 11+bob-inhale//3, width+1, 8+inhale//3, SAC_SHADE)
        rect(19, 12+bob-inhale//3, width-1, 6+inhale//3, SAC)
        rect(19, 12+bob-inhale//3, 2, 3, SAC_LIGHT)
        rect(6, 14+bob, 3, 10, SHADE)
        rect(7, 22+bob, 3, 2, LIGHT)
        rect(17+arm, 17-arm//2+bob, 3, 7, BODY)
        rect(18+arm, 22-arm//2+bob, 4, 2, LIGHT)
        if state == "call":
            rect(20, 6+bob, 5, 4, OUTLINE)
            rect(23, 7+bob, 2, 2, SAC_LIGHT)
        if direction == "left":
            pixels = {(W-1-x, y): c for (x, y), c in pixels.items()}
    else:
        up = direction == "up"
        rect(8, 8+bob, 12, 16, OUTLINE)
        rect(9, 9+bob, 10, 12, BODY)
        rect(10, 10+bob, 3, 9, LIGHT)
        rect(15, 10+bob, 3, 11, SHADE)
        rect(8-sway, 22, 4, 7, OUTLINE)
        rect(16+sway, 22, 4, 7, OUTLINE)
        rect(9-sway, 23, 2, 4, BODY)
        rect(17+sway, 23, 2, 4, BODY)
        rect(10, 2+bob, 9, 9, SHADE)
        rect(11, 3+bob, 7, 6, BODY)
        rect(7, 11+bob, 3, 12, SHADE)
        rect(18, 11+bob, 3, 12, SHADE)
        rect(6-arm//2, 21-arm+bob, 4, 3, LIGHT)
        rect(19+arm//2, 21-arm+bob, 4, 3, LIGHT)
        if up:
            rect(11, 4+bob, 6, 7, SHADE)
            rect(12, 3+bob, 4, 3, LIGHT)
            rect(9, 12+bob, 10, 8, SHADE)
            for y in (12, 15, 18): rect(13, y+bob, 2, 1, LIGHT)
            rect(7-inhale//3, 12+bob, 3, 7, SAC_SHADE)
            rect(18, 12+bob, 3+inhale//3, 7, SAC_SHADE)
        else:
            rect(10, 5+bob, 2, 1, SAC_LIGHT)
            rect(16, 5+bob, 2, 1, SAC_LIGHT)
            rect(12, 7+bob, 4, 2, OUTLINE)
            width = 8+inhale
            left = 14-width//2
            rect(left-1, 11+bob-inhale//3, width+2, 9+inhale//3, SAC_SHADE)
            rect(left, 12+bob-inhale//3, width, 7+inhale//3, SAC)
            rect(left+1, 12+bob-inhale//3, 3, 3, SAC_LIGHT)
            rect(13, 14+bob, 1, 5, SAC_SHADE)
            if state == "call":
                rect(11, 7+bob, 7, 4, OUTLINE)
                rect(13, 8+bob, 3, 2, SAC_LIGHT)
    if state == "hurt":
        pixels = {(x-1, min(H-1, y+1)): c for (x, y), c in pixels.items() if x > 0}
    return pixels


def write_atlas():
    parts = [f'<svg xmlns="http://www.w3.org/2000/svg" width="{W*6}" height="{H*40}" shape-rendering="crispEdges">']
    for state_index, state in enumerate(STATES):
        for direction_index, direction in enumerate(DIRECTIONS):
            for phase in range(6):
                pixels = frame(direction, state, phase)
                for y in range(H):
                    x = 0
                    while x < W:
                        color = pixels.get((x, y))
                        end = x+1
                        while end < W and pixels.get((end, y)) == color: end += 1
                        if color:
                            sx, sy = x+phase*W, y+(state_index*4+direction_index)*H
                            parts.append(f'<path fill="{color}" d="M{sx} {sy}h{end-x}v1H{sx}z"/>')
                        x = end
    parts.append('</svg>\n')
    Path(__file__).with_name('echo_caller.svg').write_text(''.join(parts), encoding='utf-8', newline='\n')


def write_audio():
    directory = Path(__file__).resolve().parents[2]/'audio'/'caller'
    directory.mkdir(parents=True, exist_ok=True)
    rate = 22050
    for name, duration in (("warning", 1.5), ("call", 0.7), ("melee", 0.8)):
        rng, smooth, samples = random.Random(3408), 0.0, []
        for i in range(round(rate*duration)):
            t, age = i/rate, i/(rate*duration)
            smooth = smooth*0.88 + rng.uniform(-1, 1)*0.12
            if name == "warning":
                voice = math.sin(math.tau*(63*t+13*t*t))*0.36 + smooth*0.65
                voice += math.sin(math.tau*(129*t+21*t*t))*0.12
                envelope = min(1.0, age*5)*(0.25+age*0.65)*min(1.0, (1-age)*15)
            elif name == "call":
                voice = math.sin(math.tau*(122*t-28*t*t))*0.47
                voice += math.sin(math.tau*(251*t-50*t*t))*0.21 + smooth*0.3
                envelope = math.sin(math.pi*age)**0.6
            else:
                voice = smooth*0.85 + math.sin(math.tau*89*t)*0.18
                envelope = math.sin(math.pi*age)**1.2 * (0.4+0.6*age)
            samples.append(math.tanh(voice*1.7)*envelope*14000)
        with wave.open(str(directory/(name+'.wav')), 'wb') as output:
            output.setnchannels(1)
            output.setsampwidth(2)
            output.setframerate(rate)
            output.writeframes(b''.join(struct.pack('<h', round(value)) for value in samples))


if __name__ == '__main__':
    write_atlas()
    write_audio()
