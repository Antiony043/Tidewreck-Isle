"""Rebuild the island's original music and surface ambience with Python stdlib."""

from __future__ import annotations

import argparse
import hashlib
import json
import math
import random
import struct
import wave
from pathlib import Path

RATE = 22050
TAU = math.tau


def note(
    samples: list[float], midi: int, start: float, duration: float, gain: float,
    *, soft: bool = False,
) -> None:
    frequency = 440 * 2 ** ((midi - 69) / 12)
    offset = round(start * RATE)
    count = round(duration * RATE)
    for index in range(count):
        t = index / RATE
        attack = min(1.0, t / (0.12 if soft else 0.018))
        release = min(1.0, (duration - t) / 0.15)
        decay = math.exp(-t * (0.8 if soft else 2.2))
        tone = math.sin(TAU * frequency * t)
        tone += 0.19 * math.sin(TAU * frequency * 2 * t)
        tone += 0.055 * math.sin(TAU * frequency * 3 * t)
        samples[(offset + index) % len(samples)] += tone * attack * release * decay * gain


def music(theme: str) -> list[float]:
    tempos = {"menu": 64, "explore": 64, "night": 64, "human": 80,
              "unknown": 64, "rescue": 72, "ending": 64}
    beat = 60 / tempos[theme]
    samples = [0.0] * round(16 * beat * RATE)
    roots = [50, 46, 53, 48]  # D minor / Bb / F / C, shared island motif.
    melodies = {
        "menu": [(0, 74), (3, 72), (6, 69), (8, 77), (11, 76), (14, 72)],
        "explore": [(1, 69), (5, 65), (8, 67), (12, 72)],
        "night": [(0, 62), (6, 63), (10, 69), (14, 65)],
        "human": [(0, 62), (3, 63), (4, 62), (7, 69), (8, 65), (12, 63), (15, 62)],
        "unknown": [(0, 50), (5, 63), (11, 57)],
        "rescue": [(0, 69), (2, 72), (4, 74), (7, 77), (9, 76), (12, 74), (14, 81)],
        "ending": [(0, 77), (3, 74), (6, 72), (8, 69), (11, 65), (14, 74)],
    }
    for bar, root in enumerate(roots):
        if theme == "unknown":
            root = 38
        note(samples, root, bar * 4 * beat, 5 * beat, 0.13, soft=True)
        note(samples, root + 7, bar * 4 * beat, 4.5 * beat, 0.075, soft=True)
        if theme in {"menu", "explore", "rescue", "ending"}:
            for step, pitch in enumerate([root + 12, root + 19, root + 15, root + 19]):
                note(samples, pitch, (bar * 4 + step) * beat, 1.6 * beat, 0.065)
    for position, pitch in melodies[theme]:
        note(samples, pitch, position * beat, 2.8 * beat, 0.11, soft=theme == "unknown")
        note(samples, pitch, (position + 0.35) * beat, 2 * beat, 0.025)
    if theme in {"night", "human", "unknown"}:
        for position in range(0, 16, 1 if theme == "human" else 2):
            note(samples, 38, position * beat, 0.3, 0.10)
    return samples


def ambience(kind: str) -> list[float]:
    duration = 8.0
    count = round(duration * RATE)
    samples = [0.0] * count
    rng = random.Random(20261108 + sum(ord(char) for char in kind))
    # Integer cycle frequencies and envelopes make both ends join continuously.
    for _ in range(36):
        cycles = rng.randrange(160, 8000 if kind == "storm" else 2400)
        phase = rng.random() * TAU
        weight = rng.uniform(0.012, 0.034) / (1 + cycles / 1200)
        for index in range(count):
            t = index / RATE
            breath = 0.65 + 0.35 * math.cos(TAU * t / duration + phase)
            if kind == "coast":
                breath *= 0.60 + 0.40 * math.cos(TAU * 2 * t / duration)
            elif kind == "ridge":
                breath *= 0.72 + 0.28 * math.cos(TAU * 3 * t / duration)
            samples[index] += math.sin(TAU * cycles * t / duration + phase) * weight * breath
    if kind == "forest":
        for at, pitch in [(0.8, 94), (1.15, 96), (5.1, 91), (5.45, 94)]:
            note(samples, pitch, at, 0.20, 0.025, soft=True)
    elif kind == "village":
        for at, pitch in [(1.3, 43), (5.5, 46)]:
            note(samples, pitch, at, 1.2, 0.035, soft=True)
    elif kind in {"wetland", "night"}:
        for index in range(count):
            t = index / RATE
            chirp = max(0.0, math.cos(TAU * 4 * t)) ** 8
            slow = 0.55 + 0.45 * math.sin(TAU * t / duration)
            samples[index] += math.sin(TAU * (2640 if kind == "night" else 1980) * t) * chirp * slow * 0.06
    elif kind == "station":
        for index in range(count):
            t = index / RATE
            samples[index] += math.sin(TAU * 60 * t) * 0.045
            samples[index] += math.sin(TAU * 120 * t) * (0.015 + 0.01 * math.sin(TAU * t / duration))
    return samples


def write_wav(path: Path, samples: list[float], peak: float) -> dict:
    maximum = max(abs(value) for value in samples)
    scaled = [value * peak / maximum for value in samples]
    data = struct.pack(f"<{len(scaled)}h", *(round(value * 32767) for value in scaled))
    with wave.open(str(path), "wb") as output:
        output.setnchannels(1)
        output.setsampwidth(2)
        output.setframerate(RATE)
        output.writeframes(data)
    return {
        "file": path.name, "seconds": len(samples) / RATE, "peak": peak,
        "rms": (sum(value * value for value in scaled) / len(scaled)) ** 0.5,
        "loop_edge_difference": abs(scaled[0] - scaled[-1]),
        "sha256": hashlib.sha256(path.read_bytes()).hexdigest(),
    }


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output", type=Path, default=Path(__file__).parent)
    args = parser.parse_args()
    args.output.mkdir(parents=True, exist_ok=True)
    report = []
    for theme in ["menu", "explore", "night", "human", "unknown", "rescue", "ending"]:
        report.append(write_wav(args.output / f"music_{theme}.wav", music(theme), 0.70))
    for kind in ["coast", "forest", "village", "wetland", "ridge", "station", "storm", "night"]:
        report.append(write_wav(args.output / f"ambient_{kind}.wav", ambience(kind), 0.55))
    click = [0.0] * round(0.09 * RATE)
    note(click, 79, 0, 0.09, 0.2)
    report.append(write_wav(args.output / "ui_click.wav", click, 0.4))
    print(json.dumps(report, ensure_ascii=False, indent=2))


if __name__ == "__main__":
    main()
