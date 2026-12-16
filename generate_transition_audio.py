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

# Language: a globe turning on its axis (owner 14-12: «not a swipe, the sound
# of a turn»). A warm low hum whose pulse quickens and slows with the turn
# (0.65 s → 2.0 s of the 2.5 s motion), the soft ticks of the meridians
# passing — close together at full speed, wide apart as it settles — and two
# quiet chimes when it lands on the new countries.
d = 2.5
n = int(d * rate)
s = [0.0] * n


def speed(t):
    u = min(1, max(0, (t - .55) / 1.50))
    return math.sin(math.pi * u ** .62) ** 1.25


turn = 0.0        # revolutions made so far
hum = 0.0
last_tick = 0
rng = random.Random(5)
for i in range(n):
    t = i / rate
    v = speed(t)
    turn += (0.6 + 13.5 * v) * v / rate
    hum += 2 * math.pi * (92 + 46 * v) / rate
    pulse = .62 + .38 * math.sin(2 * math.pi * turn * 2)
    body = math.sin(hum) + .42 * math.sin(hum * 2) + .16 * math.sin(hum * 3)
    s[i] += .30 * v ** .8 * pulse * body
    tick = int(turn * 6)
    if tick != last_tick:
        last_tick = tick
        bell(s, t, 1180 + rng.uniform(-60, 60), .050 + .035 * (1 - v), 95,
             partials=((1, 1), (2.4, .25)))
bell(s, .40, 329.63, .05, 12, partials=((1, 1), (2, .2)))
bell(s, 1.98, 523.25, .15, 4.0)
bell(s, 2.10, 783.99, .12, 3.8)
save('language_switch.wav', s)

# Language on phones (owner 16-12: «صوت هادئ»): no hum, no ticks — a soft
# breath of air that rises and settles with the 1.8 s motion, and two quiet
# warm notes when the new language lands.
d = 1.8
s = air(d, 11, lambda t: 500 + 900 * swell(t, d), lambda t: .55 * swell(t, d, 1.8))
pad(s, .10, 1.55, 220.0, 261.63, .10)
bell(s, 1.02, 392.00, .11, 4.2, partials=((1, 1), (2, .14)))
bell(s, 1.20, 523.25, .09, 4.0, partials=((1, 1), (2, .12)))
save('language_switch_soft.wav', s)
