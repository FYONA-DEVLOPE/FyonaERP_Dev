"""Sounds of the theme change (clouds) and of the language change (planet).

Run from the project root: python3 generate_transition_audio.py
"""
import math
import random
import struct
import wave
from pathlib import Path

root = Path(__file__).parent / 'assets' / 'audio'
rate = 24000


def air(duration, seed, cutoff, level):
    """Breath of air: noise through a moving low-pass, shaped by level(t)."""
    rng = random.Random(seed)
    low = 0.0
    low2 = 0.0
    out = []
    for i in range(int(duration * rate)):
        t = i / rate
        k = 1 - math.exp(-2 * math.pi * cutoff(t) / rate)
        low += k * (rng.uniform(-1, 1) - low)
        low2 += k * (low - low2)
        out.append(low2 * level(t))
    return out


def bell(out, at, frequency, gain, decay, partials=((1, 1), (2.01, .32), (3.02, .12))):
    start = int(at * rate)
    for i in range(start, len(out)):
        age = (i - start) / rate
        envelope = (1 - math.exp(-age * 180)) * math.exp(-age * decay)
        if age > .05 and envelope < .0005:
            break
        value = 0.0
        for ratio, weight in partials:
            value += weight * math.sin(2 * math.pi * frequency * ratio * age)
        out[i] += gain * envelope * value


def pad(out, start, end, f0, f1, gain):
    phase = 0.0
    for i in range(int(start * rate), min(len(out), int(end * rate))):
        u = (i / rate - start) / (end - start)
        frequency = f0 * (f1 / f0) ** u
        phase += 2 * math.pi * frequency / rate
        envelope = math.sin(math.pi * u) ** 1.6
        out[i] += gain * envelope * (math.sin(phase) + .35 * math.sin(phase * 1.5) + .18 * math.sin(phase * 2))


def save(name, samples):
    peak = max(abs(s) for s in samples) or 1
    scale = .62 / peak
    n = len(samples)
    fade = int(.05 * rate)
    data = bytearray()
    for i, s in enumerate(samples):
        s *= scale * min(1, i / 120) * min(1, (n - i) / fade)
        data += struct.pack('<h', int(max(-1, min(1, s)) * 32767))
    with wave.open(str(root / name), 'wb') as output:
        output.setnchannels(1)
        output.setsampwidth(2)
        output.setframerate(rate)
        output.writeframes(bytes(data))
    print(name, n, 'samples')


def swell(t, d, power=1.4):
    return math.sin(math.pi * min(1, max(0, t / d))) ** power


# Light → dark: the air sinks and a warm low tone settles.
d = 1.35
s = air(d, 7, lambda t: 2600 * math.exp(-t * 2.3) + 220, lambda t: 1.5 * swell(t, d))
pad(s, .05, 1.30, 196.0, 130.81, .16)
bell(s, .78, 261.63, .10, 5.5)
save('theme_to_dark.wav', s)

# Dark → light: the air lifts and opens into a clear shimmer.
s = air(d, 9, lambda t: 320 * math.exp(t * 1.9) + 200, lambda t: 1.3 * swell(t, d))
pad(s, .05, 1.20, 261.63, 392.0, .11)
bell(s, .62, 783.99, .10, 6)
bell(s, .74, 1174.66, .08, 6.5)
bell(s, .86, 1567.98, .06, 7)
save('theme_to_light.wav', s)

# Language: the planet pulls back, sweeps round and lands on the new
# countries (the turn runs 0.65 s → 2.0 s of the 2.5 s motion).
d = 2.5


def sweep(t):
    u = min(1, max(0, (t - .55) / 1.45))
    return 300 + 2600 * math.sin(math.pi * u ** .7) ** 2


def sweep_level(t):
    u = min(1, max(0, (t - .50) / 1.55))
    return 1.7 * math.sin(math.pi * u ** .75) ** 1.3


s = air(d, 21, sweep, sweep_level)
bell(s, .42, 392.0, .07, 14, partials=((1, 1), (2, .2)))
pad(s, .55, 1.95, 146.83, 220.0, .07)
bell(s, 1.80, 587.33, .13, 4.2)
bell(s, 1.93, 880.0, .12, 4.0)
bell(s, 2.02, 1760.0, .035, 6)
save('language_switch.wav', s)
