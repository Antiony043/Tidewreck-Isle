"""Rebuild original footsteps and personal action textures, without recordings."""

from __future__ import annotations

import argparse
import hashlib
import json
import math
from pathlib import Path
import random
import struct
import wave

RATE = 22050
TAU = math.tau


def sound(kind: str, seconds: float) -> list[float]:
    rng = random.Random(20261108 + sum(map(ord, kind)))
    samples = []
    low = 0.0
    step = kind.startswith("step_")
    for index in range(round(seconds * RATE)):
        t = index / RATE
        white = rng.uniform(-1, 1)
        low += (white - low) * (0.06 if kind in {"step_sand", "step_water"} else 0.22)
        if step:
            envelope = min(1, t / 0.006) * math.exp(-t * 28)
            body = math.sin(TAU * 95 * t) * 0.3
            if kind == "step_wood":
                value = body + math.sin(TAU * 230 * t) * 0.4 + low * 0.5
            elif kind == "step_stone":
                value = body + math.sin(TAU * 780 * t) * 0.13 + white * 0.25
            elif kind == "step_water":
                value = low + math.sin(TAU * (190 * t + 260 * t * t)) * 0.2
            elif kind == "step_grass":
                value = low * 0.9 + white * 0.3
            else:
                value = low + body * 0.25
        else:
            phase = t % 0.4
            edge = min(1, t / 0.012, (seconds - t) / 0.012)
            envelope = edge * max(0, math.sin(TAU * phase / 0.4)) ** 2
            if kind == "action_craft":
                value = low * 0.25 + math.sin(TAU * 360 * phase) * math.exp(-phase * 30)
            elif kind == "action_drink":
                value = low * 0.7 + math.sin(TAU * (140 * t + 0.9 * math.sin(TAU * 5 * t))) * 0.12
            elif kind == "action_eat":
                value = white * 0.3 + low * 0.8
            elif kind == "action_medical":
                value = low * 0.35 + white * 0.1
            else:
                value = low * 0.65 + white * 0.15
        samples.append(value * envelope)
    peak = max(abs(value) for value in samples)
    return [value * (0.6 if step else 0.45) / peak for value in samples]


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output", type=Path, default=Path(__file__).parent)
    args = parser.parse_args()
    args.output.mkdir(parents=True, exist_ok=True)
    report = []
    for kind in [
        "step_sand", "step_grass", "step_stone", "step_wood", "step_water",
        "action_eat", "action_drink", "action_search", "action_medical", "action_craft",
    ]:
        samples = sound(kind, 0.18 if kind.startswith("step_") else 1.6)
        path = args.output / f"{kind}.wav"
        with wave.open(str(path), "wb") as output:
            output.setnchannels(1)
            output.setsampwidth(2)
            output.setframerate(RATE)
            output.writeframes(struct.pack(f"<{len(samples)}h", *(round(value * 32767) for value in samples)))
        report.append({"file": path.name, "seconds": len(samples) / RATE,
                       "rms": (sum(value * value for value in samples) / len(samples)) ** 0.5,
                       "sha256": hashlib.sha256(path.read_bytes()).hexdigest()})
    print(json.dumps(report, ensure_ascii=False, indent=2))


if __name__ == "__main__":
    main()
