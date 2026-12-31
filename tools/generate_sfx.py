"""Create small original, non-musical game SFX, no external samples.
Loopable noise uses circular filtering, engine harmonics have integer periods.
"""
import math
import random
import struct
import wave
from pathlib import Path

RATE = 22050
OUT = Path(__file__).resolve().parents[1] / "assets" / "sfx"
OUT.mkdir(parents=True, exist_ok=True)
RNG = random.Random(90413)
TAU = math.tau


def write(name, values):
    with wave.open(str(OUT / (name + ".wav")), "wb") as file:
        file.setnchannels(1)
        file.setsampwidth(2)
        file.setframerate(RATE)
        file.writeframes(b"".join(struct.pack("<h", round(max(-0.98, min(x, 0.98)) * 32767)) for x in values))


def filtered_noise(seconds, alpha):
    count = round(seconds * RATE)
    noise = [RNG.uniform(-1, 1) for _ in range(count)]
    y = 0.0
    # first pass settles at the wrap; second pass makes periodic filter state
    for x in noise:
        y += alpha * (x - y)
    result = []
    for x in noise:
        y += alpha * (x - y)
        result.append(y)
    return result


engine = []
for i, noise in enumerate(filtered_noise(2, 0.22)):
    t = i / RATE
    pulse = math.sin(TAU * 42.0 * t)
    val = .30 * pulse + .17 * math.sin(TAU * 84 * t + .3) + .08 * math.sin(TAU * 126 * t)
    val *= .8 + .15 * math.sin(TAU * 5 * t)
    engine.append(val + .11 * noise)
write("engine", engine)

# Subtle city rumble and rain texture, not sampled from copyrighted recordings.
city = filtered_noise(3, 0.012)
write("city", [v * 0.55 for v in city])
rain = filtered_noise(3, 0.56)
rain_slow = filtered_noise(3, 0.08)
write("rain", [.32 * a + .14 * b for a, b in zip(rain, rain_slow)])
sfx = []
for i in range(round(.14 * RATE)):
    t = i / RATE
    envelope = min(t / .004, 1.0) * max(0.0, 1 - t / .14) ** 2
    sfx.append(.25 * envelope * (math.sin(TAU * 1150 * t) + .2 * math.sin(TAU * 2130 * t)))
write("notification", sfx)
