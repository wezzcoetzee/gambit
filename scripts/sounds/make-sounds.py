#!/usr/bin/env python3
"""Synthesises the app's sound effects into App/Sounds. Standard library only."""
import math
import random
import struct
import wave
from pathlib import Path

RATE = 44_100
OUT = Path(__file__).resolve().parents[2] / "App" / "Sounds"


def knock(pitch, seconds=0.12, level=0.7):
    """A wooden piece on a board: a short burst of noise over a few damped partials."""
    noise = random.Random(7)
    samples = []
    for n in range(int(RATE * seconds)):
        t = n / RATE
        body = sum(a * math.sin(2 * math.pi * pitch * r * t) * math.exp(-t * d)
                   for r, a, d in [(1, 1.0, 45), (2.7, 0.45, 80), (5.1, 0.2, 130)])
        samples.append(level * (0.75 * body + 0.35 * noise.uniform(-1, 1) * math.exp(-t * 350)))
    return samples


def bell(pitch, seconds=0.35, level=0.35):
    return [level * min(1, n / 200) * math.exp(-n / RATE * 11)
            * (math.sin(2 * math.pi * pitch * n / RATE) + 0.3 * math.sin(4 * math.pi * pitch * n / RATE))
            for n in range(int(RATE * seconds))]


def mix(*parts):
    """Each part is (start in seconds, samples)."""
    out = [0.0] * max(int(start * RATE) + len(samples) for start, samples in parts)
    for start, samples in parts:
        for n, value in enumerate(samples):
            out[int(start * RATE) + n] += value
    return out


SOUNDS = {
    "move": knock(190),
    "capture": mix((0, knock(260, level=0.6)), (0.045, knock(170, level=0.75))),
    "correct": mix((0, bell(660)), (0.07, bell(880))),
    "wrong": mix((0, bell(208, 0.3, 0.4)), (0.09, bell(175, 0.35, 0.4))),
    "win": mix((0, bell(523)), (0.1, bell(659)), (0.2, bell(784)), (0.3, bell(1047, 0.7))),
}

OUT.mkdir(parents=True, exist_ok=True)
for name, samples in SOUNDS.items():
    with wave.open(str(OUT / f"{name}.wav"), "wb") as file:
        file.setparams((1, 2, RATE, 0, "NONE", ""))
        file.writeframes(b"".join(struct.pack("<h", int(max(-1, min(1, s)) * 32_000)) for s in samples))
